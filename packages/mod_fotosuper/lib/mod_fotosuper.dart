import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'src/models.dart';

export 'src/models.dart';

const String _kStartupModeSettingKey = 'fotosuper.worker_startup_mode';

/// Cross-platform Foto Scale intake, WebP q90 compressor, and Gigapixel queue sub-app.
class FotoSuperModule extends HarrborModule {
  const FotoSuperModule();

  @override
  String get id => 'mod_fotosuper';

  @override
  String get displayName => 'Foto Scale';

  @override
  String get description =>
      'Send media to Immich, compress to WebP q90, and queue Gigapixel jobs.';

  @override
  ModuleCategory get category => ModuleCategory.media;

  @override
  IconData get icon => Icons.auto_awesome_outlined;

  @override
  Set<DeviceKind> get supportedDevices =>
      const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => false;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    return _FotoSuperView(host: host);
  }
}

class _FotoSuperView extends StatefulWidget {
  const _FotoSuperView({required this.host});

  final ModuleHost host;

  @override
  State<_FotoSuperView> createState() => _FotoSuperViewState();
}

class _FotoSuperViewState extends State<_FotoSuperView> {
  final FotoQueueController _controller = FotoQueueController();
  GigapixelModel _model = GigapixelModel.wonder4;
  GigapixelScale _scale = GigapixelScale.x6;
  FotoJobAction _action = FotoJobAction.cloudUpscale;
  late final TextEditingController _fileController;

  @override
  void initState() {
    super.initState();
    _fileController = TextEditingController();
    widget.host.connection.addListener(_syncFromServer);
    _syncFromServer();
  }

  @override
  void dispose() {
    widget.host.connection.removeListener(_syncFromServer);
    _fileController.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _syncFromServer() async {
    final client = widget.host.connection.client;
    if (client == null) return;
    try {
      await client.fetchFotoJobs();
    } catch (_) {
      // Keep local queue intact when offline.
    }
  }

  WorkerStartupMode get _startupMode => WorkerStartupMode.fromStorage(
        widget.host.settings.resolve<String>(
          _kStartupModeSettingKey,
          device: DeviceKind.desktop,
          fallback: WorkerStartupMode.fotoScaleOnly.name,
        ),
      );

  void _setStartupMode(WorkerStartupMode mode) {
    widget.host.settings.setDeviceOverride<String>(
      _kStartupModeSettingKey,
      DeviceKind.desktop,
      mode.name,
    );
    setState(() {});
  }

  Future<void> _enqueueSampleOrTyped() async {
    final name = _fileController.text.trim().isEmpty
        ? 'upload_${DateTime.now().second}.png'
        : _fileController.text.trim();
    _controller.enqueue(
      fileName: name,
      action: _action,
      model: _model,
      scale: _scale,
    );
    _fileController.clear();
    final client = widget.host.connection.client;
    if (client != null) {
      try {
        await client.enqueueFotoJob(
          fileName: name,
          action: _action.name,
          model: _model.name,
          scale: _scale.name,
        );
      } catch (_) {
        // Local queue remains visible when offline.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final isDesktop = widget.host.deviceKind == DeviceKind.desktop;

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final controlsCard = HarrborWindowFrame(
          title: 'Queue settings',
          subtitle: 'Outputs convert to WebP q90 and remove staging files.',
          trailing: HarrborStatusBadge(
            label: isDesktop ? 'Runner host' : 'Queue client',
            tone: isDesktop
                ? HarrborBadgeTone.healthy
                : HarrborBadgeTone.neutral,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<FotoJobAction>(
                segments: const [
                  ButtonSegment(
                    value: FotoJobAction.cloudUpscale,
                    label: Text('Upscale'),
                  ),
                  ButtonSegment(
                    value: FotoJobAction.compressWebp90,
                    label: Text('Compress'),
                  ),
                ],
                selected: {_action},
                onSelectionChanged: (set) =>
                    setState(() => _action = set.first),
              ),
              if (_action == FotoJobAction.cloudUpscale) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<GigapixelModel>(
                  initialValue: _model,
                  decoration: const InputDecoration(
                    labelText: 'Model',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final m in GigapixelModel.values)
                      DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                  onChanged: (m) {
                    if (m != null) setState(() => _model = m);
                  },
                ),
                const SizedBox(height: 12),
                SegmentedButton<GigapixelScale>(
                  segments: [
                    for (final s in GigapixelScale.values)
                      ButtonSegment(value: s, label: Text(s.label)),
                  ],
                  selected: {_scale},
                  onSelectionChanged: (set) =>
                      setState(() => _scale = set.first),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _fileController,
                decoration: const InputDecoration(
                  labelText: 'Image filename',
                  hintText: 'photo.png',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('enqueue_foto_job'),
                onPressed: _enqueueSampleOrTyped,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: Text(
                  _action == FotoJobAction.cloudUpscale
                      ? 'Queue upscale job'
                      : 'Queue WebP q90 compress',
                ),
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: t.borderSubtle),
              const SizedBox(height: 12),
              DropdownButtonFormField<WorkerStartupMode>(
                key: const ValueKey('worker_startup_dropdown'),
                initialValue: _startupMode,
                decoration: const InputDecoration(
                  labelText: 'Desktop worker launch',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final mode in WorkerStartupMode.values)
                    DropdownMenuItem(value: mode, child: Text(mode.label)),
                ],
                onChanged: (mode) {
                  if (mode != null) _setStartupMode(mode);
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Worker starts only when pending jobs exist.',
                style: TextStyle(color: t.textMuted, fontSize: 11),
              ),
              const SizedBox(height: 10),
              if (isDesktop)
                OutlinedButton.icon(
                  key: const ValueKey('start_worker_button'),
                  onPressed: _controller.pendingCount > 0
                      ? _controller.startPendingOnDesktop
                      : null,
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: Text(
                    'Start worker (${_controller.pendingCount} pending)',
                  ),
                )
              else
                const HarrborStatusBadge(
                  label: 'Queue synced · executes on Desktop Harrbor',
                  tone: HarrborBadgeTone.neutral,
                ),
            ],
          ),
        );

        final queueCard = HarrborWindowFrame(
          title: 'Media queue',
          subtitle:
              '${_controller.jobs.length} total · ${_controller.pendingCount} pending',
          trailing: TextButton(
            onPressed: _controller.clearCompleted,
            child: const Text('Clear completed'),
          ),
          bodyPadding: EdgeInsets.zero,
          child: _controller.jobs.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No queued jobs.'),
                )
              : Column(
                  children: [
                    for (int i = 0; i < _controller.jobs.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: t.borderSubtle),
                      _buildJobRow(t, _controller.jobs[i]),
                    ],
                  ],
                ),
        );

        return LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide =
                constraints.maxWidth >= HarrborTheme.desktopBreakpoint;
            if (sideBySide) {
              return ListView(
                padding: EdgeInsets.all(t.spaceLg),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 340, child: controlsCard),
                      SizedBox(width: t.spaceLg),
                      Expanded(child: queueCard),
                    ],
                  ),
                ],
              );
            }
            return ListView(
              padding: EdgeInsets.all(t.spaceMd),
              children: [
                controlsCard,
                SizedBox(height: t.spaceMd),
                queueCard,
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildJobRow(HarrborThemeTokens t, FotoJob job) {
    final tone = switch (job.status) {
      FotoJobStatus.queued => HarrborBadgeTone.neutral,
      FotoJobStatus.processing => HarrborBadgeTone.warning,
      FotoJobStatus.completed => HarrborBadgeTone.healthy,
      FotoJobStatus.failed => HarrborBadgeTone.error,
    };

    return HarrborSettingsRow(
      leading: Icon(
        job.action == FotoJobAction.cloudUpscale
            ? Icons.auto_awesome_outlined
            : Icons.compress,
        color: job.status == FotoJobStatus.completed
            ? t.statusHealthy
            : t.textSecondary,
      ),
      title: job.fileName,
      subtitle: job.errorMessage != null
          ? '${job.dimensionsLabel} · ${job.errorMessage}'
          : job.dimensionsLabel,
      badge: HarrborStatusBadge(label: job.status.label, tone: tone),
      trailing: job.status == FotoJobStatus.failed
          ? TextButton(
              onPressed: () => _controller.retryJob(job.id),
              child: const Text('Retry'),
            )
          : (job.status == FotoJobStatus.processing
              ? SizedBox(
                  width: 56,
                  child: LinearProgressIndicator(value: job.progress),
                )
              : null),
    );
  }
}
