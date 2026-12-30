import 'dart:async';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'photo_actions.dart';
import 'photo_grid.dart';
import 'photo_viewer.dart';

/// Photos: all pictures, or the albums and the pictures in one.
class PhotosView extends StatefulWidget {
  const PhotosView({
    super.key,
    required this.library,
    required this.connection,
    required this.settings,
    required this.device,
    this.outlet = const SendOut(),
  });

  final PhotoLibrary library;
  final HarrborConnectionController connection;
  final SettingsStore settings;
  final DeviceKind device;
  final SendOut outlet;

  static const String sizeKey = 'photos.grid_size';

  @override
  State<PhotosView> createState() => _PhotosViewState();
}

class _PhotosViewState extends State<PhotosView> {
  bool _albumsPage = false;
  Album? _album;
  bool _wasConnected = false;

  @override
  void initState() {
    super.initState();
    _wasConnected = widget.connection.isConnected;
    widget.connection.addListener(_connected);
    // Room for the pictures around the one you look at, so nothing is decoded twice.
    final cache = PaintingBinding.instance.imageCache;
    final room = (widget.device == DeviceKind.desktop ? 500 : 256) << 20;
    if (cache.maximumSizeBytes < room) cache.maximumSizeBytes = room;
  }

  @override
  void dispose() {
    widget.connection.removeListener(_connected);
    super.dispose();
  }

  /// Asks again once the server can be reached.
  void _connected() {
    final now = widget.connection.isConnected;
    if (now && !_wasConnected && mounted) setState(() {});
    _wasConnected = now;
  }

  int? get _size {
    final size = widget.settings.resolve<int>(PhotosView.sizeKey, device: widget.device, fallback: -1);
    return size < 0 ? null : size;
  }

  @override
  Widget build(BuildContext context) {
    final album = _album;
    final pages = HarrborSegmented<bool>(
      options: const [
        HarrborOption(value: false, label: 'All'),
        HarrborOption(value: true, label: 'Albums'),
      ],
      value: _albumsPage,
      onChanged: (albums) => setState(() => _albumsPage = albums),
    );
    final Widget page;
    if (album != null) {
      page = HarrborSubpage(
        onBack: () => setState(() => _album = null),
        child: _Pictures(
          key: ValueKey('album_${album.id}'),
          owner: this,
          album: album,
          header: _Header(title: album.name),
        ),
      );
    } else if (_albumsPage) {
      page = _Albums(
        owner: this,
        header: _Header(title: 'Photos', trailing: pages),
        onOpen: (album) => setState(() => _album = album),
      );
    } else {
      page = _Pictures(
        key: const ValueKey('all_pictures'),
        owner: this,
        header: _Header(title: 'Photos', trailing: pages),
      );
    }
    return HarrborBackHandler(
      onBack: () {
        if (_album == null) return false;
        setState(() => _album = null);
        return true;
      },
      child: page,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, space) => Padding(
          padding: HarrborWindow.contentPadding(space.maxWidth).copyWith(bottom: 14),
          child: SizedBox(
            width: double.infinity,
            child: HarrborWindowHeader(title: title, trailing: trailing),
          ),
        ),
      );
}

/// Shows what is on this device at once, and then what the server says.
mixin _Asks<T extends StatefulWidget, R> on State<T> {
  R? answer;
  String? problem;
  Timer? _again;

  Future<R?> kept();
  Future<R> ask();

  @override
  void initState() {
    super.initState();
    unawaited(_start());
    // Costs next to nothing while nothing changes, see `ETag` in photos.py.
    _again = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState case null || AppLifecycleState.resumed) {
        unawaited(refresh());
      }
    });
  }

  @override
  void dispose() {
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
  const _Pictures({super.key, required this.owner, required this.header, this.album});

  final _PhotosViewState owner;
  final Widget header;
  final Album? album;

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
  );

  Album? get _album => widget.album;
  bool get _inTrash => _album == Album.trash;

  @override
  void arrived(List<Picture> now) {
    _shown.value = now;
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
    final pictures = [for (final p in answer!) if (_chosen.contains(p.id)) p.id];
    if (pictures.isNotEmpty && await work(pictures) && mounted) _choose(const {});
  }

  List<PictureRef> _refs(List<String> pictures) => [
        for (final p in answer!)
          if (pictures.contains(p.id)) (id: p.id, version: p.version),
      ];

  List<_Deed> _deeds() {
    final album = _album;
    final one = _chosen.length == 1
        ? answer!.where((p) => p.id == _chosen.first).firstOrNull
        : null;
    final allFavourite =
        answer!.where((p) => _chosen.contains(p.id)).every((p) => p.favourite);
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
        'foto_scale',
        'Send to Foto Scale',
        Icons.hd_outlined,
        () => _with((p) => _do.fotoScale(p, inside: album)),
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
                onSelected: () => _choose({for (final p in answer!) p.id}),
              ),
          ],
        ),
      );

  PhotoLibrary get _library => widget.owner.widget.library;

  @override
  Future<List<Picture>?> kept() => _library.keptPictures(album: widget.album?.id);

  @override
  Future<List<Picture>> ask() => _library.pictures(album: widget.album?.id);

  Object _hero(Picture picture) => 'picture ${widget.album?.id} ${picture.id}';

  @override
  Widget build(BuildContext context) {
    final pictures = answer;
    if (pictures == null || pictures.isEmpty) {
      return waiting(
        widget.header,
        empty: pictures != null,
        nothing: _inTrash
            ? 'The trash is empty'
            : _album == Album.favourites
                ? 'No favourites yet'
                : 'No pictures yet',
      );
    }
    final photos = widget.owner.widget;
    final grid = PhotoGrid(
      key: _grid,
      library: _library,
      pictures: pictures,
      header: widget.header,
      size: widget.owner._size,
      onSize: (size) =>
          photos.settings.setDeviceOverride<int>(PhotosView.sizeKey, photos.device, size),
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
  late final _do = PhotoActions(context: context, library: _library, refresh: refresh);

  void _menu(Album album, Offset position) {
    if (!album.isYours) return;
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
    final albums = <Album?>[...yours, null, Album.favourites, Album.trash];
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
                                      switch (album) {
                                        null => Icons.add_rounded,
                                        Album.favourites => Icons.favorite_border_rounded,
                                        Album.trash => Icons.delete_outline_rounded,
                                        _ => Icons.photo_album_outlined,
                                      },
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
                        album != null && album.isYours ? PhotoActions.many(album.count) : '',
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
