/// Logical root enforcing one-way Personal vs. Work isolation.
enum DriveRootScope {
  personal,
  workReadOnly;

  String get path => switch (this) {
        DriveRootScope.personal => '/Personal-Harrbor',
        DriveRootScope.workReadOnly => '/Work-Nextcloud',
      };

  String get label => switch (this) {
        DriveRootScope.personal => 'My files',
        DriveRootScope.workReadOnly => 'Work (read-only)',
      };

  bool get isReadOnly => this == DriveRootScope.workReadOnly;
}

/// File type category used for iconography and metadata display.
enum DriveEntryKind {
  folder,
  document,
  image,
  archive,
  other;

  String get label => switch (this) {
        DriveEntryKind.folder => 'Folder',
        DriveEntryKind.document => 'Document',
        DriveEntryKind.image => 'Image',
        DriveEntryKind.archive => 'Archive',
        DriveEntryKind.other => 'File',
      };
}

/// Entry displayed inside the swappable cloud file explorer.
class DriveEntry {
  const DriveEntry({
    required this.id,
    required this.name,
    required this.parentPath,
    required this.kind,
    required this.sizeLabel,
    required this.modifiedLabel,
    required this.readOnly,
  });

  final String id;
  final String name;
  final String parentPath;
  final DriveEntryKind kind;
  final String sizeLabel;
  final String modifiedLabel;
  final bool readOnly;

  String get fullPath => parentPath == '/' ? '/$name' : '$parentPath/$name';

  bool get isFolder => kind == DriveEntryKind.folder;
}

/// Repository abstraction plugged into Google Drive API in Phase 2 live setup.
abstract class DriveRepository {
  List<DriveEntry> listChildren(String parentPath);
  double get usedTb;
  double get totalTb;
}

/// Shows nothing until the user signs in. Used by the real app so made-up
/// files are never mistaken for the user's own.
class SignedOutDriveRepository implements DriveRepository {
  const SignedOutDriveRepository();

  @override
  List<DriveEntry> listChildren(String parentPath) => const [];

  @override
  double get usedTb => 0;

  @override
  double get totalTb => 0;
}

/// Deterministic preview directory tree enforcing strict personal/work boundaries.
class SampleDriveRepository implements DriveRepository {
  const SampleDriveRepository();

  static const List<DriveEntry> _entries = [
    DriveEntry(
      id: 'p_docs',
      name: 'Documents',
      parentPath: '/Personal-Harrbor',
      kind: DriveEntryKind.folder,
      sizeLabel: '—',
      modifiedLabel: 'Dec 18',
      readOnly: false,
    ),
    DriveEntry(
      id: 'p_photos',
      name: 'Photo-Originals',
      parentPath: '/Personal-Harrbor',
      kind: DriveEntryKind.folder,
      sizeLabel: '—',
      modifiedLabel: 'Dec 19',
      readOnly: false,
    ),
    DriveEntry(
      id: 'p_archive',
      name: 'Server-Archive-v2.41.0.zip',
      parentPath: '/Personal-Harrbor',
      kind: DriveEntryKind.archive,
      sizeLabel: '42.6 MB',
      modifiedLabel: 'Dec 19',
      readOnly: false,
    ),
    DriveEntry(
      id: 'p_notes',
      name: 'Architecture-Notes.md',
      parentPath: '/Personal-Harrbor/Documents',
      kind: DriveEntryKind.document,
      sizeLabel: '24 KB',
      modifiedLabel: 'Dec 19',
      readOnly: false,
    ),
    DriveEntry(
      id: 'p_img1',
      name: 'Harbor-Night.webp',
      parentPath: '/Personal-Harrbor/Photo-Originals',
      kind: DriveEntryKind.image,
      sizeLabel: '4.2 MB',
      modifiedLabel: 'Dec 17',
      readOnly: false,
    ),
    DriveEntry(
      id: 'w_projects',
      name: 'Projects',
      parentPath: '/Work-Nextcloud',
      kind: DriveEntryKind.folder,
      sizeLabel: '—',
      modifiedLabel: 'Dec 18',
      readOnly: true,
    ),
    DriveEntry(
      id: 'w_deck',
      name: 'Team-Roadmap.docx',
      parentPath: '/Work-Nextcloud/Projects',
      kind: DriveEntryKind.document,
      sizeLabel: '1.8 MB',
      modifiedLabel: 'Dec 18',
      readOnly: true,
    ),
  ];

  @override
  List<DriveEntry> listChildren(String parentPath) {
    return _entries
        .where((entry) => entry.parentPath == parentPath)
        .toList(growable: false);
  }

  @override
  double get usedTb => 0.62;

  @override
  double get totalTb => 5.0;
}

/// Which built-in viewer opens a file. Mirrors `viewer_kind` on the server.
enum FileViewerKind { image, video, audio, pdf, office, text, markdown, csv, archive, other }

const _imageExts = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif', 'avif', 'tif', 'tiff'};
const _videoExts = {'mp4', 'mkv', 'webm', 'mov', 'avi', 'm4v'};
const _audioExts = {'mp3', 'm4a', 'flac', 'wav', 'ogg', 'opus', 'aac'};
const _officeExts = {'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'odt', 'ods', 'odp', 'rtf'};
const _textExts = {
  'txt', 'json', 'yaml', 'yml', 'xml', 'log', 'ini', 'toml', 'py', 'dart', 'js',
  'ts', 'html', 'css', 'sh', 'ps1', 'bat', 'sql', 'kt', 'java', 'c', 'cpp', 'h',
  'go', 'rs',
};
const _archiveExts = {'zip', '7z', 'rar', 'tar', 'gz', 'tgz'};

FileViewerKind viewerKindFor(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (_imageExts.contains(ext)) return FileViewerKind.image;
  if (_videoExts.contains(ext)) return FileViewerKind.video;
  if (_audioExts.contains(ext)) return FileViewerKind.audio;
  if (ext == 'pdf') return FileViewerKind.pdf;
  if (_officeExts.contains(ext)) return FileViewerKind.office;
  if (ext == 'md' || ext == 'markdown') return FileViewerKind.markdown;
  if (ext == 'csv' || ext == 'tsv') return FileViewerKind.csv;
  if (_textExts.contains(ext)) return FileViewerKind.text;
  if (_archiveExts.contains(ext)) return FileViewerKind.archive;
  return FileViewerKind.other;
}

/// Images, video frames and PDFs have server thumbnails.
bool hasThumbnail(String name) {
  final kind = viewerKindFor(name);
  return kind == FileViewerKind.image ||
      kind == FileViewerKind.video ||
      kind == FileViewerKind.pdf;
}
