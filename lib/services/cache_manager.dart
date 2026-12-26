import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class CacheManager {
  CacheManager({this._overrideRootDir});

  final Directory? _overrideRootDir;

  Future<Directory> _jobsRoot() async {
    final base = _overrideRootDir ?? await getTemporaryDirectory();
    final dir = Directory(p.join(base.path, 'cloud_pdf_jobs'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> createJobDir(String jobId) async {
    final root = await _jobsRoot();
    final jobDir = Directory(p.join(root.path, jobId));
    if (await jobDir.exists()) {
      await jobDir.delete(recursive: true);
    }
    await jobDir.create(recursive: true);
    return jobDir;
  }

  Future<void> deleteJobDir(Directory? jobDir) async {
    if (jobDir == null) return;
    try {
      if (await jobDir.exists()) {
        await jobDir.delete(recursive: true);
      }
    } catch (_) {
      // Best-effort cleanup; remaining files can be cleared via clearAllCache.
    }
  }

  Future<int> getTotalCacheBytes() async {
    final root = await _jobsRoot();
    if (!await root.exists()) return 0;
    int total = 0;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  Future<void> clearAllCache() async {
    final root = await _jobsRoot();
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
    await root.create(recursive: true);
  }
}
