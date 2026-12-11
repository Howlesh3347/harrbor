"""The web page and API.

Behind the Umbrel login (the app proxy):  /  /api/*
With a Foto Scale token instead (browser extension, phone share sheet, PC Gigapixel worker; whitelisted in docker-compose.yml):
  /api/ext/ping  /api/ext/albums  /api/ext/capture  /api/ext/jobs  /api/ext/jobs/<id>/thumb
  /api/ext/worker/heartbeat  /api/ext/worker/claim  /api/ext/worker/jobs/<id>/*
"""

import asyncio
import hmac
import os
import re
import shutil
import threading
import time

from starlette.applications import Starlette
from starlette.concurrency import run_in_threadpool
from starlette.middleware import Middleware
from starlette.responses import FileResponse, Response, HTMLResponse, JSONResponse, PlainTextResponse, RedirectResponse, StreamingResponse
from starlette.routing import Mount, Route, WebSocketRoute
from starlette.staticfiles import StaticFiles

from . import VERSION, imaging
from .config import (
    DOWNSCALERS,
    GIGAPIXEL_DEFAULT_MODEL,
    GIGAPIXEL_DEFAULT_SCALE,
    GIGAPIXEL_MODELS,
    GIGAPIXEL_SCALES,
    OUTPUT_FORMATS,
    WORKER_RUN_MODES,
    SettingsError,
)
from .db import ACTIVE, STATES, to_json
from .immich import ImmichError
from .pipeline import now_iso, safe_name

STATIC = os.path.join(os.path.dirname(__file__), "static")
# 0.2.0: the browser extension (Chrome, Edge, Firefox), next to the app in the image (/app/extension)
EXTENSION = os.environ.get("FOTOSCALE_EXTENSION") or os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "extension")


# 0.2.1: Mozilla's signed copy for Firefox, put next to the app by the release build (empty settings: you connect it
# from the Devices page). Signed files cannot be changed, so it is served exactly as it is.
EXTENSION_SIGNED = os.environ.get("FOTOSCALE_EXTENSION_SIGNED") or os.path.join(os.path.dirname(EXTENSION), "extension-signed")


def signed_firefox():
    f = os.path.join(EXTENSION_SIGNED, "foto-scale-firefox.xpi")
    return f if os.path.isfile(f) and os.path.getsize(f) > 0 else None


def extension_zip(kind, address, token):
    """The extension as a download, set up for this Foto Scale (address and token in config.json).
    chrome: a .zip holding one folder, for "Load unpacked" in Chrome and Edge. firefox: an .xpi (manifest at the top)."""
    import io, json, zipfile
    buf = io.BytesIO()
    top = "foto-scale-extension/" if kind == "chrome" else ""
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(EXTENSION):
            dirs.sort()
            for n in sorted(files):
                full = os.path.join(root, n)
                rel = os.path.relpath(full, EXTENSION).replace(os.sep, "/")
                if rel == "config.json" or n.startswith("."):
                    continue
                z.write(full, top + rel)
        z.writestr(top + "config.json", json.dumps({"address": address, "token": token}, indent=1) + "\n")
    return buf.getvalue()
MAX_UPLOAD = 200 * 1024 * 1024
MAX_WORKER_UPLOAD = 450 * 1024 * 1024


def err(msg, status=400):
    return JSONResponse({"error": msg}, status_code=status)


def _slug(s):
    return re.sub(r"[^a-z0-9]+", "", str(s or "").lower()) or "upscale"


def create_app(ctx):
    """ctx: object with .settings, .jobs, .pipeline, .data_dir"""
    albums_cache = {"at": 0, "list": [], "error": ""}

    def get_albums(force=False):
        if force or time.time() - albums_cache["at"] > 60:
            try:
                albums_cache.update(list=ctx.pipeline.immich().albums(), error="", at=time.time())
            except ImmichError as e:
                albums_cache.update(error=str(e), at=time.time())
        return albums_cache

    def token_ok(request):
        auth = request.headers.get("authorization") or ""
        bearer = auth[7:].strip() if auth.lower().startswith("bearer ") else ""
        tok = request.headers.get("x-foto-scale-token") or bearer or request.query_params.get("token") or ""
        return bool(tok) and hmac.compare_digest(tok, ctx.settings.get("capture_token"))

    async def new_job(request, mode, album_id, filename, url, page_url, data=None):
        mode = (mode or "send").strip() or "send"
        if mode not in ("send", "process"):
            return err("mode must be send or process")
        if not data and not url:
            return err("send a picture or a link to one")
        if url and not str(url).startswith(("http://", "https://")):
            return err("the link must start with http:// or https://")
        album_name = ""
        if album_id:
            match = [a for a in get_albums()["list"] if a["id"] == album_id]
            if not match:
                match = [a for a in get_albums(force=True)["list"] if a["id"] == album_id]
            if not match:
                return err("no album with that id", 404)
            album_name = match[0]["name"]
        jid = ctx.jobs.add(mode=mode, album_id=album_id or None, album_name=album_name, source_url=url or None,
                           page_url=page_url or None, filename=safe_name(filename) if filename else None)
        if data:
            d = ctx.pipeline.dir_for({"id": jid})
            with open(os.path.join(d, "original"), "wb") as f:
                f.write(data)
            await run_in_threadpool(ctx.pipeline.make_thumb, jid, os.path.join(d, "original"))   # 0.2.6: preview now
        ctx.pipeline.wake.set()
        return JSONResponse({"ok": True, "job": jid, "album": album_name or None}, status_code=201)

    async def read_capture(request):
        ctype = request.headers.get("content-type", "")
        if ctype.startswith("multipart/form-data"):
            form = await request.form(max_part_size=MAX_UPLOAD)
            f = form.get("file")
            data = await f.read() if f is not None and hasattr(f, "read") else None
            name = form.get("filename") or (getattr(f, "filename", None) if f is not None else None)
            return (form.get("mode") or "send", form.get("album") or "", name, form.get("url"), form.get("page"), data)
        try:
            j = await request.json()
        except Exception:
            return None
        return (j.get("mode") or "send", j.get("album") or "", j.get("filename"), j.get("url"), j.get("page"), None)

    # -- token routes
    async def ext_ping(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        return JSONResponse({"ok": True, "app": "Foto Scale", "version": VERSION})

    async def ext_albums(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        a = get_albums()
        return JSONResponse({"albums": a["list"], "error": a["error"] or None})

    async def ext_capture(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        args = await read_capture(request)
        if args is None:
            return err("send JSON or a form")
        return await new_job(request, *args)

    # 0.2.6: how pictures are getting on (Harrbor's notifications) and their previews
    def job_brief(j):
        return {"id": j["id"], "state": j["state"], "mode": j["mode"], "note": j.get("note") or "",
                "error": j.get("error") or "", "album": j.get("album_name") or "", "filename": j.get("filename") or "",
                "thumb": has_thumb(j)}

    def has_thumb(j):
        return os.path.exists(ctx.pipeline.thumb_path(j["id"])) or bool(
            (j.get("final_asset") or j.get("orig_asset")) and ctx.settings.get("immich_key"))

    def thumb_file(j):
        """The job's preview: kept from when it came in, else made once from Immich's own preview (pictures from
        before 0.2.6), else None."""
        path = ctx.pipeline.thumb_path(j["id"])
        if os.path.exists(path):
            return path
        for aid in (j.get("final_asset"), j.get("orig_asset")):
            if not aid:
                continue
            try:
                raw = ctx.pipeline.immich().thumbnail(aid)
                tmp = path + ".src"
                with open(tmp, "wb") as f:
                    f.write(raw)
                try:
                    ok = ctx.pipeline.make_thumb(j["id"], tmp)
                finally:
                    os.remove(tmp)
                if ok:
                    return path
            except ImmichError:
                continue
        return None

    async def send_thumb(jid):
        j = ctx.jobs.get(jid)
        if not j:
            return err("no such job", 404)
        path = await run_in_threadpool(thumb_file, j)
        if not path:
            return err("no preview yet", 404)
        return FileResponse(path, media_type="image/jpeg", headers={"Cache-Control": "private, max-age=86400"})

    async def ext_jobs(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        ids = []
        for part in (request.query_params.get("ids") or "").split(","):
            if part.strip().isdigit() and len(ids) < 100:
                ids.append(int(part))
        out = []
        for jid in ids:
            j = ctx.jobs.get(jid)
            out.append(job_brief(j) if j else {"id": jid, "state": "gone"})
        return JSONResponse({"jobs": out})

    async def ext_thumb(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        return await send_thumb(int(request.path_params["jid"]))

    async def job_thumb(request):
        return await send_thumb(int(request.path_params["jid"]))

    # -- Gigapixel cloud upscale routes (Immich UI via app_router + Foto Scale UI)
    async def upscale_models(request):
        ws = ctx.jobs.worker_status()
        return JSONResponse({
            "default_model": GIGAPIXEL_DEFAULT_MODEL,
            "default_scale": GIGAPIXEL_DEFAULT_SCALE,
            "models": GIGAPIXEL_MODELS,
            "scales": GIGAPIXEL_SCALES,
            "worker_online": ws["worker_online"],
            "worker_last_seen": ws["worker_last_seen"],
            "worker_run_mode": ctx.settings.get("worker_run_mode"),
            "workers": ws["workers"],
        })

    async def upscale_jobs_list(request):
        limit = max(1, min(200, int(request.query_params.get("limit") or 50)))
        raw_ids = request.query_params.get("assetIds") or ""
        asset_ids = [x.strip() for x in raw_ids.split(",") if x.strip()] or None
        ws = ctx.jobs.worker_status()
        return JSONResponse({
            "jobs": ctx.jobs.list_upscale(limit=limit, asset_ids=asset_ids),
            "worker_online": ws["worker_online"],
            "worker_last_seen": ws["worker_last_seen"],
        })

    async def upscale_jobs_create(request):
        try:
            body = await request.json()
        except Exception:
            return err("send JSON")
        if not isinstance(body, dict):
            return err("send a JSON object")
        asset_ids = body.get("assetIds") or body.get("asset_ids") or []
        if isinstance(asset_ids, str):
            asset_ids = [asset_ids]
        asset_ids = [str(x).strip() for x in asset_ids if str(x).strip()]
        if not asset_ids:
            return err("select at least one Immich photo")
        model = str(body.get("model") or GIGAPIXEL_DEFAULT_MODEL).strip()
        scale = str(body.get("scale") or GIGAPIXEL_DEFAULT_SCALE).strip()
        if model not in GIGAPIXEL_MODELS:
            return err("unknown model: %s" % model)
        if scale not in GIGAPIXEL_SCALES:
            return err("unknown scale: %s" % scale)

        im = ctx.pipeline.immich()

        def _lookup_and_enqueue():
            out = []
            for aid in asset_ids[:100]:
                fname = ""
                try:
                    info = im.asset(aid) or {}
                    fname = info.get("originalFileName") or ""
                except ImmichError as e:
                    if e.status == 404:
                        raise
                job, _created = ctx.jobs.enqueue_upscale(aid, fname, model, scale)
                out.append(job)
            return out

        try:
            jobs = await run_in_threadpool(_lookup_and_enqueue)
        except ImmichError as e:
            return err(str(e), e.status or 502)
        ws = ctx.jobs.worker_status()
        return JSONResponse({
            "ok": True,
            "jobs": jobs,
            "worker_online": ws["worker_online"],
            "worker_last_seen": ws["worker_last_seen"],
        }, status_code=201)


    async def upscale_compress(request):
        try:
            body = await request.json()
        except Exception:
            return err("send JSON")
        if not isinstance(body, dict):
            return err("send a JSON object")
        asset_ids = body.get("assetIds") or body.get("asset_ids") or []
        if isinstance(asset_ids, str):
            asset_ids = [asset_ids]
        asset_ids = [str(x).strip() for x in asset_ids if str(x).strip()]
        if not asset_ids:
            return err("select at least one Immich photo")
        try:
            quality = max(50, min(100, int(body.get("quality", ctx.settings.get("webp_quality") or 90))))
        except (TypeError, ValueError):
            return err("quality must be between 50 and 100")
        do_stack = bool(body.get("stack", True))
        im = ctx.pipeline.immich()

        def _enqueue():
            created_jobs = []
            all_jobs = []
            orig_metas = {}
            for aid in asset_ids[:100]:
                fname = ""
                meta = {}
                try:
                    meta = im.asset(aid) or {}
                    fname = meta.get("originalFileName") or ""
                except ImmichError as e:
                    if e.status == 404:
                        raise
                job, created = ctx.jobs.enqueue_compress(aid, fname, quality=quality)
                all_jobs.append(job)
                if created:
                    orig_metas[job["id"]] = meta
                    created_jobs.append(job)
            return all_jobs, created_jobs, orig_metas

        try:
            all_jobs, to_run, orig_metas = await run_in_threadpool(_enqueue)
        except ImmichError as e:
            return err(str(e), e.status or 502)

        def _run_compress_batch():
            s = ctx.settings.get()
            dist = float(s.get("jpegli_distance", 1.2))
            for job in to_run:
                jid = job["id"]
                orig_id = job["immich_asset_id"]
                work_dir = os.path.join(ctx.pipeline.work, "compress_" + safe_name(jid))
                os.makedirs(work_dir, exist_ok=True)
                try:
                    orig_path = os.path.join(work_dir, "original")
                    im.download(orig_id, orig_path)
                    orig_name = job.get("original_filename") or "image"
                    stem = os.path.splitext(safe_name(orig_name))[0]
                    out_base = os.path.join(work_dir, safe_name("%s-webp-q%d" % (stem, quality)))
                    out_path = imaging.optimize(orig_path, out_base, "webp", "", quality, dist)
                    ctx.jobs.update_upscale(jid, status="uploading")
                    meta = orig_metas.get(jid) or {}
                    taken = imaging.taken_date(out_path) or imaging.taken_date(orig_path) or meta.get("fileCreatedAt") or meta.get("localDateTime") or now_iso()
                    up = im.upload(out_path, "fotoscale-compress-%s" % jid, taken, filename=os.path.basename(out_path))
                    new_id = up["id"]
                    try:
                        im.copy_albums(orig_id, new_id)
                    except ImmichError:
                        pass
                    stack_id = None
                    if do_stack and new_id != orig_id:
                        st = im.stack_on_top(orig_id, new_id)
                        stack_id = (st or {}).get("id")
                    ctx.jobs.update_upscale(jid, status="done", error="", upscaled_asset_id=new_id, stack_id=stack_id)
                except Exception as e:
                    ctx.jobs.update_upscale(jid, status="failed", error=str(e)[:400])
                finally:
                    shutil.rmtree(work_dir, ignore_errors=True)

        if to_run:
            threading.Thread(target=_run_compress_batch, name="webp-compress", daemon=True).start()
        return JSONResponse({"ok": True, "jobs": all_jobs}, status_code=201)

    async def upscale_job_delete(request):
        jid = request.path_params["jid"]
        res = ctx.jobs.delete_upscale(jid)
        if res is None:
            return err("no such upscale job", 404)
        if res is False:
            return err("this upscale job is active on the PC worker right now")
        return JSONResponse({"ok": True})

    async def upscale_job_retry(request):
        jid = request.path_params["jid"]
        job = ctx.jobs.retry_upscale(jid)
        if not job:
            return err("no such upscale job", 404)
        return JSONResponse({"ok": True, "job": job})

    async def upscale_job_thumb(request):
        jid = request.path_params["jid"]
        job = ctx.jobs.get_upscale(jid)
        if not job:
            return err("no such upscale job", 404)
        aid = job.get("upscaled_asset_id") or job.get("immich_asset_id")
        try:
            raw = await run_in_threadpool(ctx.pipeline.immich().thumbnail, aid)
        except ImmichError as e:
            return err(str(e), e.status or 404)
        return Response(raw, media_type="image/jpeg", headers={"Cache-Control": "private, max-age=3600"})

    # -- External PC Gigapixel worker routes (/api/ext/worker/*, Bearer / X-Foto-Scale-Token)
    async def ext_worker_heartbeat(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        try:
            body = await request.json()
        except Exception:
            body = {}
        wid = str((body or {}).get("worker_id") or "pc-worker").strip() or "pc-worker"
        if isinstance(body, dict) and body.get("set_run_mode") in WORKER_RUN_MODES:
            ctx.settings.update({"worker_run_mode": body["set_run_mode"]})
        ctx.jobs.heartbeat_worker(
            wid,
            hostname=(body or {}).get("hostname") or "",
            mode=(body or {}).get("mode") or "auto",
            active_jobs=(body or {}).get("active_jobs") or 0,
        )
        return JSONResponse({"ok": True, "server_time": time.time(), "run_mode": ctx.settings.get("worker_run_mode")})

    async def ext_worker_pending_count(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        return JSONResponse({
            "pending": ctx.jobs.pending_upscale_count(),
            "run_mode": ctx.settings.get("worker_run_mode"),
        })

    async def ext_worker_claim(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        try:
            body = await request.json()
        except Exception:
            body = {}
        wid = str((body or {}).get("worker_id") or "pc-worker").strip() or "pc-worker"
        limit = int((body or {}).get("limit") or 2)
        ctx.jobs.heartbeat_worker(wid, hostname=(body or {}).get("hostname") or "",
                                  mode=(body or {}).get("mode") or "auto",
                                  active_jobs=(body or {}).get("active_jobs") or 0)
        jobs = ctx.jobs.claim_upscale(wid, limit=limit)
        return JSONResponse({"jobs": jobs})

    async def ext_worker_source(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        jid = request.path_params["jid"]
        job = ctx.jobs.get_upscale(jid)
        if not job:
            return err("no such upscale job", 404)
        try:
            resp = await run_in_threadpool(ctx.pipeline.immich().open_original, job["immich_asset_id"])
        except ImmichError as e:
            return err(str(e), e.status or 502)

        def _stream():
            try:
                while True:
                    chunk = resp.read(65536)
                    if not chunk:
                        break
                    yield chunk
            finally:
                try:
                    resp.close()
                except Exception:
                    pass

        ctype = resp.headers.get("Content-Type") or "application/octet-stream"
        headers = {}
        if job.get("original_filename"):
            headers["Content-Disposition"] = 'attachment; filename="%s"' % job["original_filename"].replace('"', "'")
        return StreamingResponse(_stream(), media_type=ctype, headers=headers)

    async def ext_worker_progress(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        jid = request.path_params["jid"]
        job = ctx.jobs.get_upscale(jid)
        if not job:
            return err("no such upscale job", 404)
        try:
            body = await request.json()
        except Exception:
            return err("send JSON")
        status_val = str((body or {}).get("status") or "").strip()
        if status_val not in ("claimed", "upscaling", "uploading", "failed"):
            return err("bad status")
        fields = {"status": status_val, "lease_until": time.time() + 900}
        if "error" in (body or {}):
            fields["error"] = str(body.get("error") or "")[:400]
        if (body or {}).get("worker_id"):
            fields["worker_id"] = str(body["worker_id"])[:120]
        updated = ctx.jobs.update_upscale(jid, **fields)
        return JSONResponse({"ok": True, "job": updated})

    async def ext_worker_result(request):
        if not token_ok(request):
            return err("wrong or missing token", 401)
        jid = request.path_params["jid"]
        job = ctx.jobs.get_upscale(jid)
        if not job:
            return err("no such upscale job", 404)

        ctype = request.headers.get("content-type", "")
        raw_bytes = None
        if ctype.startswith("multipart/form-data"):
            form = await request.form(max_part_size=MAX_WORKER_UPLOAD)
            f = form.get("file")
            if f is not None and hasattr(f, "read"):
                raw_bytes = await f.read()
        else:
            raw_bytes = await request.body()
        if not raw_bytes:
            return err("empty upscaled file")

        work_dir = os.path.join(ctx.pipeline.work, "upscale_" + safe_name(jid))
        os.makedirs(work_dir, exist_ok=True)
        in_path = os.path.join(work_dir, "uploaded")
        with open(in_path, "wb") as fp:
            fp.write(raw_bytes)

        def _finalize():
            try:
                info = imaging.probe(in_path)
            except Exception as e:
                raise ValueError("not a valid image: %s" % e)
            s = ctx.settings.get()
            orig_name = job.get("original_filename") or "image"
            stem = os.path.splitext(safe_name(orig_name))[0]
            out_stem = safe_name("%s-%s-%s" % (stem, _slug(job["model"]), _slug(job["scale"])))
            out_base = os.path.join(work_dir, out_stem)
            if info["fmt"] == "webp" and max(info["w"], info["h"]) <= imaging.WEBP_MAX_SIDE:
                out_path = out_base + ".webp"
                shutil.copyfile(in_path, out_path)
            else:
                out_path = imaging.optimize(in_path, out_base, "webp", "", int(s.get("webp_quality", 90)),
                                            float(s.get("jpegli_distance", 1.2)))
            im = ctx.pipeline.immich()
            taken = imaging.taken_date(out_path)
            if not taken:
                try:
                    orig_meta = im.asset(job["immich_asset_id"]) or {}
                    taken = orig_meta.get("fileCreatedAt") or orig_meta.get("localDateTime")
                except ImmichError:
                    pass
            taken = taken or now_iso()
            up = im.upload(out_path, "fotoscale-upscale-%s" % jid, taken, filename=os.path.basename(out_path))
            new_id = up["id"]
            try:
                im.copy_albums(job["immich_asset_id"], new_id)
            except ImmichError:
                pass
            stack_id = None
            if s.get("stack_original", True) and new_id != job["immich_asset_id"]:
                st = im.stack_on_top(job["immich_asset_id"], new_id)
                stack_id = (st or {}).get("id")
            return new_id, stack_id

        try:
            ctx.jobs.update_upscale(jid, status="uploading", lease_until=time.time() + 900)
            new_id, stack_id = await run_in_threadpool(_finalize)
        except ValueError as e:
            ctx.jobs.update_upscale(jid, status="failed", error=str(e))
            shutil.rmtree(work_dir, ignore_errors=True)
            return err(str(e), 400)
        except ImmichError as e:
            ctx.jobs.update_upscale(jid, status="failed", error=str(e))
            shutil.rmtree(work_dir, ignore_errors=True)
            return err(str(e), e.status or 502)
        except Exception as e:
            ctx.jobs.update_upscale(jid, status="failed", error=str(e))
            shutil.rmtree(work_dir, ignore_errors=True)
            return err("could not process upload: %s" % e, 500)

        done_job = ctx.jobs.update_upscale(
            jid, status="done", error="", upscaled_asset_id=new_id, stack_id=stack_id, lease_until=0
        )
        shutil.rmtree(work_dir, ignore_errors=True)
        return JSONResponse({"ok": True, "job": done_job})

    # -- page routes (Umbrel login)
    async def index(request):
        return FileResponse(os.path.join(STATIC, "index.html"), headers={"Cache-Control": "no-cache"})

    async def health(request):
        return JSONResponse({"ok": True, "version": VERSION})

    async def status(request):
        s = ctx.settings.public()
        ws = ctx.jobs.worker_status()
        return JSONResponse({
            "version": VERSION, "counts": ctx.jobs.counts(), "states": STATES, "active": ACTIVE,
            "jobs": [dict(to_json(j), thumb=has_thumb(j)) for j in ctx.jobs.list(int(request.query_params.get("limit", 60)))],
            "upscale_jobs": ctx.jobs.list_upscale(limit=40),
            "worker_online": ws["worker_online"],
            "worker_last_seen": ws["worker_last_seen"],
            "worker_run_mode": ctx.settings.get("worker_run_mode"),
            "topaz": ctx.pipeline.topaz_state, "paused": s["paused"],
            "immich_ready": bool(ctx.settings.get("immich_key")),
        })

    async def job_detail(request):
        j = ctx.jobs.get(int(request.path_params["jid"]))
        if not j:
            return err("no such job", 404)
        j = to_json(j)
        j["events"] = ctx.jobs.events(j["id"])
        return JSONResponse(j)

    async def job_retry(request):
        jid = int(request.path_params["jid"])
        j = ctx.jobs.get(jid)
        if not j:
            return err("no such job", 404)
        if j["state"] != "failed":
            return err("only failed jobs can be retried")
        # carry on from the last step that finished
        back = "queued"
        if j.get("orig_asset"):
            back = "downloaded"
            d = os.path.join(ctx.pipeline.work, str(jid))
            if os.path.exists(os.path.join(d, "upscaled")):
                back = "upscaled"
            elif os.path.exists(os.path.join(d, "downscaled.png")):
                back = "downscaled"
            if not os.path.exists(os.path.join(d, "original")):
                os.makedirs(d, exist_ok=True)
                try:
                    ctx.pipeline.immich().download(j["orig_asset"], os.path.join(d, "original"))
                except ImmichError as e:
                    return err(str(e), 502)
        ctx.jobs.update(jid, state=back, attempts=0, error="", next_try=0)
        ctx.jobs.event(jid, "Retry from: " + back)
        ctx.pipeline.wake.set()
        return JSONResponse({"ok": True, "state": back})

    async def job_delete(request):
        jid = int(request.path_params["jid"])
        j = ctx.jobs.get(jid)
        if not j:
            return err("no such job", 404)
        if j["state"] == "upscaling":
            return err("this picture is in Topaz right now; wait for it to finish")
        ctx.pipeline.cleanup(j)
        ctx.pipeline.drop_thumb(jid)
        ctx.jobs.delete(jid)
        return JSONResponse({"ok": True})

    async def upload(request):
        args = await read_capture(request)
        if args is None:
            return err("send a form")
        return await new_job(request, *args)

    async def settings_get(request):
        return JSONResponse({"settings": ctx.settings.public(), "downscalers": DOWNSCALERS,
                             "output_formats": OUTPUT_FORMATS})

    async def settings_put(request):
        try:
            body = await request.json()
            ctx.settings.update(body if isinstance(body, dict) else {})
        except SettingsError as e:
            return err(str(e))
        except ValueError:
            return err("send JSON")
        ctx.pipeline.wake.set()
        return JSONResponse({"ok": True, "settings": ctx.settings.public()})

    async def settings_token(request):
        return JSONResponse({"ok": True, "token": ctx.settings.new_token()})

    async def albums(request):
        a = get_albums(force=request.query_params.get("refresh") == "1")
        return JSONResponse({"albums": a["list"], "error": a["error"] or None})

    async def immich_test(request):
        try:
            ctx.pipeline.immich().ping()
            n = len(get_albums(force=True)["list"])
        except ImmichError as e:
            return JSONResponse({"ok": False, "error": str(e)})
        return JSONResponse({"ok": True, "albums": n})

    async def topaz_cmd(request):
        name = request.path_params["cmd"]
        if name not in ("signin_check", "refresh_models", "open_signin"):
            return err("unknown command", 404)
        ctx.pipeline.command(name)
        return JSONResponse({"ok": True})

    async def extension_download(request):
        kind = request.path_params["kind"]
        if kind not in ("chrome", "firefox"):
            return err("unknown extension", 404)
        if not os.path.exists(os.path.join(EXTENSION, "manifest.json")):
            return err("the extension is not part of this copy of Foto Scale", 404)
        address = (request.query_params.get("address") or "").strip().rstrip("/")
        if not address:
            address = "%s://%s" % (request.headers.get("x-forwarded-proto") or request.url.scheme,
                                   request.headers.get("x-forwarded-host") or request.headers.get("host") or "")
        if not address.startswith(("http://", "https://")) or any(c in address for c in " \"'<>"):
            return err("the address must start with http:// or https://")
        if kind == "firefox" and signed_firefox():
            with open(signed_firefox(), "rb") as f:
                data = f.read()
        else:
            data = extension_zip(kind, address, ctx.settings.get("capture_token"))
        name = "foto-scale-%s-%s.%s" % ("chrome-edge" if kind == "chrome" else "firefox", VERSION,
                                        "zip" if kind == "chrome" else "xpi")
        # 0.2.3: ?install=1 (desktop Firefox): no "attachment", so Firefox offers to install it instead of saving it
        how = "inline" if kind == "firefox" and request.query_params.get("install") == "1" else "attachment"
        return Response(data, media_type="application/zip" if kind == "chrome" else "application/x-xpinstall",
                        headers={"Content-Disposition": '%s; filename="%s"' % (how, name), "Cache-Control": "no-store"})

    async def extension_info(request):
        return JSONResponse({"version": VERSION, "firefox_signed": bool(signed_firefox())})

    async def capture_token(request):
        return JSONResponse({"token": ctx.settings.get("capture_token")})

    novnc = os.environ.get("FOTOSCALE_NOVNC", "/usr/share/novnc")
    have_vnc = os.path.exists(os.path.join(novnc, "vnc.html"))

    async def vnc_index(request):
        if not have_vnc:
            return HTMLResponse("<p style='font-family:system-ui'>The Topaz browser view is only available inside the "
                                "Foto Scale app on your Umbrel.</p>", status_code=404)
        ctx.pipeline.command("open_signin")      # 0.1.4: opening the view opens the browser (see vnc_ws)
        return RedirectResponse("/vnc/vnc.html?path=vnc/websockify&autoconnect=1&resize=scale&reconnect=1"
                                "&show_dot=1&quality=6&compression=6", status_code=302)

    async def vnc_html(request):
        """0.1.5: noVNC's page opened without its settings (a reload, a bookmark, going back) showed a Connect button
        that tried the wrong address. Send it through /vnc/, which adds them and opens the Topaz browser."""
        if "path" not in request.query_params:
            return RedirectResponse("/vnc/", status_code=302)
        return FileResponse(os.path.join(novnc, "vnc.html"), media_type="text/html")

    async def vnc_ws(ws):
        """noVNC's connection, passed to the VNC server inside the container (never reachable from outside)."""
        try:
            import websockets
        except ImportError:
            await ws.close(code=1011)
            return
        sub = "binary" if "binary" in (ws.scope.get("subprotocols") or []) else None
        await ws.accept(subprotocol=sub)
        # 0.1.4: the view connecting is what opens the browser. The button's own request used to do it, but Harrbor
        # (and other app windows) open the view in the same tab, which cut that request off: a black screen.
        ctx.pipeline.command("open_signin")
        ctx.pipeline.viewers += 1                # 0.1.6: the browser stays open while someone is looking at it
        try:
            async with websockets.connect("ws://127.0.0.1:%s" % os.environ.get("FOTOSCALE_VNC_WS", "6080"),
                                          subprotocols=["binary"], max_size=None, open_timeout=10) as up:
                async def to_vnc():
                    while True:
                        m = await ws.receive()
                        if m["type"] == "websocket.disconnect":
                            return
                        if m.get("bytes") is not None:
                            await up.send(m["bytes"])
                        elif m.get("text") is not None:
                            await up.send(m["text"])

                async def to_page():
                    async for m in up:
                        if isinstance(m, bytes):
                            await ws.send_bytes(m)
                        else:
                            await ws.send_text(m)
                tasks = [asyncio.create_task(to_vnc()), asyncio.create_task(to_page())]
                await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
                for t in tasks:
                    t.cancel()
        except Exception:
            pass
        try:
            await ws.close()
        except Exception:
            pass
        finally:
            ctx.pipeline.viewers = max(0, ctx.pipeline.viewers - 1)
            ctx.pipeline.topaz_used = time.time()     # five more minutes after the view closes

    routes = [
        Route("/", index),
        Route("/vnc/", vnc_index),
        WebSocketRoute("/vnc/websockify", vnc_ws),
        Route("/api/health", health),
        Route("/api/status", status),
        Route("/api/jobs/{jid:int}", job_detail),
        Route("/api/jobs/{jid:int}/retry", job_retry, methods=["POST"]),
        Route("/api/jobs/{jid:int}/thumb", job_thumb),
        Route("/api/jobs/{jid:int}", job_delete, methods=["DELETE"]),
        Route("/api/upload", upload, methods=["POST"]),
        Route("/api/settings", settings_get),
        Route("/api/settings", settings_put, methods=["PUT"]),
        Route("/api/settings/token", settings_token, methods=["POST"]),
        Route("/api/settings/token", capture_token),
        Route("/api/albums", albums),
        Route("/api/immich/test", immich_test, methods=["POST"]),
        Route("/api/topaz/{cmd}", topaz_cmd, methods=["POST"]),
        Route("/api/upscale/models", upscale_models),
        Route("/api/upscale/jobs", upscale_jobs_list),
        Route("/api/upscale/jobs", upscale_jobs_create, methods=["POST"]),
        Route("/api/upscale/compress", upscale_compress, methods=["POST"]),
        Route("/api/upscale/jobs/{jid}", upscale_job_delete, methods=["DELETE"]),
        Route("/api/upscale/jobs/{jid}/retry", upscale_job_retry, methods=["POST"]),
        Route("/api/upscale/jobs/{jid}/thumb", upscale_job_thumb),
        Route("/api/extension", extension_info),
        Route("/api/extension/{kind}", extension_download),
        Route("/api/ext/ping", ext_ping),
        Route("/api/ext/albums", ext_albums),
        Route("/api/ext/capture", ext_capture, methods=["POST"]),
        Route("/api/ext/jobs", ext_jobs),
        Route("/api/ext/jobs/{jid:int}/thumb", ext_thumb),
        Route("/api/ext/worker/heartbeat", ext_worker_heartbeat, methods=["POST"]),
        Route("/api/ext/worker/pending-count", ext_worker_pending_count),
        Route("/api/ext/worker/claim", ext_worker_claim, methods=["POST"]),
        Route("/api/ext/worker/jobs/{jid}/source", ext_worker_source),
        Route("/api/ext/worker/jobs/{jid}/progress", ext_worker_progress, methods=["POST"]),
        Route("/api/ext/worker/jobs/{jid}/result", ext_worker_result, methods=["POST"]),
        Mount("/static", StaticFiles(directory=STATIC), name="static"),
    ]
    if have_vnc:
        routes.append(Route("/vnc/vnc.html", vnc_html))
        routes.append(Mount("/vnc", StaticFiles(directory=novnc), name="vnc"))
    app = Starlette(routes=routes, middleware=[Middleware(NoStore)])
    app.state.ctx = ctx
    return app


class NoStore:
    """API answers are never cached (the page polls them)."""

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or not scope["path"].startswith("/api/") or scope["path"].endswith("/thumb"):
            return await self.app(scope, receive, send)          # 0.2.6: previews may be kept by the browser

        async def wrapped(msg):
            if msg["type"] == "http.response.start":
                headers = [(k, v) for k, v in msg.get("headers", []) if k.lower() != b"cache-control"]
                headers.append((b"cache-control", b"no-store"))
                msg = dict(msg, headers=headers)
            await send(msg)
        return await self.app(scope, receive, wrapped)


def text(msg, status=200):
    return PlainTextResponse(msg, status_code=status)
