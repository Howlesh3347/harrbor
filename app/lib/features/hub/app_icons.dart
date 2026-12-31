import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

/// Symbols an app can use, in the order the picker shows them.
const Map<String, IconData> kAppSymbols = {
  'apps': Icons.apps_rounded,
  'folder': Icons.folder_outlined,
  'photo': Icons.photo_library_outlined,
  'image': Icons.auto_awesome_outlined,
  'video': Icons.play_circle_outline,
  'music': Icons.music_note_outlined,
  'cloud': Icons.cloud_outlined,
  'layers': Icons.layers_outlined,
  'chart': Icons.trending_up_outlined,
  'pulse': Icons.monitor_heart_outlined,
  'terminal': Icons.terminal_outlined,
  'code': Icons.code_outlined,
  'game': Icons.sports_esports_outlined,
  'book': Icons.menu_book_outlined,
  'note': Icons.edit_note_outlined,
  'calendar': Icons.calendar_today_outlined,
  'mail': Icons.mail_outline,
  'chat': Icons.chat_bubble_outline,
  'globe': Icons.public_outlined,
  'tools': Icons.build_outlined,
  'star': Icons.star_outline_rounded,
  'heart': Icons.favorite_outline,
};

/// Background colours for app icons, as `RRGGBB`.
const List<String> kAppColors = [
  '1F6F78',
  '2F6FDE',
  '5B4B9E',
  'A4457A',
  'C2543D',
  'C98A1B',
  '3E8E57',
  'E8E6E1',
];

IconData iconForAppKey(String key) =>
    kAppSymbols[key.toLowerCase()] ?? Icons.apps_rounded;

Color? colorFromHex(String? hex) {
  final value = hex == null ? null : int.tryParse(hex, radix: 16);
  return value == null ? null : Color(0xFF000000 | value);
}

/// One thing on the dial or the home grid: a module, Settings, or your app.
class HubItem {
  const HubItem({
    required this.id,
    required this.label,
    required this.icon,
    this.color,
    this.isInner = false,
    this.ring,
    this.isSupportedHere = true,
    this.canHide = true,
    this.image,
  });

  static const String serverPrefix = 'server:';
  static const String settingsId = '_settings';
  static const String storeId = '_store';

  final String id;
  final String label;
  final IconData icon;
  final Color? color;

  /// On the ring next to the button, unless [ring] says otherwise.
  final bool isInner;

  /// The ring of the dial chosen for it, or null.
  final int? ring;
  final bool isSupportedHere;
  final bool canHide;

  /// The logo of a server app.
  final ImageProvider? image;

  HarrborHalfDialItem toDialItem() => HarrborHalfDialItem(
        id: id,
        label: label,
        subtitle: '',
        icon: icon,
        isInner: isInner,
        ring: ring,
        iconBgColor: color,
        isSupportedHere: isSupportedHere,
        image: image,
      );
}

/// Everything that can be on the home screen, in the order and style chosen in
/// [look]. The home screen, the live editor and Settings all use this list.
List<HubItem> hubItems({
  required Iterable<HarrborModule> modules,
  required Iterable<InstalledAppEntry> apps,
  required HomeLook look,
  Iterable<ServerApp> serverApps = const [],
  ImageProvider Function(ServerApp app)? serverLogo,
  bool includeHidden = false,
}) {
  final styles = look.itemStyles;
  final rings = look.itemRings;
  final hidden = look.hiddenItems;
  HubItem make(
    String id,
    String label,
    IconData icon, {
    bool inner = false,
    bool supported = true,
    bool canHide = true,
    ImageProvider? image,
  }) {
    final style = styles[id] ?? const ItemStyle();
    return HubItem(
      id: id,
      label: label,
      icon: style.icon == null ? icon : iconForAppKey(style.icon!),
      color: colorFromHex(style.color),
      isInner: inner,
      ring: rings[id],
      isSupportedHere: supported,
      canHide: canHide,
      // Picking another icon in the editor replaces the logo.
      image: style.icon == null ? image : null,
    );
  }

  final all = [
    for (final m in modules)
      make(
        m.id,
        m.displayName,
        m.icon,
        inner: m.id == 'mod_files' || m.id == 'mod_system',
      ),
    make(
      HubItem.settingsId,
      'Settings',
      Icons.settings_outlined,
      inner: true,
      canHide: false,
    ),
    make(HubItem.storeId, 'App store', Icons.storefront_outlined, inner: true),
    for (final a in apps)
      make(
        'app:${a.id}',
        a.name,
        iconForAppKey(a.iconKey),
        supported: a.isSupportedOn(look.device),
      ),
    for (final a in serverApps)
      if (a.url.isNotEmpty)
        make(
          '${HubItem.serverPrefix}${a.urn}',
          a.name,
          Icons.apps_rounded,
          image: serverLogo?.call(a),
        ),
  ];
  return look
      .arrange(all, id: (i) => i.id, name: (i) => i.label)
      .where((i) => includeHidden || !i.canHide || !hidden.contains(i.id))
      .toList(growable: false);
}
