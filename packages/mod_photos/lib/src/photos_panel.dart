import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

/// The places in Photos.
enum PhotosSection {
  all('Photos', Icons.photo_library_outlined),
  albums('Albums', Icons.photo_album_outlined),
  favourites('Favourites', Icons.favorite_border_rounded),
  videos('Videos', Icons.videocam_outlined),
  search('Search', Icons.search_rounded),
  automation('Automation', Icons.auto_awesome_outlined),
  trash('Trash', Icons.delete_outline_rounded),
  settings('Settings', Icons.settings_outlined);

  const PhotosSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The list of places: at the left on a PC, folded to icons or not, and over the
/// page on a phone.
class PhotosPanel extends StatelessWidget {
  const PhotosPanel({
    super.key,
    required this.section,
    required this.onSection,
    required this.open,
    required this.onFold,
    this.work = 0,
  });

  final PhotosSection section;
  final ValueChanged<PhotosSection> onSection;

  /// With names, not only icons.
  final bool open;
  final VoidCallback onFold;

  /// How many pictures Automation still has.
  final int work;

  static const double foldedWidth = 66;
  static const double openWidth = 210;

  @override
  Widget build(BuildContext context) {
    Widget item(PhotosSection one) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: HarrborSidebarNavItem(
            key: ValueKey('section_${one.name}'),
            icon: one.icon,
            label: one.label,
            selected: one == section,
            compact: !open,
            badgeCount: one == PhotosSection.automation ? work : null,
            onTap: () => onSection(one),
          ),
        );
    return SizedBox(
      width: open ? openWidth : foldedWidth,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 26, 12, 12),
        child: LayoutBuilder(
          // Scrolls where the window is lower than the list.
          builder: (context, space) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: space.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: HarrborIconButton(
                        key: const ValueKey('panel_fold'),
                        icon: open ? Icons.menu_open_rounded : Icons.menu_rounded,
                        label: open ? 'Fold' : 'Unfold',
                        onPressed: onFold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final one in PhotosSection.values)
                      if (one.index < PhotosSection.trash.index) item(one),
                    const Spacer(),
                    item(PhotosSection.trash),
                    item(PhotosSection.settings),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
