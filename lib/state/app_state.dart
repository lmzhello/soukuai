import 'package:flutter/foundation.dart';
import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:uuid/uuid.dart';

import '../models/automation_rule.dart';
import '../models/drive_account.dart';
import '../models/remote_file.dart';
import '../models/task_record.dart';
import '../services/automation_scheduler.dart';
import '../services/cache_manager.dart';
import '../services/pdf_task_executor.dart';
import '../services/storage_service.dart';
import '../services/webdav_service.dart';

class AppState extends ChangeNotifier {
  AppState({
    StorageService? storage,
    WebDavService? webDav,
    CacheManager? cacheManager,
    PdfEngineApi? pdfEngine,
    AutomationScheduler? scheduler,
  }) : storage = storage ?? StorageService(),
       webDav = webDav ?? WebDavService(),
       cacheManager = cacheManager ?? CacheManager(),
       pdfEngine = pdfEngine ?? LocalPdfEngine(),
       scheduler = scheduler ?? AutomationScheduler() {
    executor = PdfTaskExecutor(
      webDav: this.webDav,
      pdfEngine: this.pdfEngine,
      cacheManager: this.cacheManager,
      storage: this.storage,
    );
  }

  final StorageService storage;
  final WebDavService webDav;
  final CacheManager cacheManager;
  final PdfEngineApi pdfEngine;
  final AutomationScheduler scheduler;
  late final PdfTaskExecutor executor;
  final Uuid _uuid = const Uuid();

  bool isReady = false;
  List<DriveAccount> accounts = [];
  List<AutomationRule> rules = [];
  List<TaskRecord> tasks = [];
  final Map<String, TaskRecord> _activeTasks = {};
  PdfCompressionPreset defaultPreset = PdfCompressionPreset.balanced;
  int cacheBytes = 0;

  List<TaskRecord> get activeTasks => _activeTasks.values.toList();

  Future<void> init() async {
    accounts = await storage.loadAccounts();
    rules = await storage.loadRules();
    tasks = await storage.loadTasks();
    defaultPreset = await storage.loadDefaultPreset();
    cacheBytes = await cacheManager.getTotalCacheBytes();
    await scheduler.syncAllRules(rules);
    isReady = true;
    notifyListeners();
  }

  Future<void> refreshCacheSize() async {
    cacheBytes = await cacheManager.getTotalCacheBytes();
    notifyListeners();
  }

  Future<void> clearCache() async {
    await cacheManager.clearAllCache();
    await refreshCacheSize();
  }

  Future<void> refreshTasksFromDisk() async {
    tasks = await storage.loadTasks();
    rules = await storage.loadRules();
    await refreshCacheSize();
  }

  Future<void> setDefaultPreset(PdfCompressionPreset preset) async {
    defaultPreset = preset;
    await storage.saveDefaultPreset(preset);
    notifyListeners();
  }

  Future<void> saveAccount({
    String? existingId,
    required String name,
    required String baseUrl,
    required String username,
    required String password,
    required String rootPath,
    required DriveProviderPreset provider,
  }) async {
    final id = existingId ?? _uuid.v4();
    final account = DriveAccount(
      id: id,
      name: name.trim(),
      baseUrl: baseUrl.trim(),
      username: username.trim(),
      rootPath: rootPath.trim().isEmpty ? '/' : rootPath.trim(),
      provider: provider,
      createdAt: DateTime.now(),
    );

    final idx = accounts.indexWhere((a) => a.id == id);
    if (idx == -1) {
      accounts.add(account);
    } else {
      accounts[idx] = account;
    }
    await storage.saveAccounts(accounts);
    if (password.isNotEmpty || existingId == null) {
      await storage.savePassword(id, password);
    }
    notifyListeners();
  }

  Future<void> deleteAccount(String id) async {
    accounts.removeWhere((a) => a.id == id);
    await storage.saveAccounts(accounts);
    await storage.deletePassword(id);

    final relatedRules = rules.where((r) => r.accountId == id).toList();
    for (final rule in relatedRules) {
      await scheduler.cancelRule(rule.id);
    }
    rules.removeWhere((r) => r.accountId == id);
    await storage.saveRules(rules);
    notifyListeners();
  }

  Future<String> getAccountPassword(String accountId) {
    return storage.loadPassword(accountId);
  }

  Future<void> testAccountConnection(
    DriveAccount account,
    String password,
  ) async {
    await webDav.testConnection(account, password);
  }

  Future<List<RemoteFile>> listRemoteDir(
    DriveAccount account,
    String remotePath,
  ) async {
    final password = await storage.loadPassword(account.id);
    return webDav.listDirectory(account, password, remotePath);
  }

  void _handleTaskUpdate(TaskRecord record) {
    if (record.status == TaskStatus.running) {
      _activeTasks[record.id] = record;
    } else {
      _activeTasks.remove(record.id);
      tasks.removeWhere((t) => t.id == record.id);
      tasks.insert(0, record);
    }
    notifyListeners();
  }

  Future<TaskRecord> runCompress({
    required DriveAccount account,
    required List<RemoteFile> files,
    required PdfCompressionPreset preset,
    required bool overwriteOriginal,
    String? targetDir,
    String suffix = '_compressed',
  }) async {
    final password = await storage.loadPassword(account.id);
    try {
      return await executor.compressFiles(
        account: account,
        password: password,
        files: files,
        preset: preset,
        overwriteOriginal: overwriteOriginal,
        targetDir: targetDir,
        suffix: suffix,
        onUpdate: _handleTaskUpdate,
      );
    } finally {
      await refreshCacheSize();
    }
  }

  Future<TaskRecord> runSplit({
    required DriveAccount account,
    required RemoteFile file,
    required PdfSplitMode mode,
    String? ranges,
    int? chunkSize,
    String? targetDir,
  }) async {
    final password = await storage.loadPassword(account.id);
    try {
      return await executor.splitFile(
        account: account,
        password: password,
        file: file,
        mode: mode,
        ranges: ranges,
        chunkSize: chunkSize,
        targetDir: targetDir,
        onUpdate: _handleTaskUpdate,
      );
    } finally {
      await refreshCacheSize();
    }
  }

  Future<TaskRecord> runMerge({
    required DriveAccount account,
    required List<RemoteFile> files,
    required String outputFileName,
    String? targetDir,
  }) async {
    final password = await storage.loadPassword(account.id);
    try {
      return await executor.mergeFiles(
        account: account,
        password: password,
        files: files,
        outputFileName: outputFileName,
        targetDir: targetDir,
        onUpdate: _handleTaskUpdate,
      );
    } finally {
      await refreshCacheSize();
    }
  }

  Future<void> saveRule(AutomationRule rule) async {
    final idx = rules.indexWhere((r) => r.id == rule.id);
    if (idx == -1) {
      rules.insert(0, rule);
    } else {
      rules[idx] = rule;
    }
    await storage.saveRules(rules);
    await scheduler.scheduleRule(rule);
    notifyListeners();
  }

  Future<void> toggleRule(String ruleId, bool enabled) async {
    final idx = rules.indexWhere((r) => r.id == ruleId);
    if (idx == -1) return;
    final updated = rules[idx].copyWith(enabled: enabled);
    rules[idx] = updated;
    await storage.saveRules(rules);
    await scheduler.scheduleRule(updated);
    notifyListeners();
  }

  Future<void> deleteRule(String ruleId) async {
    await scheduler.cancelRule(ruleId);
    await storage.clearProcessedFingerprints(ruleId);
    rules.removeWhere((r) => r.id == ruleId);
    await storage.saveRules(rules);
    notifyListeners();
  }

  Future<void> resetRuleHistory(String ruleId) async {
    await storage.clearProcessedFingerprints(ruleId);
    notifyListeners();
  }

  Future<String> runRuleNow(AutomationRule rule) async {
    try {
      final summary = await executor.executeAutomationRule(
        rule: rule,
        onUpdate: _handleTaskUpdate,
      );
      final idx = rules.indexWhere((r) => r.id == rule.id);
      if (idx != -1) {
        rules[idx] = rules[idx].copyWith(
          lastRunAt: DateTime.now(),
          lastSummary: summary,
        );
        await storage.saveRules(rules);
      }
      notifyListeners();
      return summary;
    } finally {
      await refreshCacheSize();
    }
  }

  Future<void> clearTaskHistory() async {
    tasks.clear();
    await storage.saveTasks(tasks);
    notifyListeners();
  }
}
