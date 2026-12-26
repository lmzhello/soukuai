import 'package:intl/intl.dart';

String formatBytes(int bytes) {
  if (bytes < 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  double size = bytes / 1024.0;
  int unitIndex = 0;
  while (size >= 1024 && unitIndex < units.length - 1) {
    size /= 1024.0;
    unitIndex++;
  }
  return '${size.toStringAsFixed(size >= 100 ? 0 : 1)} ${units[unitIndex]}';
}

String formatDateTime(DateTime? dt) {
  if (dt == null) return '-';
  return DateFormat('yyyy-MM-dd HH:mm').format(dt.toLocal());
}

String formatPercent(double ratio) {
  final clamped = ratio.clamp(-9.99, 1.0);
  return '${(clamped * 100).toStringAsFixed(1)}%';
}

String normalizeRemotePath(String path) {
  var p = path.trim();
  if (p.isEmpty) return '/';
  if (!p.startsWith('/')) p = '/$p';
  while (p.contains('//')) {
    p = p.replaceAll('//', '/');
  }
  if (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return p;
}

String joinRemotePath(String dir, String child) {
  final normDir = normalizeRemotePath(dir);
  final cleanChild = child.replaceAll(RegExp(r'^/+'), '');
  if (normDir == '/') {
    return '/$cleanChild';
  }
  return '$normDir/$cleanChild';
}

String parentRemoteDir(String path) {
  final norm = normalizeRemotePath(path);
  if (norm == '/') return '/';
  final idx = norm.lastIndexOf('/');
  if (idx <= 0) return '/';
  return norm.substring(0, idx);
}

String stripPdfExtension(String fileName) {
  if (fileName.toLowerCase().endsWith('.pdf')) {
    return fileName.substring(0, fileName.length - 4);
  }
  return fileName;
}
