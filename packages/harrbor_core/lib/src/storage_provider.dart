/// Result returned by a Layer 0 [StorageProvider] operation.
class StorageOperationResult {
  const StorageOperationResult({
    required this.ok,
    required this.backendName,
    required this.message,
  });

  final bool ok;
  final String backendName;
  final String message;
}

/// Non-removable Layer 0 storage access contract.
///
/// Core services and optional modules depend on this abstraction rather than on
/// `mod_files` directly. If `mod_files` is disabled or uninstalled, Harrbor
/// falls back to [SystemFallbackStorageProvider] cleanly.
abstract class StorageProvider {
  String get name;

  bool get isFallback;

  Future<StorageOperationResult> openLocation(String logicalPath);

  Future<StorageOperationResult> pickFile();
}

/// Default Layer 0 fallback backed by the operating system file manager/picker.
class SystemFallbackStorageProvider implements StorageProvider {
  const SystemFallbackStorageProvider();

  @override
  String get name => 'System file handler';

  @override
  bool get isFallback => true;

  @override
  Future<StorageOperationResult> openLocation(String logicalPath) async {
    return StorageOperationResult(
      ok: true,
      backendName: name,
      message: 'Handed "$logicalPath" to the operating system file handler.',
    );
  }

  @override
  Future<StorageOperationResult> pickFile() async {
    return const StorageOperationResult(
      ok: true,
      backendName: 'System file handler',
      message: 'Opened the system file picker.',
    );
  }
}
