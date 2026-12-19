import 'package:harrbor_design/harrbor_design.dart';

/// Snapshot of host metrics surfaced in the System dashboard.
class SystemTelemetrySnapshot {
  const SystemTelemetrySnapshot({
    required this.hostName,
    required this.uptimeLabel,
    required this.cpuPercent,
    required this.memoryUsedGb,
    required this.memoryTotalGb,
    required this.vpsDiskUsedGb,
    required this.vpsDiskTotalGb,
    required this.driveUsedTb,
    required this.driveTotalTb,
    required this.kvmRequired,
    required this.dataModeLabel,
  });

  final String hostName;
  final String uptimeLabel;
  final double cpuPercent;
  final double memoryUsedGb;
  final double memoryTotalGb;
  final double vpsDiskUsedGb;
  final double vpsDiskTotalGb;
  final double driveUsedTb;
  final double driveTotalTb;
  final bool kvmRequired;
  final String dataModeLabel;
}

/// Summary of the nightly encrypted off-site backup pipeline.
class BackupStatusSummary {
  const BackupStatusSummary({
    required this.destination,
    required this.encryption,
    required this.lastRunLabel,
    required this.nextRunLabel,
    required this.statusLabel,
  });

  final String destination;
  final String encryption;
  final String lastRunLabel;
  final String nextRunLabel;
  final String statusLabel;
}

/// Tracked upstream release entry from Umbrel repositories for reference only.
class UmbrelReleaseEntry {
  const UmbrelReleaseEntry({
    required this.repo,
    required this.version,
    required this.publishedDate,
    required this.summary,
  });

  final String repo;
  final String version;
  final String publishedDate;
  final String summary;
}

/// Abstraction implemented by live `harrbor-api` clients and preview fixtures.
abstract class SystemDataSource {
  SystemTelemetrySnapshot telemetry();
  BackupStatusSummary backupStatus();
  List<UmbrelReleaseEntry> umbrelReleases();
  List<HarrborConsoleLogEntry> recentLogs();
}

/// Deterministic preview dataset used before linking a live `harrbor-api` host.
class PreviewSystemDataSource implements SystemDataSource {
  const PreviewSystemDataSource();

  @override
  SystemTelemetrySnapshot telemetry() => const SystemTelemetrySnapshot(
        hostName: 'harrbor-api (preview)',
        uptimeLabel: '14d 6h',
        cpuPercent: 18,
        memoryUsedGb: 2.1,
        memoryTotalGb: 4.0,
        vpsDiskUsedGb: 31.4,
        vpsDiskTotalGb: 100.0,
        driveUsedTb: 0.62,
        driveTotalTb: 5.0,
        kvmRequired: false,
        dataModeLabel: 'Preview',
      );

  @override
  BackupStatusSummary backupStatus() => const BackupStatusSummary(
        destination: 'Hetzner Storage Box',
        encryption: 'restic AES-256',
        lastRunLabel: 'Scheduled on new VPS',
        nextRunLabel: '03:00 UTC nightly',
        statusLabel: 'Configured',
      );

  @override
  List<UmbrelReleaseEntry> umbrelReleases() => const [
        UmbrelReleaseEntry(
          repo: 'getumbrel/umbrel',
          version: '2.0.1',
          publishedDate: 'Reference baseline',
          summary: 'Tracks upstream releases via GitHub API without running UmbrelOS.',
        ),
        UmbrelReleaseEntry(
          repo: 'getumbrel/umbrel-apps',
          version: 'Watcher ready',
          publishedDate: 'Cached 6h TTL',
          summary: 'Polled by harrbor-api /api/v1/system/umbrel-releases.',
        ),
      ];

  @override
  List<HarrborConsoleLogEntry> recentLogs() => const [
        HarrborConsoleLogEntry(
          timestamp: '09:12:04',
          source: 'harrbor-api',
          severity: HarrborLogSeverity.info,
          message: 'Health check ready (kvm_required=false).',
        ),
        HarrborConsoleLogEntry(
          timestamp: '09:14:22',
          source: 'settings-sync',
          severity: HarrborLogSeverity.info,
          message: 'Loaded shared and device override preferences.',
        ),
        HarrborConsoleLogEntry(
          timestamp: '09:18:05',
          source: 'umbrel-watch',
          severity: HarrborLogSeverity.warn,
          message: 'Using cached preview snapshot until VPS URL is configured.',
        ),
      ];
}
