import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'src/models.dart';

export 'src/models.dart';

/// Swappable photos client backed by Google Drive + `harrbor-api` SQLite index.
class PhotosModule extends HarrborModule {
  const PhotosModule({
    this.source = const SampleImmichPhotoSource(),
  });

  final PhotoLibrarySource source;

  @override
  String get id => 'mod_photos';

  @override
  String get displayName => 'Photos';

  @override
  String get description =>
      'Google Drive gallery, variable zoom grid, swipe viewer, and compare slider.';

  @override
  ModuleCategory get category => ModuleCategory.media;

  @override
  IconData get icon => Icons.photo_library_outlined;

  @override
  Set<DeviceKind> get supportedDevices =>
      const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => false;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    return _PhotosTimelineView(
      fallbackPhotos: source.listPhotos(),
      connection: host.connection,
      onOpenFotoScale: () => host.openModule('mod_fotosuper'),
    );
  }
}

class _PhotosTimelineView extends StatefulWidget {
  const _PhotosTimelineView({
    required this.fallbackPhotos,
    required this.connection,
    required this.onOpenFotoScale,
  });

  final List<PhotoAsset> fallbackPhotos;
  final HarrborConnectionController connection;
  final VoidCallback onOpenFotoScale;

  @override
  State<_PhotosTimelineView> createState() => _PhotosTimelineViewState();
}

class _PhotosTimelineViewState extends State<_PhotosTimelineView> {
  double _columns = 3;
  int? _viewerIndex;
  bool _compareMode = false;
  PageController? _pageController;
  List<PhotoAsset>? _livePhotos;

  @override
  void initState() {
    super.initState();
    widget.connection.addListener(_refreshIfConnected);
    _refreshIfConnected();
  }

  @override
  void dispose() {
    widget.connection.removeListener(_refreshIfConnected);
    _pageController?.dispose();
    super.dispose();
  }

  Future<void> _refreshIfConnected() async {
    final client = widget.connection.client;
    if (client == null) return;
    try {
      final rows = await client.fetchPhotos();
      if (rows.isEmpty) {
        if (mounted) setState(() => _livePhotos = null);
        return;
      }
      final mapped = rows.map((r) {
        final id = '${r['id'] ?? ''}';
        final w = (r['width'] as num?)?.toInt() ?? 0;
        final h = (r['height'] as num?)?.toInt() ?? 0;
        final bytes = (r['size_bytes'] as num?)?.toInt() ?? 0;
        final mb = bytes > 0 ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB' : 'WebP';
        return PhotoAsset(
          id: id,
          title: '${r['title'] ?? 'Photo'}',
          dateGroup: 'Drive library',
          dimensionsLabel: w > 0 && h > 0 ? '$w × $h' : 'Original',
          sizeLabel: mb,
          previewColors: const [Color(0xFF152940), Color(0xFFD4AF37)],
          isStacked: r['is_stacked'] == true,
          upscaledLabel: '${r['upscaled_label'] ?? 'Upscaled 6x'}',
          thumbUrl: client.photoThumbUrl(id),
          fileUrl: client.photoFileUrl(id),
          upscaledUrl: r['is_stacked'] == true
              ? client.photoFileUrl(id, upscaled: true)
              : null,
        );
      }).toList(growable: false);

      if (mounted) setState(() => _livePhotos = mapped);
    } catch (_) {
      // Keep local preview fallback when offline.
    }
  }

  List<PhotoAsset> get _photos => _livePhotos ?? widget.fallbackPhotos;

  void _openViewer(int index) {
    _pageController?.dispose();
    _pageController = PageController(initialPage: index);
    setState(() {
      _viewerIndex = index;
      _compareMode = false;
    });
  }

  void _closeViewer() {
    setState(() {
      _viewerIndex = null;
      _compareMode = false;
    });
  }

  Map<String, List<int>> get _groupedIndices {
    final map = <String, List<int>>{};
    final list = _photos;
    for (int i = 0; i < list.length; i++) {
      map.putIfAbsent(list[i].dateGroup, () => []).add(i);
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    if (_viewerIndex != null) {
      return _buildViewer(context);
    }

    final t = HarrborTheme.tokensOf(context);
    final groups = _groupedIndices;
    final isLive = _livePhotos != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxCols = constraints.maxWidth >= HarrborTheme.desktopBreakpoint
            ? 6.0
            : 5.0;
        final colCount = _columns.round().clamp(1, maxCols.toInt());

        return Column(
          children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: t.spaceMd,
                vertical: t.spaceSm,
              ),
              decoration: BoxDecoration(
                color: t.surfaceSubtle,
                border: Border(bottom: BorderSide(color: t.borderSubtle)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: t.spaceSm,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Photos',
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      HarrborStatusBadge(
                        label: isLive ? 'Live Drive' : 'Drive preview',
                        tone: isLive
                            ? HarrborBadgeTone.healthy
                            : HarrborBadgeTone.neutral,
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Zoom out',
                        visualDensity: VisualDensity.compact,
                        onPressed: colCount < maxCols.toInt()
                            ? () => setState(
                                () => _columns = (colCount + 1).toDouble())
                            : null,
                        icon: const Icon(Icons.zoom_out, size: 19),
                      ),
                      SizedBox(
                        width: constraints.maxWidth >= 520 ? 110 : 76,
                        child: Slider(
                          key: const ValueKey('photos_zoom_slider'),
                          value: colCount.toDouble(),
                          min: 1,
                          max: maxCols,
                          divisions: maxCols.toInt() - 1,
                          onChanged: (v) => setState(() => _columns = v),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Zoom in',
                        visualDensity: VisualDensity.compact,
                        onPressed: colCount > 1
                            ? () => setState(
                                () => _columns = (colCount - 1).toDouble())
                            : null,
                        icon: const Icon(Icons.zoom_in, size: 19),
                      ),
                      const SizedBox(width: 4),
                      HarrborStatusBadge(label: '${colCount}x'),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(t.spaceMd),
                children: [
                  for (final entry in groups.entries) ...[
                    HarrborSectionHeader(title: entry.key),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: colCount,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 1.0,
                      ),
                      itemCount: entry.value.length,
                      itemBuilder: (context, idx) {
                        final photoIndex = entry.value[idx];
                        final photo = _photos[photoIndex];
                        return _PhotoTile(
                          photo: photo,
                          authHeaders: widget.connection.authHeaders,
                          onTap: () => _openViewer(photoIndex),
                        );
                      },
                    ),
                    SizedBox(height: t.spaceLg),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildViewer(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final active = _photos[_viewerIndex!];

    return Column(
      children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: t.spaceSm, vertical: 6),
          decoration: BoxDecoration(
            color: t.surfaceSubtle,
            border: Border(bottom: BorderSide(color: t.borderSubtle)),
          ),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('viewer_back_button'),
                tooltip: 'Exit viewer',
                onPressed: _closeViewer,
                icon: Icon(Icons.arrow_back, color: t.textPrimary),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      active.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: t.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${active.dimensionsLabel} · ${active.sizeLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (active.isStacked)
                const HarrborStatusBadge(
                  label: 'Stacked',
                  tone: HarrborBadgeTone.healthy,
                ),
            ],
          ),
        ),
        Expanded(
          child: _compareMode && active.isStacked
              ? Padding(
                  padding: EdgeInsets.all(t.spaceMd),
                  child: HarrborCompareSlider(
                    before: _PhotoPreviewCanvas(
                      photo: active,
                      isUpscaled: false,
                      authHeaders: widget.connection.authHeaders,
                    ),
                    after: _PhotoPreviewCanvas(
                      photo: active,
                      isUpscaled: true,
                      authHeaders: widget.connection.authHeaders,
                    ),
                    beforeLabel: 'Original',
                    afterLabel: active.upscaledLabel,
                  ),
                )
              : PageView.builder(
                  key: const ValueKey('viewer_page_view'),
                  controller: _pageController,
                  itemCount: _photos.length,
                  onPageChanged: (index) {
                    setState(() {
                      _viewerIndex = index;
                      _compareMode = false;
                    });
                  },
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: EdgeInsets.all(t.spaceMd),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(t.radiusMd),
                        child: _PhotoPreviewCanvas(
                          photo: _photos[index],
                          isUpscaled: false,
                          authHeaders: widget.connection.authHeaders,
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: EdgeInsets.all(t.spaceSm),
          decoration: BoxDecoration(
            color: t.surfaceSubtle,
            border: Border(top: BorderSide(color: t.borderSubtle)),
          ),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (active.isStacked)
                FilledButton.tonalIcon(
                  key: const ValueKey('viewer_compare_button'),
                  onPressed: () =>
                      setState(() => _compareMode = !_compareMode),
                  icon: const Icon(Icons.compare, size: 18),
                  label: Text(_compareMode ? 'Exit compare' : 'Compare'),
                ),
              OutlinedButton.icon(
                onPressed: widget.onOpenFotoScale,
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: const Text('Upscale 6x'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Queued "${active.title}" for WebP q90 compression.',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.compress, size: 18),
                label: const Text('Compress WebP'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.photo,
    required this.authHeaders,
    required this.onTap,
  });

  final PhotoAsset photo;
  final Map<String, String> authHeaders;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: photo.previewColors,
        ),
      ),
    );

    return InkWell(
      borderRadius: BorderRadius.circular(t.radiusSm),
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(t.radiusSm),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photo.thumbUrl != null)
              Image.network(
                photo.thumbUrl!,
                headers: authHeaders,
                fit: BoxFit.cover,
                errorBuilder: (context, err, stack) => fallback,
              )
            else
              fallback,
            if (photo.isStacked)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: t.canvas.withAlpha(200),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: t.accentFrameBorder),
                  ),
                  child: Text(
                    '2x',
                    style: TextStyle(
                      color: t.accent,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xBB000000)],
                  ),
                ),
                child: Text(
                  photo.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoPreviewCanvas extends StatelessWidget {
  const _PhotoPreviewCanvas({
    required this.photo,
    required this.isUpscaled,
    required this.authHeaders,
  });

  final PhotoAsset photo;
  final bool isUpscaled;
  final Map<String, String> authHeaders;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final colors = isUpscaled
        ? photo.previewColors
        : photo.previewColors.map((c) => c.withAlpha(190)).toList();
    final url = isUpscaled ? photo.upscaledUrl : photo.fileUrl;

    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: isUpscaled ? Alignment.topLeft : Alignment.bottomRight,
          end: isUpscaled ? Alignment.bottomRight : Alignment.topLeft,
          colors: colors,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isUpscaled ? Icons.auto_awesome : Icons.photo_outlined,
              size: 46,
              color: t.textPrimary,
            ),
            const SizedBox(height: 10),
            Text(
              photo.title,
              style: TextStyle(
                color: t.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isUpscaled
                  ? '${photo.upscaledLabel} preview'
                  : 'Original preview · ${photo.dimensionsLabel}',
              style: TextStyle(color: t.textSecondary, fontSize: 13),
            ),
          ],
        ),
      ),
    );

    if (url != null) {
      return Image.network(
        url,
        headers: authHeaders,
        fit: BoxFit.contain,
        errorBuilder: (context, err, stack) => fallback,
      );
    }
    return fallback;
  }
}
