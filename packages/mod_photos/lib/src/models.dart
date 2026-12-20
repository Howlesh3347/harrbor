import 'package:material_ui/material_ui.dart';

/// Metadata for a photo item displayed in the timeline, swipe viewer, or compare tool.
class PhotoAsset {
  const PhotoAsset({
    required this.id,
    required this.title,
    required this.dateGroup,
    required this.dimensionsLabel,
    required this.sizeLabel,
    required this.previewColors,
    this.isStacked = false,
    this.upscaledLabel = 'Upscaled 6x',
    this.thumbUrl,
    this.fileUrl,
    this.upscaledUrl,
  });

  final String id;
  final String title;
  final String dateGroup;
  final String dimensionsLabel;
  final String sizeLabel;
  final List<Color> previewColors;
  final bool isStacked;
  final String upscaledLabel;
  final String? thumbUrl;
  final String? fileUrl;
  final String? upscaledUrl;
}

/// Source abstraction backed by Google Drive + `harrbor-api` index (no Immich Server required).
abstract class PhotoLibrarySource {
  List<PhotoAsset> listPhotos();
}

/// Deterministic preview library rendered offline before linking a live `harrbor-api` server.
class SampleImmichPhotoSource implements PhotoLibrarySource {
  const SampleImmichPhotoSource();

  @override
  List<PhotoAsset> listPhotos() => const [
        PhotoAsset(
          id: 'ph_1',
          title: 'Harbor Dusk',
          dateGroup: 'Today',
          dimensionsLabel: '4000 × 2667',
          sizeLabel: '3.4 MB WebP q90',
          previewColors: [Color(0xFF152940), Color(0xFFD4AF37)],
          isStacked: true,
          upscaledLabel: 'Wonder 4 · 6x',
        ),
        PhotoAsset(
          id: 'ph_2',
          title: 'Mountain Ridge',
          dateGroup: 'Today',
          dimensionsLabel: '3840 × 2160',
          sizeLabel: '2.8 MB WebP q90',
          previewColors: [Color(0xFF1E2D3B), Color(0xFF4A7C9B)],
        ),
        PhotoAsset(
          id: 'ph_3',
          title: 'Night Skyline',
          dateGroup: 'Today',
          dimensionsLabel: '3024 × 4032',
          sizeLabel: '2.1 MB WebP q90',
          previewColors: [Color(0xFF18152E), Color(0xFF6B53A6)],
          isStacked: true,
          upscaledLabel: 'Wonder 4 · 6x',
        ),
        PhotoAsset(
          id: 'ph_4',
          title: 'Courtyard Shadows',
          dateGroup: 'Earlier this week',
          dimensionsLabel: '4032 × 3024',
          sizeLabel: '1.9 MB WebP q90',
          previewColors: [Color(0xFF212428), Color(0xFF5D6A75)],
        ),
        PhotoAsset(
          id: 'ph_5',
          title: 'Coastal Highway',
          dateGroup: 'Earlier this week',
          dimensionsLabel: '4200 × 2800',
          sizeLabel: '3.1 MB WebP q90',
          previewColors: [Color(0xFF0E2936), Color(0xFF2D889E)],
        ),
        PhotoAsset(
          id: 'ph_6',
          title: 'Studio Desk',
          dateGroup: 'Earlier this week',
          dimensionsLabel: '3600 × 2400',
          sizeLabel: '1.6 MB WebP q90',
          previewColors: [Color(0xFF1F1C18), Color(0xFF9C7B3C)],
        ),
      ];
}
