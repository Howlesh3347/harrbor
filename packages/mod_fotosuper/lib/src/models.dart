import 'package:flutter/foundation.dart';

/// Topaz Gigapixel cloud model selection.
enum GigapixelModel {
  wonder4,
  standard,
  highFidelity,
  lowRes,
  artCg;

  String get label => switch (this) {
        GigapixelModel.wonder4 => 'Wonder 4',
        GigapixelModel.standard => 'Standard v2',
        GigapixelModel.highFidelity => 'High Fidelity',
        GigapixelModel.lowRes => 'Low Resolution',
        GigapixelModel.artCg => 'Art & CG',
      };
}

/// Upscale factor option.
enum GigapixelScale {
  x2,
  x4,
  x6;

  String get label => switch (this) {
        GigapixelScale.x2 => '2x',
        GigapixelScale.x4 => '4x',
        GigapixelScale.x6 => '6x',
      };
}

/// Operation queued through Foto Scale.
enum FotoJobAction {
  cloudUpscale,
  compressWebp90;

  String get label => switch (this) {
        FotoJobAction.cloudUpscale => 'Cloud Upscale',
        FotoJobAction.compressWebp90 => 'Compress WebP q90',
      };
}

/// Lifecycle state for a queued media job.
enum FotoJobStatus {
  queued,
  processing,
  completed,
  failed;

  String get label => switch (this) {
        FotoJobStatus.queued => 'Queued',
        FotoJobStatus.processing => 'Processing',
        FotoJobStatus.completed => 'Completed',
        FotoJobStatus.failed => 'Failed',
      };
}

/// Controls when the Windows Gigapixel worker process starts.
enum WorkerStartupMode {
  systemStartup,
  harrborStartup,
  fotoScaleOnly;

  String get label => switch (this) {
        WorkerStartupMode.systemStartup => 'System startup',
        WorkerStartupMode.harrborStartup => 'Harrbor startup',
        WorkerStartupMode.fotoScaleOnly => 'Foto Scale only',
      };

  static WorkerStartupMode fromStorage(String? value) {
    return WorkerStartupMode.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => WorkerStartupMode.fotoScaleOnly,
    );
  }
}

/// Single media item inside the Foto Scale queue.
class FotoJob {
  const FotoJob({
    required this.id,
    required this.fileName,
    required this.action,
    required this.model,
    required this.scale,
    required this.status,
    required this.progress,
    required this.dimensionsLabel,
    this.errorMessage,
  });

  final String id;
  final String fileName;
  final FotoJobAction action;
  final GigapixelModel model;
  final GigapixelScale scale;
  final FotoJobStatus status;
  final double progress;
  final String dimensionsLabel;
  final String? errorMessage;

  FotoJob copyWith({
    FotoJobStatus? status,
    double? progress,
    String? errorMessage,
  }) {
    return FotoJob(
      id: id,
      fileName: fileName,
      action: action,
      model: model,
      scale: scale,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      dimensionsLabel: dimensionsLabel,
      errorMessage: errorMessage,
    );
  }
}

/// Manages Foto Scale jobs, defaults, and worker launch policy.
class FotoQueueController extends ChangeNotifier {
  FotoQueueController({List<FotoJob>? initialJobs})
      : _jobs = List<FotoJob>.from(
          initialJobs ??
              const [
                FotoJob(
                  id: 'job_1',
                  fileName: 'harbor_dusk.png',
                  action: FotoJobAction.cloudUpscale,
                  model: GigapixelModel.wonder4,
                  scale: GigapixelScale.x6,
                  status: FotoJobStatus.queued,
                  progress: 0.0,
                  dimensionsLabel: '1600×1066 → WebP q90',
                ),
                FotoJob(
                  id: 'job_2',
                  fileName: 'studio_desk.png',
                  action: FotoJobAction.compressWebp90,
                  model: GigapixelModel.wonder4,
                  scale: GigapixelScale.x2,
                  status: FotoJobStatus.completed,
                  progress: 1.0,
                  dimensionsLabel: '4000×2667 → WebP q90',
                ),
                FotoJob(
                  id: 'job_3',
                  fileName: 'ridge_raw.jpg',
                  action: FotoJobAction.cloudUpscale,
                  model: GigapixelModel.wonder4,
                  scale: GigapixelScale.x6,
                  status: FotoJobStatus.failed,
                  progress: 0.35,
                  dimensionsLabel: '2048×1365 → WebP q90',
                  errorMessage: 'Desktop worker offline',
                ),
              ],
        );

  final List<FotoJob> _jobs;
  int _counter = 4;

  List<FotoJob> get jobs => List.unmodifiable(_jobs);

  int get pendingCount =>
      _jobs.where((j) => j.status == FotoJobStatus.queued).length;

  void enqueue({
    required String fileName,
    required FotoJobAction action,
    required GigapixelModel model,
    required GigapixelScale scale,
  }) {
    _jobs.insert(
      0,
      FotoJob(
        id: 'job_${_counter++}',
        fileName: fileName,
        action: action,
        model: model,
        scale: scale,
        status: FotoJobStatus.queued,
        progress: 0.0,
        dimensionsLabel: action == FotoJobAction.cloudUpscale
            ? '${model.label} · ${scale.label} → WebP q90'
            : 'Compress only → WebP q90',
      ),
    );
    notifyListeners();
  }

  void retryJob(String id) {
    final index = _jobs.indexWhere((j) => j.id == id);
    if (index < 0) return;
    _jobs[index] = _jobs[index].copyWith(
      status: FotoJobStatus.queued,
      progress: 0.0,
    );
    notifyListeners();
  }

  void clearCompleted() {
    _jobs.removeWhere((j) => j.status == FotoJobStatus.completed);
    notifyListeners();
  }

  void startPendingOnDesktop() {
    var changed = false;
    for (int i = 0; i < _jobs.length; i++) {
      if (_jobs[i].status == FotoJobStatus.queued) {
        _jobs[i] = _jobs[i].copyWith(
          status: FotoJobStatus.processing,
          progress: 0.25,
        );
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }
}
