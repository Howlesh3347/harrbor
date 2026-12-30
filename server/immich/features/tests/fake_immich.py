"""Stands in for Immich's server, with made-up pictures.   fake_immich.py <built pages> <a video.webm>"""
import http.server, json, os, re, sys, io, mimetypes
from PIL import Image, ImageDraw, ImageFilter
W,VIDEO=sys.argv[1:3]
U='11111111-1111-4111-8111-111111111111'
def aid(n): return '00000000-0000-4000-8000-%012d'%n
def pic(n,w,h,fmt='PNG'):
    im=Image.new('RGB',(400,600),((60+n*30)%255,90,(140+n*17)%255))
    d=ImageDraw.Draw(im)
    for i in range(0,400,16): d.line([(i,0),(400-i,600)],fill=(230,(i*3)%255,120),width=2)
    d.ellipse([120,200,280,360],fill=(250,220,60)); d.text((180,270),'PIC %d'%n,fill=(0,0,0))
    im=im.resize((w,h),Image.NEAREST if n!=1 else Image.LANCZOS)
    b=io.BytesIO(); im.save(b,fmt); return b.getvalue()
import random
random.seed(4)
SHAPE={n:random.choice([(400,600),(400,560),(600,400),(400,700),(500,500)]) for n in range(1,60)}
SHAPE.update({1:(400,600),2:(400,600),3:(400,600),4:(400,600),5:(400,600)})
ALB='22222222-2222-4222-8222-222222222222'
def bucket(q):
    w='withStacked=true' in q; ids=[n for n in range(1,60) if not(w and n in(2,4,5))]
    N=len(ids)
    return dict(id=[aid(n) for n in ids],ownerId=[U]*N,ratio=[SHAPE[n][0]/SHAPE[n][1] for n in ids],isFavorite=[False]*N,visibility=['timeline']*N,isTrashed=[False]*N,isImage=[n!=10 for n in ids],thumbhash=[None]*N,createdAt=['2026-01-02T00:00:00.000Z']*N,fileCreatedAt=['2026-01-%02dT%02d:00:00.000Z'%(28-n//12,23-n%12) for n in ids],localOffsetHours=[0]*N,duration=[None]*N,projectionType=[None]*N,livePhotoVideoId=[None]*N,city=[None]*N,country=[None]*N,latitude=[None]*N,longitude=[None]*N,**(dict(stack=[[stackid(n),str(STACK[n])] if n in STACK else None for n in ids]) if w else {}))
def album(): return dict(id=ALB,albumName='A Scene to Remember',description='',createdAt='2026-01-01T00:00:00.000Z',updatedAt='2026-01-01T00:00:00.000Z',albumThumbnailAssetId=aid(1),shared=False,albumUsers=[dict(role='owner',user=user())],hasSharedLink=False,startDate='2026-01-02T00:00:00.000Z',endDate='2026-01-28T00:00:00.000Z',assets=[],assetCount=59,isActivityEnabled=False,order='desc',lastModifiedAssetTimestamp='2026-01-01T00:00:00.000Z',ownerId=U,owner=user())
def user(): return dict(id=U,name='T',email='t@example.com',profileImagePath='',avatarColor='primary',profileChangedAt='2026-01-01T00:00:00.000Z',storageLabel='admin',shouldChangePassword=False,isAdmin=True,createdAt='2026-01-01T00:00:00.000Z',deletedAt=None,updatedAt='2026-01-01T00:00:00.000Z',oauthId='',quotaSizeInBytes=None,quotaUsageInBytes=0,status='active',license=None)
STACK={1:2,2:2,3:3,4:3,5:3}   # stack sizes
def stackid(n): return aid(900+(1 if n<3 else 2))
def asset(n):
    s=None
    if n in STACK: s=dict(id=stackid(n),primaryAssetId=aid(1 if n<3 else 3),assetCount=STACK[n])
    big=n in (1,3)
    return dict(id=aid(n),ownerId=U,deviceAssetId=str(n),deviceId='x',libraryId=None,type='VIDEO' if n==10 else 'IMAGE',originalPath='/x',originalFileName='picture-%d%s.png'%(n,'-Upscaled' if big else ''),originalMimeType='image/png',resized=True,thumbhash=None,fileCreatedAt='2026-01-%02dT%02d:00:00.000Z'%(28-n//12,23-n%12),fileModifiedAt='2026-01-02T00:00:00.000Z',localDateTime='2026-01-%02dT%02d:00:00.000Z'%(28-n//12,23-n%12),updatedAt='2026-01-02T00:00:00.000Z',createdAt='2026-01-02T00:00:00.000Z',isFavorite=False,isArchived=False,isTrashed=False,isOffline=False,visibility='timeline',duration=6000 if n==10 else None,width=2400 if big else SHAPE[n][0],height=3600 if big else SHAPE[n][1],isEdited=False,hasMetadata=True,checksum='a',livePhotoVideoId=None,duplicateId=None,tags=[],people=[],unassignedFaces=[],stack=s,exifInfo=dict(exifImageWidth=2400 if big else 400,exifImageHeight=3600 if big else 600,fileSizeInByte=3145728 if big else 524288,dateTimeOriginal='2026-01-02T00:00:00.000Z',timeZone=None,description='',rating=None,make=None,model=None,city=None,state=None,country=None,latitude=None,longitude=None,lensModel=None,fNumber=None,focalLength=None,iso=None,exposureTime=None,orientation=None,modifyDate=None,projectionType=None))
EXTRA=json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'answers.json')))
LOG=sys.stderr
class H(http.server.BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*a): pass
    def send(self,body,ct='application/json',code=200):
        if not isinstance(body,bytes): body=json.dumps(body).encode()
        self.send_response(code); self.send_header('Content-Type',ct); self.send_header('Content-Length',str(len(body))); self.end_headers()
        if self.command!='HEAD': self.wfile.write(body)
    def do_POST(self): self.rfile.read(int(self.headers.get('Content-Length') or 0)); self.api()
    do_PUT=do_POST
    def do_GET(self):
        p=self.path.split('?')[0]
        if p.startswith('/api/'): return self.api()
        f=W+p
        if os.path.isfile(f): return self.send(open(f,'rb').read(),mimetypes.guess_type(f)[0] or 'application/octet-stream')
        self.send(open(W+'/index.html','rb').read(),'text/html')
    def api(self):
        p=self.path.split('?')[0][4:]; q=self.path
        m=re.match(r'/assets/[0-9a-f-]*?0*(\d+)(/.*)?$',p)
        if m and p.startswith('/assets/0000'):
            n=int(p[8:].split('/')[0][-12:]); rest=m.group(2) or ''
            if rest=='': return self.send(asset(n))
            if rest=='/thumbnail': k=0.5 if 'size=thumbnail' in q else 2.4; LOG.write('size %s\n'%('t' if k<1 else 'p')); return self.send(pic(n,int(SHAPE[n][0]*k),int(SHAPE[n][1]*k)),'image/png')
            if 'playback' in rest: return self.send(open(VIDEO,'rb').read(),'video/webm')
            if rest=='/original': LOG.write('original %d\n'%n); LOG.flush(); return self.send(pic(n,2400,3600) if n in(1,3) else pic(n,400,600),'image/png')
            return self.send([])
        if p.startswith('/stacks/'):
            two=p.endswith('901'); ids=[1,2] if two else [3,4,5]
            return self.send(dict(id=p[8:],primaryAssetId=aid(ids[0]),assets=[asset(i) for i in ids]))
        T={
         '/server/config':dict(loginPageMessage='',trashDays=30,userDeleteDelay=7,oauthButtonText='',isInitialized=True,isOnboarded=True,externalDomain='',publicUsers=True,mapDarkStyleUrl='',mapLightStyleUrl='',maintenanceMode=False,minFaces=3),
         '/server/features':dict(smartSearch=False,facialRecognition=False,duplicateDetection=False,map=False,reverseGeocoding=False,importFaces=False,sidecar=True,search=True,trash=True,oauth=False,oauthAutoLaunch=False,ocr=False,passwordLogin=True,configFile=False,email=False,realtimeTranscoding=False),
         '/server/about':dict(version='v3.4.3',versionUrl='',licensed=False),'/server/version':dict(major=3,minor=4,patch=3),'/server/storage':dict(diskAvailable='1',diskSize='2',diskUse='1',diskAvailableRaw=1,diskSizeRaw=2,diskUseRaw=1,diskUsagePercentage=50),
         '/server/media-types':dict(image=['.png','.jpg','.webp'],video=['.mp4'],sidecar=['.xmp']),'/server/version-history':[],
         '/users/me':user(),'/users/me/license':None,
         '/users/me/preferences':dict(albums=dict(defaultAssetOrder='desc'),folders=dict(enabled=False,sidebarWeb=False),memories=dict(enabled=False,duration=5),people=dict(enabled=False,sidebarWeb=False,minimumFaces=3),ratings=dict(enabled=False),sharedLinks=dict(enabled=False,sidebarWeb=False),tags=dict(enabled=False,sidebarWeb=False),recentlyAdded=dict(sidebarWeb=False),emailNotifications=dict(enabled=False,albumInvite=False,albumUpdate=False),download=dict(archiveSize=1,includeEmbeddedVideos=False),purchase=dict(showSupportBadge=False,hideBuyButtonUntil='2099-01-01T00:00:00.000Z'),cast=dict(gCastEnabled=False)),
         '/timeline/buckets':[dict(timeBucket='2026-01-01',count=3)],
         '/timeline/bucket':dict(id=[aid(1),aid(3),aid(6)],ownerId=[U]*3,ratio=[.66]*3,isFavorite=[False]*3,visibility=['timeline']*3,isTrashed=[False]*3,isImage=[True]*3,thumbhash=[None]*3,createdAt=['2026-01-02T00:00:00.000Z']*3,fileCreatedAt=['2026-01-02T00:00:00.000Z']*3,localOffsetHours=[0]*3,duration=[None]*3,projectionType=[None]*3,livePhotoVideoId=[None]*3,city=[None]*3,country=[None]*3,latitude=[None]*3,longitude=[None]*3,stack=[[aid(901),'2'],[aid(902),'3'],None]),
         '/auth/validateToken':dict(authStatus=True),'/auth/status':dict(pinCode=False,password=True,isElevated=False),
        }
        T.update(EXTRA)
        if p=='/timeline/buckets': LOG.write('Q %s\n'%q); LOG.flush(); return self.send([dict(timeBucket='2026-01-01',count=len(bucket(q)['id']))])
        if p=='/timeline/bucket': return self.send(bucket(q))
        if p=='/albums/'+ALB: return self.send(album())
        if p=='/albums': return self.send([album()])
        if p in T: return self.send(T[p])
        LOG.write('? %s %s\n'%(self.command,self.path)); LOG.flush()
        self.send([])
http.server.ThreadingHTTPServer(('127.0.0.1',2290),H).serve_forever()
