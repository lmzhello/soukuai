import 'dart:io';

import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/automation_rule.dart';
import '../models/drive_account.dart';
import '../models/remote_file.dart';
import '../models/task_record.dart';
import '../utils/formatters.dart';
import 'cache_manager.dart';
import 'cloud_drive_client.dart';
import 'storage_service.dart';

typedef TaskUpdateCallback = void Function(TaskRecord record);

class PdfTaskExecutor {
  PdfTaskExecutor({
    required this._driveClient,
    required this._pdfEngine,
    required this._cacheManager,
    required this._storage,
  });

  final CloudDriveClient _driveClient;
  final PdfEngineApi _pdfEngine;
  final CacheManager _cacheManager;
  final StorageService _storage;
  final Uuid _uuid = const Uuid();

  Future<TaskRecord> compressFiles({
    required DriveAccount account,
    required DriveSecret secret,
    required List<RemoteFile> files,
    required PdfCompressionPreset preset,
    required bool overwriteOriginal,
    String? targetDir,
    String suffix = '_compressed',
    bool isAutomated = false,
    TaskUpdateCallback? onUpdate,
  }) async {
    final jobId = _uuid.v4();
    final title = files.length == 1
        ? '压缩 ${files.first.name}'
        : '批量压缩 ${files.length} 个 PDF';

    var activeSecret = secret;
    Future<void> handleSecretUpdate(DriveSecret updated) async {
      activeSecret = updated;
      await _storage.saveDriveSecret(account.id, updated);
    }

    var record = TaskRecord(
      id: jobId,
      title: title,
      operationType: isAutomated
          ? TaskOperationType.automation
          : TaskOperationType.compress,
      accountName: account.name,
      status: TaskStatus.running,
      createdAt: DateTime.now(),
      stageMessage: '准备临时工作区...',
      isAutomated: isAutomated,
    );
    onUpdate?.call(record);

    Directory? jobDir;
    try {
      jobDir = await _cacheManager.createJobDir(jobId);
      if (!overwriteOriginal && targetDir != null && targetDir.isNotEmpty) {
        await _driveClient.ensureDirectory(
          account,
          activeSecret,
          targetDir,
          onSecretUpdated: handleSecretUpdate,
        );
      }

      int totalInputBytes = 0;
      int totalOutputBytes = 0;
      final uploadedPaths = <String>[];

      for (int i = 0; i < files.length; i++) {
        final file = files[i];
        final stepBase = i / files.length;
        final stepSpan = 1 / files.length;

        final localInput = p.join(jobDir.path, 'in_$i.pdf');
        final localOutput = p.join(jobDir.path, 'out_$i.pdf');

        record = record.copyWith(
          progress: stepBase + stepSpan * 0.1,
          stageMessage: '(${i + 1}/${files.length}) 正在从云端流式拉取 ${file.name}...',
        );
        onUpdate?.call(record);

        await _driveClient.downloadToFile(
          account: account,
          secret: activeSecret,
          file: file,
          localPath: localInput,
          onSecretUpdated: handleSecretUpdate,
        );

        record = record.copyWith(
          progress: stepBase + stepSpan * 0.45,
          stageMessage: '(${i + 1}/${files.length}) 正在本地压缩 ${file.name}...',
        );
        onUpdate?.call(record);

        final res = await _pdfEngine.compressPdf(
          inputPath: localInput,
          outputPath: localOutput,
          preset: preset,
        );

        totalInputBytes += res.originalBytes;
        totalOutputBytes += res.compressedBytes;

        final remoteOutput = overwriteOriginal
            ? file.path
            : joinRemotePath(
                targetDir ?? parentRemoteDir(file.path),
                '${stripPdfExtension(file.name)}$suffix.pdf',
              );

        record = record.copyWith(
          progress: stepBase + stepSpan * 0.78,
          stageMessage: '(${i + 1}/${files.length}) 正在回传网盘...',
        );
        onUpdate?.call(record);

        await _driveClient.uploadFromFile(
          account: account,
          secret: activeSecret,
          localPath: localOutput,
          remotePath: remoteOutput,
          overwriteRemoteId: overwriteOriginal ? file.remoteId : null,
          onSecretUpdated: handleSecretUpdate,
        );
        uploadedPaths.add(remoteOutput);

        await _tryDeleteFile(localInput);
        await _tryDeleteFile(localOutput);
      }

      record = record.copyWith(
        status: TaskStatus.succeeded,
        progress: 1.0,
        inputBytes: totalInputBytes,
        outputBytes: totalOutputBytes,
        outputPaths: uploadedPaths,
        finishedAt: DateTime.now(),
        stageMessage:
            '已完成并清理缓存（${formatBytes(totalInputBytes)} → ${formatBytes(totalOutputBytes)}）',
      );
      await _storage.prependTask(record);
      onUpdate?.call(record);
      return record;
    } catch (e) {
      record = record.copyWith(
        status: TaskStatus.failed,
        finishedAt: DateTime.now(),
        errorMessage: e.toString(),
        stageMessage: '处理失败，已清理临时缓存',
      );
      await _storage.prependTask(record);
      onUpdate?.call(record);
      rethrow;
    } finally {
      await _cacheManager.deleteJobDir(jobDir);
    }
  }

  Future<TaskRecord> splitFile({
    required DriveAccount account,
    required DriveSecret secret,
    required RemoteFile file,
    required PdfSplitMode mode,
    String? ranges,
    int? chunkSize,
    String? targetDir,
    bool isAutomated = false,
    TaskUpdateCallback? onUpdate,
  }) async {
    final jobId = _uuid.v4();
    var activeSecret = secret;
    Future<void> handleSecretUpdate(DriveSecret updated) async {
      activeSecret = updated;
      await _storage.saveDriveSecret(account.id, updated);
    }

    var record = TaskRecord(
      id: jobId,
      title: '拆分 ${file.name}',
      operationType: isAutomated
          ? TaskOperationType.automation
          : TaskOperationType.split,
      accountName: account.name,
      status: TaskStatus.running,
      createdAt: DateTime.now(),
      stageMessage: '正在拉取 ${file.name}...',
      isAutomated: isAutomated,
    );
    onUpdate?.call(record);

    Directory? jobDir;
    try {
      jobDir = await _cacheManager.createJobDir(jobId);
      final localInput = p.join(jobDir.path, 'source.pdf');
      final localOutDir = p.join(jobDir.path, 'parts');

      await _driveClient.downloadToFile(
        account: account,
        secret: activeSecret,
        file: file,
        localPath: localInput,
        onSecretUpdated: handleSecretUpdate,
      );
      final inputBytes = await File(localInput).length();

      record = record.copyWith(
        progress: 0.4,
        inputBytes: inputBytes,
        stageMessage: '正在拆分 PDF 页面...',
      );
      onUpdate?.call(record);

      final splitResult = await _pdfEngine.splitPdf(
        inputPath: localInput,
        outputDir: localOutDir,
        baseName: stripPdfExtension(file.name),
        mode: mode,
        ranges: ranges,
        chunkSize: chunkSize,
      );

      final destDir = targetDir != null && targetDir.isNotEmpty
          ? targetDir
          : parentRemoteDir(file.path);
      await _driveClient.ensureDirectory(
        account,
        activeSecret,
        destDir,
        onSecretUpdated: handleSecretUpdate,
      );

      final uploadedPaths = <String>[];
      int totalOutBytes = 0;

      for (int i = 0; i < splitResult.outputPaths.length; i++) {
        final localPart = splitResult.outputPaths[i];
        final partName = p.basename(localPart);
        final remotePart = joinRemotePath(destDir, partName);
        totalOutBytes += await File(localPart).length();

        record = record.copyWith(
          progress: 0.5 + 0.48 * ((i + 1) / splitResult.outputPaths.length),
          stageMessage:
              '正在回传分片 (${i + 1}/${splitResult.outputPaths.length}): $partName',
        );
        onUpdate?.call(record);

        await _driveClient.uploadFromFile(
          account: account,
          secret: activeSecret,
          localPath: localPart,
          remotePath: remotePart,
          onSecretUpdated: handleSecretUpdate,
        );
        uploadedPaths.add(remotePart);
      }

      record = record.copyWith(
        status: TaskStatus.succeeded,
        progress: 1.0,
        outputBytes: totalOutBytes,
        outputPaths: uploadedPaths,
        finishedAt: DateTime.now(),
        stageMessage:
            '拆分完成，共生成 ${uploadedPaths.length} 个文件（源文档 ${splitResult.totalPages} 页）',
      );
      await _storage.prependTask(record);
      onUpdate?.call(record);
      return record;
    } catch (e) {
      record = record.copyWith(
        status: TaskStatus.failed,
        finishedAt: DateTime.now(),
        errorMessage: e.toString(),
        stageMessage: '拆分失败，已清理临时缓存',
      );
      await _storage.prependTask(record);
      onUpdate?.call(record);
      rethrow;
    } finally {
      await _cacheManager.deleteJobDir(jobDir);
    }
  }

  Future<TaskRecord> mergeFiles({
    required DriveAccount account,
    required DriveSecret secret,
    required List<RemoteFile> files,
    required String outputFileName,
    String? targetDir,
    bool isAutomated = false,
    TaskUpdateCallback? onUpdate,
  }) async {
    final jobId = _uuid.v4();
    var activeSecret = secret;
    Future<void> handleSecretUpdate(DriveSecret updated) async {
      activeSecret = updated;
      await _storage.saveDriveSecret(account.id, updated);
    }

    final safeOutName = outputFileName.toLowerCase().endsWith('.pdf')
        ? outputFileName
        : '$outputFileName.pdf';

    var record = TaskRecord(
      id: jobId,
      title: '合并 ${files.length} 个 PDF → $safeOutName',
      operationType: isAutomated
          ? TaskOperationType.automation
          : TaskOperationType.merge,
      accountName: account.name,
      status: TaskStatus.running,
      createdAt: DateTime.now(),
      stageMessage: '准备拉取待合并文件...',
      isAutomated: isAutomated,
    );
    onUpdate?.call(record);

    Directory? jobDir;
    try {
      jobDir = await _cacheManager.createJobDir(jobId);
      final localInputs = <String>[];
      int totalInputBytes = 0;

      for (int i = 0; i < files.length; i++) {
        final file = files[i];
        final localPath = p.join(jobDir.path, 'merge_$i.pdf');
        record = record.copyWith(
          progress: 0.55 * ((i + 1) / files.length),
          stageMessage: '正在拉取 (${i + 1}/${files.length}): ${file.name}',
        );
        onUpdate?.call(record);

        await _driveClient.downloadToFile(
          account: account,
          secret: activeSecret,
          file: file,
          localPath: localPath,
          onSecretUpdated: handleSecretUpdate,
        );
        totalInputBytes += await File(localPath).length();
        localInputs.add(localPath);
      }

      record = record.copyWith(
        progress: 0.7,
        inputBytes: totalInputBytes,
        stageMessage: '正在无损合并 ${files.length} 个文档...',
      );
      onUpdate?.call(record);

      final localMerged = p.join(jobDir.path, safeOutName);
      final mergeRes = await _pdfEngine.mergePdfs(
        inputPaths: localInputs,
        outputPath: localMerged,
      );

      final destDir = targetDir != null && targetDir.isNotEmpty
          ? targetDir
          : parentRemoteDir(files.first.path);
      await _driveClient.ensureDirectory(
        account,
        activeSecret,
        destDir,
        onSecretUpdated: handleSecretUpdate,
      );
      final remoteOutput = joinRemotePath(destDir, safeOutName);

      record = record.copyWith(
        progress: 0.85,
        stageMessage: '正在回传合并结果 $safeOutName...',
      );
      onUpdate?.call(record);

      await _driveClient.uploadFromFile(
        account: account,
        secret: activeSecret,
        localPath: localMerged,
        remotePath: remoteOutput,
        onSecretUpdated: handleSecretUpdate,
      );

      record = record.copyWith(
        status: TaskStatus.succeeded,
        progress: 1.0,
        outputBytes: mergeRes.sizeBytes,
        outputPaths: [remoteOutput],
        finishedAt: DateTime.now(),
        stageMessage:
            '合并完成（共 ${mergeRes.totalPages} 页，${formatBytes(mergeRes.sizeBytes)}），已清理缓存',
      );
      await _storage.prependTask(record);
      onUpdate?.call(record);
      return record;
    } catch (e) {
      record = record.copyWith(
        status: TaskStatus.failed,
        finishedAt: DateTime.now(),
        errorMessage: e.toString(),
        stageMessage: '合并失败，已清理临时缓存',
      );
      await _storage.prependTask(record);
      onUpdate?.call(record);
      rethrow;
    } finally {
      await _cacheManager.deleteJobDir(jobDir);
    }
  }

  Future<String> executeAutomationRule({
    required AutomationRule rule,
    TaskUpdateCallback? onUpdate,
  }) async {
    final accounts = await _storage.loadAccounts();
    final account = accounts.cast<DriveAccount?>().firstWhere(
      (a) => a?.id == rule.accountId,
      orElse: () => null,
    );
    if (account == null) {
      return '跳过：未找到关联网盘账号';
    }
    var secret = await _storage.loadDriveSecret(account.id);
    final entries = await _driveClient.listDirectory(
      account,
      secret,
      rule.sourceDir,
      onSecretUpdated: (updated) async {
        secret = updated;
        await _storage.saveDriveSecret(account.id, updated);
      },
    );

    final processed = await _storage.loadProcessedFingerprints(rule.id);
    final minBytes = (rule.minSizeMb * 1024 * 1024).round();
    final suffixLower = rule.outputSuffix.toLowerCase();

    final candidates = entries.where((f) {
      if (!f.isPdf) return false;
      if (processed.contains(f.fingerprint)) return false;
      if (rule.actionType == AutomationActionType.compress &&
          f.sizeBytes > 0 &&
          f.sizeBytes < minBytes) {
        return false;
      }
      if (!rule.overwriteOriginal &&
          suffixLower.isNotEmpty &&
          stripPdfExtension(f.name).toLowerCase().endsWith(suffixLower)) {
        return false;
      }
      return true;
    }).toList();

    if (candidates.isEmpty) {
      return '本次扫描未发现新的待处理 PDF';
    }

    String summary;
    switch (rule.actionType) {
      case AutomationActionType.compress:
        final rec = await compressFiles(
          account: account,
          secret: secret,
          files: candidates,
          preset: rule.compressPreset,
          overwriteOriginal: rule.overwriteOriginal,
          targetDir: rule.outputDir,
          suffix: rule.outputSuffix,
          isAutomated: true,
          onUpdate: onUpdate,
        );
        summary =
            '压缩 ${candidates.length} 个文件（${formatBytes(rec.inputBytes)} → ${formatBytes(rec.outputBytes)}）';
        break;

      case AutomationActionType.split:
        int generatedCount = 0;
        for (final file in candidates) {
          final rec = await splitFile(
            account: account,
            secret: secret,
            file: file,
            mode: rule.splitMode,
            ranges: rule.splitRanges,
            chunkSize: rule.splitChunkSize,
            targetDir: rule.outputDir,
            isAutomated: true,
            onUpdate: onUpdate,
          );
          generatedCount += rec.outputPaths.length;
        }
        summary = '拆分 ${candidates.length} 个文件，输出 $generatedCount 个分片';
        break;

      case AutomationActionType.mergeAll:
        if (candidates.length < 2) {
          return '待合并的新 PDF 不足 2 个，等待下次扫描';
        }
        final stamp = DateTime.now()
            .toIso8601String()
            .replaceAll(':', '-')
            .substring(0, 16);
        final rec = await mergeFiles(
          account: account,
          secret: secret,
          files: candidates,
          outputFileName: 'merged_$stamp.pdf',
          targetDir: rule.outputDir,
          isAutomated: true,
          onUpdate: onUpdate,
        );
        summary =
            '合并 ${candidates.length} 个文件 → ${p.basename(rec.outputPaths.first)}';
        break;
    }

    await _storage.addProcessedFingerprints(
      rule.id,
      candidates.map((f) => f.fingerprint),
    );
    return summary;
  }

  Future<void> _tryDeleteFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }
}
