import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'automation.dart';
import 'automation_view.dart';
import 'library.dart';
import 'photo_actions.dart';
import 'photo_grid.dart';
import 'photo_viewer.dart';
import 'photos_panel.dart';
import 'photos_prefs.dart';
import 'photos_settings.dart';
import 'slideshow.dart';
import 'uploads.dart';

/// Photos: a list of places at the side, and the one that is chosen.
class PhotosView extends StatefulWidget {
  const PhotosView({
    super.key,
    required this.library,
    required this.automation,
    required this.uploads,
    required this.section,
    required this.connection,
    required this.settings,
    required this.device,
    this.outlet = const SendOut(),
    this.pickFiles = pickPhotoFiles,
  });

  final PhotoLibrary library;
  final Automation automation;

  /// Goes on while Photos is closed.
  final Uploads uploads;

  /// Can be changed from outside, by a notification for example.
  final ValueNotifier<PhotosSection> section;
  final HarrborConnectionController connection;
  final SettingsStore settings;
  final DeviceKind device;
  final SendOut outlet;
  final Future<List<File>> Function({required bool phone}) pickFiles;

  /// From this width on the places are always there.
  static const double wide = 760;

  @override
  State<PhotosView> createState() => _PhotosViewState();
}

/// Lets you choose pictures and videos on this device.
Future<List<File>> pickPhotoFiles({required bool phone}) async {
  final picked = await FilePicker.pickFiles(
    dialogTitle: 'Add to Photos',
    // Windows' own filter leaves out AVIF, HEIC and RAW.
    type: phone ? FileType.media : FileType.any,
  );
  return [
    for (final f in picked)
      if (f.path case final path?) File(path),
  ];
}

class _PhotosViewState extends State<PhotosView> {
  late final prefs = PhotosPrefs(widget.settings, widget.device);
  late final _feed = WorkFeed(widget.automation);
  late final StreamSubscription<UploadResult> _results;
  Album? _album;
  bool _workSettings = false;
  bool _drawer = false;
  bool _dragged = false;
  bool _wasConnected = false;

  /// Counts up to ask for everything again.
  final _again = ValueNotifier<int>(0);

  PhotosSection get _section => widget.section.value;

  late final _do = PhotoActions(
    context: context,
    library: widget.library,
    refresh: _refresh,
    outlet: widget.outlet,
    prefs: prefs,
  );

  Future<void> _refresh() async {
    if (mounted) _again.value++;
    await _feed.refresh();
  }

  @override
  void initState() {
    super.initState();
    _wasConnected = widget.connection.isConnected;
    widget.connection.addListener(_connected);
    widget.section.addListener(_moved);
    _results = widget.uploads.results.listen(_uploaded);
    _feed.watch(often: false);
    // Room for the pictures around the one you look at, so nothing is decoded twice.
    final cache = PaintingBinding.instance.imageCache;
    final room = (widget.device == DeviceKind.desktop ? 500 : 256) << 20;
    if (cache.maximumSizeBytes < room) cache.maximumSizeBytes = room;
  }

  @override
  void dispose() {
    unawaited(_results.cancel());
    widget.section.removeListener(_moved);
    widget.connection.removeListener(_connected);
    _feed.dispose();
    _again.dispose();
    super.dispose();
  }

  /// Asks again once the server can be reached.
  void _connected() {
    final now = widget.connection.isConnected;
    if (now && !_wasConnected && mounted) unawaited(_refresh());
    _wasConnected = now;
  }

  void _moved() => setState(() {
        _album = null;
        _workSettings = false;
        _drawer = false;
      });

  void _go(PhotosSection section) {
    // Pressed again it goes back to the start of the place.
    if (section == _section) return _moved();
    widget.section.value = section;
  }

  void _uploaded(UploadResult result) {
    if (!mounted) return;
    unawaited(_refresh());
    final (:added, :known, :failed, :problem) = result;
    if (failed.isNotEmpty) {
      showHarrborToast(
        context,
        title: '${PhotoActions.many(failed.length)} not added',
        message: added + known == 0
            ? problem
            : '$problem The other ${added + known == 1 ? 'one is' : '${added + known} are'} in Photos.',
        icon: Icons.error_outline_rounded,
        actionLabel: 'Try again',
        onAction: () => widget.uploads.add(failed),
      );
    } else if (added + known > 0) {
      showHarrborToast(
        context,
        title: added == 0 ? 'Already in Photos' : 'Added ${PhotoActions.many(added)}',
        message: known > 0 && added > 0
            ? '${PhotoActions.many(known)} ${known == 1 ? 'was' : 'were'} already there.'
            : '',
      );
    }
  }

  Future<void> _addFiles([List<File>? files]) async {
    final chosen =
        files ?? await widget.pickFiles(phone: widget.device == DeviceKind.android);
    if (chosen.isEmpty || !mounted) return;
    final order = await _do.askForNew(
      title: 'Add ${chosen.length == 1 ? '1 file' : '${chosen.length} files'}',
      message: chosen.length == 1 ? chosen.single.uri.pathSegments.last : null,
      inside: _album,
    );
    if (order == null) return;
    widget.uploads.add([
      for (final file in chosen) Upload(file, mode: order.mode, album: order.album),
    ]);
  }

  void _add(BuildContext button) {
    final box = button.findRenderObject()! as RenderBox;
    unawaited(
      showHarrborMenu(
        context,
        position: box.localToGlobal(box.size.bottomLeft(Offset.zero)),
        items: [
          HarrborMenuItem(
            label: 'From this ${widget.device == DeviceKind.android ? 'phone' : 'PC'}',
            icon: Icons.upload_rounded,
            onSelected: () => unawaited(_addFiles()),
          ),
          HarrborMenuItem(
            label: 'From a link',
            icon: Icons.link_rounded,
            onSelected: () => unawaited(_do.addLink(widget.automation, inside: _album)),
          ),
        ],
      ),
    );
  }

  /// Opens a picture that Automation worked on.
  Future<void> _openPicture(String id) async {
    try {
      final all = arranged(await widget.library.pictures(), prefs);
      var at = all.indexWhere((p) => p.id == id);
      if (at < 0) {
        final stack = {for (final f in (await widget.library.details(id)).stack) f.id};
        at = all.indexWhere((p) => stack.contains(p.id));
      }
      if (!mounted) return;
      if (at < 0) throw const PhotosException('It is not in Photos any more.');
      final shown = ValueNotifier(all);
      await openPhotoViewer(
        context,
        actions: _do,
        pictures: shown,
        index: at,
        hero: (p) => 'work ${p.id}',
      );
      shown.dispose();
    } on PhotosException catch (error) {
      if (!mounted) return;
      showHarrborToast(
        context,
        title: 'Not opened',
        message: error.message,
        icon: Icons.error_outline_rounded,
      );
    }
  }

  Widget _header(String title, {Widget? trailing, bool page = false, required bool wide}) =>
      _Header(
        title: title,
        trailing: trailing,
        onPlaces: wide || page ? null : () => setState(() => _drawer = true),
      );

  Widget _tools({required bool wide}) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (!wide)
            HarrborIconButton(
              key: const ValueKey('photos_search'),
              icon: Icons.search_rounded,
              label: 'Search',
              onPressed: () => _go(PhotosSection.search),
            ),
          Builder(
            builder: (button) => HarrborIconButton(
              key: const ValueKey('photos_add'),
              icon: Icons.add_rounded,
              label: 'Add',
              onPressed: () => _add(button),
            ),
          ),
        ],
      );

  Widget _place({required bool wide}) {
    Widget pictures({Album? album, bool videos = false}) => _Pictures(
          key: ValueKey('pictures_${_section.name}'),
          owner: this,
          album: album,
          videos: videos,
          header: _header(
            _section.label,
            wide: wide,
            trailing: album == Album.trash ? null : _tools(wide: wide),
          ),
        );
    switch (_section) {
      case PhotosSection.all:
        return pictures();
      case PhotosSection.favourites:
        return pictures(album: Album.favourites);
      case PhotosSection.videos:
        return pictures(videos: true);
      case PhotosSection.trash:
        return pictures(album: Album.trash);
      case PhotosSection.search:
        return _Search(owner: this, header: (field) => _header('Search', wide: wide, trailing: field));
      case PhotosSection.settings:
        return PhotosSettings(prefs: prefs, header: _header('Settings', wide: wide));
      case PhotosSection.albums:
        final album = _album;
        if (album == null) {
          return _Albums(
            owner: this,
            header: _header('Albums', wide: wide, trailing: _tools(wide: wide)),
            onOpen: (album) => setState(() => _album = album),
          );
        }
        return HarrborSubpage(
          onBack: () => setState(() => _album = null),
          child: _Pictures(
            key: ValueKey('album_${album.id}'),
            owner: this,
            album: album,
            header: _header(album.name, wide: wide, page: true, trailing: _tools(wide: true)),
          ),
        );
      case PhotosSection.automation:
        if (_workSettings) {
          return HarrborSubpage(
            onBack: () => setState(() => _workSettings = false),
            child: AutomationSettings(
              automation: widget.automation,
              library: widget.library,
              outlet: widget.outlet,
              header: _header('Automation settings', wide: wide, page: true),
            ),
          );
        }
        return AutomationView(
          feed: _feed,
          header: (trailing) => _header('Automation', wide: wide, trailing: trailing),
          onAdd: _add,
          onSettings: () => setState(() => _workSettings = true),
          onPicture: (id) => unawaited(_openPicture(id)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborBackHandler(
      onBack: () {
        if (_drawer) {
          setState(() => _drawer = false);
        } else if (_album != null || _workSettings) {
          _moved();
        } else if (_section != PhotosSection.all) {
          widget.section.value = PhotosSection.all;
        } else {
          return false;
        }
        return true;
      },
      child: LayoutBuilder(
        builder: (context, space) {
          final wide = space.maxWidth >= PhotosView.wide;
          Widget panel({required bool open, required VoidCallback onFold}) => ListenableBuilder(
                listenable: _feed,
                builder: (context, _) => PhotosPanel(
                  section: _section,
                  onSection: _go,
                  open: open,
                  onFold: onFold,
                  work: _feed.open,
                ),
              );
          final page = Column(
            children: [
              Expanded(child: _place(wide: wide)),
              _UploadBar(uploads: widget.uploads),
            ],
          );
          final Widget body;
          if (wide) {
            body = Row(
              children: [
                panel(
                  open: prefs.panelOpen,
                  onFold: () => setState(() => prefs.panelOpen = !prefs.panelOpen),
                ),
                VerticalDivider(width: 0.5, thickness: 0.5, color: t.borderSubtle),
                Expanded(child: page),
              ],
            );
          } else {
            body = Stack(
              children: [
                Positioned.fill(child: page),
                if (_drawer)
                  Positioned.fill(
                    child: GestureDetector(
                      key: const ValueKey('places_outside'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _drawer = false),
                    ),
                  ),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    ignoring: !_drawer,
                    child: ExcludeSemantics(
                      excluding: !_drawer,
                      child: AnimatedSlide(
                        offset: _drawer ? Offset.zero : const Offset(-1.05, 0),
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: GestureDetector(
                          onHorizontalDragEnd: (d) {
                            if ((d.primaryVelocity ?? 0) < -150) setState(() => _drawer = false);
                          },
                          child: Material(
                            key: const ValueKey('places'),
                            color: t.menuFill.withAlpha(255),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.horizontal(
                                right: Radius.circular(t.radiusWindow),
                              ),
                              side: BorderSide(color: t.glassBorder),
                            ),
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: MediaQuery.paddingOf(context).bottom,
                              ),
                              child: panel(
                                open: true,
                                onFold: () => setState(() => _drawer = false),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }
          if (widget.device != DeviceKind.desktop) return body;
          return DropTarget(
            onDragEntered: (_) => setState(() => _dragged = true),
            onDragExited: (_) => setState(() => _dragged = false),
            onDragDone: (details) {
              setState(() => _dragged = false);
              final files = [
                for (final item in details.files)
                  if (FileSystemEntity.isFileSync(item.path)) File(item.path),
              ];
              if (files.isNotEmpty) unawaited(_addFiles(files));
            },
            child: Stack(
              children: [
                Positioned.fill(child: body),
                if (_dragged)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: t.brandLightest, width: 2),
                          borderRadius: BorderRadius.circular(t.radiusWindow),
                        ),
                        child: Center(
                          child: HarrborStatusBadge(
                            label: _album == null ? 'Drop to add' : 'Drop to add to ${_album!.name}',
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.trailing, this.onPlaces});

  final String title;
  final Widget? trailing;

  /// Opens the list of places, where that is not always there.
  final VoidCallback? onPlaces;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, space) => Padding(
          padding: HarrborWindow.contentPadding(space.maxWidth).copyWith(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (onPlaces != null) ...[
                HarrborIconButton(
                  key: const ValueKey('photos_places'),
                  icon: Icons.menu_rounded,
                  label: 'Places',
                  onPressed: onPlaces,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(child: HarrborWindowHeader(title: title, trailing: trailing)),
            ],
          ),
        ),
      );
}

/// How far the uploads are, below everything else in Photos.
class _UploadBar extends StatelessWidget {
  const _UploadBar({required this.uploads});

  final Uploads uploads;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: uploads,
        builder: (context, _) {
          final now = uploads.now;
          if (now == null) return const SizedBox.shrink();
          final t = HarrborTheme.tokensOf(context);
          final count = uploads.total == 1 ? '' : '${uploads.done + 1} of ${uploads.total}, ';
          return Padding(
            key: const ValueKey('upload_bar'),
            padding: EdgeInsets.fromLTRB(18, 8, 10, 8 + MediaQuery.paddingOf(context).bottom),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        // All of it is there: the server puts it in its place.
                        now.part >= 1 ? 'Finishing $count${now.name}' : 'Adding $count${now.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: t.textSecondary, fontSize: 13),
                      ),
                      const SizedBox(height: 7),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: uploads.part,
                          minHeight: 4,
                          color: t.accent,
                          backgroundColor: t.meterTrack,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                HarrborIconButton(
                  key: const ValueKey('upload_stop'),
                  icon: Icons.close_rounded,
                  label: 'Stop',
                  onPressed: uploads.stop,
                ),
              ],
            ),
          );
        },
      );
}

/// Pictures in the order that is set, and only the videos if [videos]. The same
/// list again for the same question, so nothing is laid out anew.
List<Picture> arranged(List<Picture> all, PhotosPrefs prefs, {bool videos = false}) {
  if (!videos && !prefs.oldestFirst) return all;
  final known = _arranged[all];
  if (known != null && known.oldest == prefs.oldestFirst && known.videos == videos) {
    return known.pictures;
  }
  var pictures = [for (final p in all) if (!videos || p.isVideo) p];
  if (prefs.oldestFirst) pictures = pictures.reversed.toList();
  _arranged[all] = (oldest: prefs.oldestFirst, videos: videos, pictures: pictures);
  return pictures;
}

final _arranged = Expando<({bool oldest, bool videos, List<Picture> pictures})>();

class _Search extends StatefulWidget {
  const _Search({required this.owner, required this.header});

  final _PhotosViewState owner;
  final Widget Function(Widget field) header;

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _typing;
  String _words = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _typing?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          widget.header(
            SizedBox(
              width: 320,
              child: HarrborSearchField(
                controller: _text,
                focusNode: _focus,
                hintText: 'Name, album, tag, date or camera',
                onChanged: (words) {
                  _typing?.cancel();
                  _typing = Timer(const Duration(milliseconds: 300), () {
                    if (mounted) setState(() => _words = words.trim());
                  });
                },
              ),
            ),
          ),
          Expanded(
            child: _words.isEmpty
                ? const HarrborEmptyState(
                    icon: Icons.search_rounded,
                    title: 'Find pictures',
                    message: 'For example a file name, an album and a month: '
                        'wallpapers december 2026.',
                  )
                : _Pictures(
                    key: ValueKey('search_$_words'),
                    owner: widget.owner,
                    words: _words,
                    header: const SizedBox.shrink(),
                  ),
          ),
        ],
      );
}

/// Shows what is on this device at once, and then what the server says.
mixin _Asks<T extends StatefulWidget, R> on State<T> {
  R? answer;
  String? problem;
  Timer? _again;

  Future<R?> kept();
  Future<R> ask();

  /// Says that something changed.
  Listenable get news;

  void _heard() => unawaited(refresh());

  @override
  void initState() {
    super.initState();
    unawaited(_start());
    news.addListener(_heard);
    // Costs next to nothing while nothing changes, see `ETag` in photos.py.
    _again = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState case null || AppLifecycleState.resumed) {
        unawaited(refresh());
      }
    });
  }

  @override
  void dispose() {
    news.removeListener(_heard);
    _again?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final before = await kept();
    if (mounted && answer == null && before != null) setState(() => answer = before);
    await refresh();
  }

  Future<void> refresh() async {
    try {
      final now = await ask();
      if (mounted && (!identical(now, answer) || problem != null)) {
        setState(() {
          answer = now;
          problem = null;
        });
        arrived(now);
      }
    } on PhotosException catch (error) {
      if (mounted) setState(() => problem = error.message);
    }
  }

  void arrived(R now) {}

  /// Until there is an answer, or when it is empty.
  Widget waiting(Widget header, {required bool empty, required String nothing}) => Column(
        children: [
          header,
          Expanded(
            child: empty || problem != null
                ? HarrborEmptyState(
                    icon: Icons.photo_library_outlined,
                    title: empty ? nothing : 'Not reachable',
                    message: empty ? '' : problem!,
                    action: empty
                        ? null
                        : HarrborButton(label: 'Try again', onPressed: () => unawaited(refresh())),
                  )
                : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        ],
      );
}

class _Pictures extends StatefulWidget {
  const _Pictures({
    super.key,
    required this.owner,
    required this.header,
    this.album,
    this.videos = false,
    this.words = '',
  });

  final _PhotosViewState owner;
  final Widget header;
  final Album? album;
  final bool videos;

  /// Searches for them.
  final String words;

  @override
  State<_Pictures> createState() => _PicturesState();
}

class _PicturesState extends State<_Pictures> with _Asks<_Pictures, List<Picture>> {
  final _grid = GlobalKey<PhotoGridState>();

  /// For the viewer, which stays open while the list changes.
  final _shown = ValueNotifier<List<Picture>>(const []);
  Set<String> _chosen = const {};

  late final _do = PhotoActions(
    context: context,
    library: _library,
    refresh: refresh,
    outlet: widget.owner.widget.outlet,
    prefs: _prefs,
  );

  @override
  late final Listenable news = widget.owner._again;

  PhotosPrefs get _prefs => widget.owner.prefs;
  List<Picture> get _pictures => arranged(answer!, _prefs, videos: widget.videos);

  Album? get _album => widget.album;
  bool get _inTrash => _album == Album.trash;

  @override
  void arrived(List<Picture> now) {
    _shown.value = _pictures;
    final there = {for (final p in now) p.id};
    if (!there.containsAll(_chosen)) setState(() => _chosen = _chosen.intersection(there));
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  void _choose(Set<String> chosen) => setState(() => _chosen = chosen);

  /// Does something with what is chosen, and is done choosing when it worked.
  Future<void> _with(Future<bool> Function(List<String> pictures) work) async {
    // In the order they are shown.
    final pictures = [for (final p in _pictures) if (_chosen.contains(p.id)) p.id];
    if (pictures.isNotEmpty && await work(pictures) && mounted) _choose(const {});
  }

  List<PictureRef> _refs(List<String> pictures) => [
        for (final p in _pictures)
          if (pictures.contains(p.id)) (id: p.id, version: p.version),
      ];

  List<_Deed> _deeds() {
    final album = _album;
    final one = _chosen.length == 1
        ? _pictures.where((p) => p.id == _chosen.first).firstOrNull
        : null;
    final allFavourite =
        _pictures.where((p) => _chosen.contains(p.id)).every((p) => p.favourite);
    if (_inTrash) {
      return [
        _Deed('restore', 'Restore', Icons.restore_from_trash_outlined, () => _with(_do.restore)),
        _Deed(
          'delete',
          'Delete for good',
          Icons.delete_forever_outlined,
          () => _with(_do.deleteForGood),
          destructive: true,
        ),
      ];
    }
    return [
      _Deed(
        'send',
        _do.canShare ? 'Share' : 'Save to Downloads',
        _do.canShare ? Icons.share_outlined : Icons.download_rounded,
        () => _with((p) => _do.send(_refs(p))),
      ),
      _Deed('album', 'Add to album', Icons.add_photo_alternate_outlined, () => _with(_do.addToAlbum)),
      _Deed(
        'automate',
        'Automate',
        Icons.auto_awesome_outlined,
        () => _with((p) => _do.automate(p, inside: album)),
      ),
      if (_chosen.length > 1)
        _Deed('stack', 'Stack', Icons.filter_none_rounded, () => _with(_do.stack)),
      _Deed(
        'delete',
        'Delete',
        Icons.delete_outline_rounded,
        () => _with(_do.trash),
        destructive: true,
      ),
      _Deed(
        'favourite',
        allFavourite ? 'Not a favourite' : 'Favourite',
        allFavourite ? Icons.heart_broken_outlined : Icons.favorite_border_rounded,
        () => _with((p) => _do.favourite(p, on: !allFavourite)),
        rare: true,
      ),
      _Deed(
        'slides',
        'Slideshow',
        Icons.slideshow_rounded,
        () => _with((chosen) async {
          await openSlideshow(
            context,
            library: _library,
            prefs: _prefs,
            pictures: [for (final p in _pictures) if (chosen.contains(p.id)) p],
          );
          return false;
        }),
        rare: true,
      ),
      if (_do.canShare)
        _Deed(
          'keep',
          'Save to this phone',
          Icons.download_rounded,
          () => _with((p) => _do.send(_refs(p), keep: true)),
          rare: true,
        ),
      if (one != null && one.stack > 1)
        _Deed(
          'unstack',
          'Take the stack apart',
          Icons.layers_clear_outlined,
          () => _with((p) => _do.unstack(p.first)),
          rare: true,
        ),
      if (album != null && album.isYours)
        _Deed(
          'out',
          'Take out of ${album.name}',
          Icons.photo_album_outlined,
          () => _with((p) => _do.takeOutOfAlbum(album, p)),
          rare: true,
        ),
    ];
  }

  void _menu(Offset position, Iterable<_Deed> deeds, {bool all = true}) => unawaited(
        showHarrborMenu(
          context,
          position: position,
          items: [
            for (final deed in deeds)
              HarrborMenuItem(
                label: deed.label,
                icon: deed.icon,
                destructive: deed.destructive,
                onSelected: () => unawaited(deed.work()),
              ),
            if (all)
              HarrborMenuItem(
                label: 'Choose all',
                icon: Icons.select_all_rounded,
                onSelected: () => _choose({for (final p in _pictures) p.id}),
              ),
          ],
        ),
      );

  PhotoLibrary get _library => widget.owner.widget.library;

  @override
  Future<List<Picture>?> kept() async =>
      widget.words.isEmpty ? _library.keptPictures(album: widget.album?.id) : null;

  @override
  Future<List<Picture>> ask() => widget.words.isEmpty
      ? _library.pictures(album: widget.album?.id)
      : _library.search(widget.words);

  Object _hero(Picture picture) => 'picture ${widget.album?.id} ${widget.words} ${picture.id}';

  @override
  Widget build(BuildContext context) {
    final pictures = answer == null ? null : _pictures;
    if (pictures == null || pictures.isEmpty) {
      return waiting(
        widget.header,
        empty: pictures != null,
        nothing: _inTrash
            ? 'The trash is empty'
            : _album == Album.favourites
                ? 'No favourites yet'
                : widget.words.isNotEmpty
                    ? 'Nothing found'
                    : widget.videos
                        ? 'No videos yet'
                        : 'No pictures yet',
      );
    }
    final grid = PhotoGrid(
      key: _grid,
      library: _library,
      pictures: pictures,
      header: widget.header,
      size: _prefs.gridSize,
      onSize: (size) => _prefs.gridSize = size,
      look: GridLook.of(_prefs),
      hero: _hero,
      onRefresh: refresh,
      selected: _chosen,
      onSelect: _choose,
      onMenu: (picture, position) {
        if (!_chosen.contains(picture.id)) _choose({picture.id});
        _menu(position, _deeds());
      },
      onOpen: (index) => unawaited(
        openPhotoViewer(
          context,
          actions: _do,
          album: _album,
          pictures: _shown..value = pictures,
          index: index,
          hero: _hero,
          onShown: (now) => _grid.currentState?.show(now),
        ),
      ),
    );
    return HarrborBackHandler(
      onBack: () {
        if (_chosen.isEmpty) return false;
        _choose(const {});
        return true;
      },
      child: Stack(
        children: [
          Positioned.fill(child: grid),
          Positioned(
            left: 10,
            right: 10,
            bottom: MediaQuery.paddingOf(context).bottom + 12,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: _chosen.isEmpty
                  ? const SizedBox.shrink()
                  : _ChosenBar(
                      count: _chosen.length,
                      deeds: _deeds(),
                      onDone: () => _choose(const {}),
                      onMore: _menu,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Something to do with the pictures that are chosen.
class _Deed {
  const _Deed(
    this.id,
    this.label,
    this.icon,
    this.work, {
    this.destructive = false,
    this.rare = false,
  });

  final String id;
  final String label;
  final IconData icon;
  final Future<void> Function() work;
  final bool destructive;

  /// Under More.
  final bool rare;
}

/// How many are chosen, and what can be done with them.
class _ChosenBar extends StatelessWidget {
  const _ChosenBar({
    required this.count,
    required this.deeds,
    required this.onDone,
    required this.onMore,
  });

  final int count;
  final List<_Deed> deeds;
  final VoidCallback onDone;
  final void Function(Offset position, Iterable<_Deed> deeds) onMore;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Center(
      child: DecoratedBox(
        key: const ValueKey('chosen_bar'),
        decoration: ShapeDecoration(
          color: t.menuFill.withAlpha(255),
          shape: StadiumBorder(side: BorderSide(color: t.glassBorder)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                HarrborIconButton(
                  key: const ValueKey('chosen_done'),
                  icon: Icons.close_rounded,
                  label: 'Done',
                  onPressed: onDone,
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 2, right: 8),
                  child: Text(
                    '$count',
                    style: TextStyle(color: t.textTitle, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                for (final deed in deeds)
                  if (!deed.rare)
                    HarrborIconButton(
                      key: ValueKey('chosen_${deed.id}'),
                      icon: deed.icon,
                      label: deed.label,
                      onPressed: () => unawaited(deed.work()),
                    ),
                Builder(
                  builder: (button) => HarrborIconButton(
                    key: const ValueKey('chosen_more'),
                    icon: Icons.more_vert_rounded,
                    label: 'More',
                    onPressed: () {
                      final box = button.findRenderObject()! as RenderBox;
                      onMore(box.localToGlobal(Offset.zero), deeds.where((d) => d.rare));
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Albums extends StatefulWidget {
  const _Albums({required this.owner, required this.header, required this.onOpen});

  final _PhotosViewState owner;
  final Widget header;
  final ValueChanged<Album> onOpen;

  @override
  State<_Albums> createState() => _AlbumsState();
}

class _AlbumsState extends State<_Albums> with _Asks<_Albums, List<Album>> {
  PhotoLibrary get _library => widget.owner.widget.library;
  late final _do = PhotoActions(
    context: context,
    library: _library,
    refresh: refresh,
    prefs: widget.owner.prefs,
  );

  @override
  late final Listenable news = widget.owner._again;

  void _menu(Album album, Offset position) {
    unawaited(
      showHarrborMenu(
        context,
        position: position,
        items: [
          HarrborMenuItem(
            label: 'Rename',
            icon: Icons.drive_file_rename_outline_rounded,
            onSelected: () => unawaited(_do.renameAlbum(album)),
          ),
          HarrborMenuItem(
            label: 'Delete album',
            icon: Icons.delete_outline_rounded,
            destructive: true,
            onSelected: () => unawaited(_do.deleteAlbum(album)),
          ),
        ],
      ),
    );
  }

  @override
  Future<List<Album>?> kept() => _library.keptAlbums();

  @override
  Future<List<Album>> ask() => _library.albums();

  @override
  Widget build(BuildContext context) {
    final yours = answer;
    if (yours == null) return waiting(widget.header, empty: false, nothing: '');
    // The last one, null, makes a new one.
    final albums = <Album?>[...yours, null];
    final t = HarrborTheme.tokensOf(context);
    return RefreshIndicator(
      onRefresh: refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: widget.header),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, MediaQuery.paddingOf(context).bottom + 16),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 230,
                mainAxisSpacing: 16,
                crossAxisSpacing: 14,
                childAspectRatio: 0.8,
              ),
              itemCount: albums.length,
              itemBuilder: (context, n) {
                final album = albums[n];
                return GestureDetector(
                  key: ValueKey('open_album_${album?.id ?? 'new'}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => album == null ? unawaited(_do.newAlbum()) : widget.onOpen(album),
                  onLongPressStart:
                      album == null ? null : (d) => _menu(album, d.globalPosition),
                  onSecondaryTapUp:
                      album == null ? null : (d) => _menu(album, d.globalPosition),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(t.radiusMd),
                          child: album == null || album.cover.isEmpty
                              ? ColoredBox(
                                  color: t.surfaceSubtle,
                                  child: Center(
                                    child: Icon(
                                      album == null
                                          ? Icons.add_rounded
                                          : Icons.photo_album_outlined,
                                      color: t.textMuted,
                                    ),
                                  ),
                                )
                              : LayeredPicture(
                                  library: _library,
                                  id: album.cover,
                                  version: '',
                                  size: PictureSize.tile,
                                  fit: BoxFit.cover,
                                  background: t.surfaceSubtle,
                                ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        album?.name ?? 'New album',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.textTitle,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        album != null ? PhotoActions.many(album.count) : '',
                        style: TextStyle(color: t.textMuted, fontSize: 12.5),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
