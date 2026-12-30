import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../settings_page.dart';

/// What Harrbor adds to the apps on the server, each with a switch. One line for
/// every app, which opens.
class AppFeaturesGroup extends StatefulWidget {
  const AppFeaturesGroup({super.key, required this.runtime});

  final HarrborRuntime runtime;

  @override
  State<AppFeaturesGroup> createState() => _AppFeaturesGroupState();
}

class _AppFeaturesGroupState extends State<AppFeaturesGroup> {
  List<AppWithFeatures> get _apps => widget.runtime.connection.lastKnown.get('app_features') ?? const [];

  void _keep(List<AppWithFeatures> apps) {
    widget.runtime.connection.lastKnown.keep('app_features', apps);
    if (mounted) setState(() {});
  }

  final Set<String> _open = {};

  /// Being switched: shown as it will be.
  final Map<String, bool> _going = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final apps = await widget.runtime.connection.client?.appsWithFeatures();
      if (apps != null) _keep(apps);
    } catch (_) {
      // An older server, or no connection: what is known stays.
    }
  }

  Future<void> _switch(AppWithFeatures app, AppFeature feature, bool on) async {
    final client = widget.runtime.connection.client;
    final key = '${app.app}/${feature.id}';
    if (client == null || _going.containsKey(key)) return;
    setState(() => _going[key] = on);
    try {
      final now = await client.switchAppFeature(app.app, feature.id, on: on);
      _keep([for (final a in _apps) a.app == now.app ? now : a]);
    } catch (_) {
      widget.runtime.notifications.show(
        title: 'Not changed',
        message: '${app.name} did not answer. Try again.',
        icon: Icons.error_outline,
      );
    } finally {
      _going.remove(key);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_apps.isEmpty) return const SizedBox.shrink();
    return SettingsGroup(
      title: 'Added by Harrbor',
      children: [
        for (final app in _apps) ...[
          HarrborSettingsRow(
            key: ValueKey('features_${app.app}'),
            title: app.name,
            subtitle: app.note.isEmpty ? '${app.on} of ${app.features.length} on' : app.note,
            trailing: Icon(
              _open.contains(app.app) ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              semanticLabel: _open.contains(app.app) ? 'Close' : 'Open',
              color: HarrborTheme.tokensOf(context).textLabel,
            ),
            onTap: () => setState(() => _open.remove(app.app) || _open.add(app.app)),
          ),
          if (_open.contains(app.app))
            for (final feature in app.features)
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: HarrborSettingsRow(
                  title: feature.title,
                  subtitle: feature.ready ? feature.about : 'Not ready for this version yet.',
                  trailing: Switch(
                    key: ValueKey('feature_${app.app}_${feature.id}'),
                    value: _going['${app.app}/${feature.id}'] ?? feature.on,
                    onChanged: (on) => _switch(app, feature, on),
                  ),
                ),
              ),
        ],
      ],
    );
  }
}
