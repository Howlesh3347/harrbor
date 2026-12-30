import 'dart:async';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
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
  });

  final PhotoLibrary library;
  final HarrborConnectionController connection;
  final SettingsStore settings;
  final DeviceKind device;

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
        library: widget.library,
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

  Future<R?> kept();
  Future<R> ask();

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    final before = await kept();
    if (mounted && answer == null && before != null) setState(() => answer = before);
    await refresh();
  }

  Future<void> refresh() async {
    try {
      final now = await ask();
      if (mounted) {
        setState(() {
          answer = now;
          problem = null;
        });
      }
    } on PhotosException catch (error) {
      if (mounted) setState(() => problem = error.message);
    }
  }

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
      return waiting(widget.header, empty: pictures != null, nothing: 'No pictures yet');
    }
    final photos = widget.owner.widget;
    return PhotoGrid(
      key: _grid,
      library: _library,
      pictures: pictures,
      header: widget.header,
      size: widget.owner._size,
      onSize: (size) =>
          photos.settings.setDeviceOverride<int>(PhotosView.sizeKey, photos.device, size),
      hero: _hero,
      onRefresh: refresh,
      onOpen: (index) => unawaited(
        openPhotoViewer(
          context,
          library: _library,
          pictures: pictures,
          index: index,
          hero: _hero,
          onShown: (now) => _grid.currentState?.show(now),
        ),
      ),
    );
  }
}

class _Albums extends StatefulWidget {
  const _Albums({required this.library, required this.header, required this.onOpen});

  final PhotoLibrary library;
  final Widget header;
  final ValueChanged<Album> onOpen;

  @override
  State<_Albums> createState() => _AlbumsState();
}

class _AlbumsState extends State<_Albums> with _Asks<_Albums, List<Album>> {
  @override
  Future<List<Album>?> kept() => widget.library.keptAlbums();

  @override
  Future<List<Album>> ask() => widget.library.albums();

  @override
  Widget build(BuildContext context) {
    final albums = answer;
    if (albums == null || albums.isEmpty) {
      return waiting(widget.header, empty: albums != null, nothing: 'No albums yet');
    }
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
                  key: ValueKey('open_album_${album.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onOpen(album),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(t.radiusMd),
                          child: album.cover.isEmpty
                              ? ColoredBox(
                                  color: t.surfaceSubtle,
                                  child: Center(
                                    child: Icon(Icons.photo_album_outlined, color: t.textMuted),
                                  ),
                                )
                              : LayeredPicture(
                                  library: widget.library,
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
                        album.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.textTitle,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        album.count == 1 ? '1 picture' : '${album.count} pictures',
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
