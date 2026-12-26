class RemoteFile {
  const RemoteFile({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.remoteId,
    this.sizeBytes = 0,
    this.modifiedAt,
    this.etag,
    this.mimeType,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final String? remoteId;
  final int sizeBytes;
  final DateTime? modifiedAt;
  final String? etag;
  final String? mimeType;

  bool get isPdf {
    if (isDirectory) return false;
    final lowerName = name.toLowerCase();
    final lowerMime = (mimeType ?? '').toLowerCase();
    return lowerName.endsWith('.pdf') || lowerMime.contains('application/pdf');
  }

  String get fingerprint =>
      '${remoteId ?? path}|$sizeBytes|${etag ?? modifiedAt?.toIso8601String() ?? ''}';
}
