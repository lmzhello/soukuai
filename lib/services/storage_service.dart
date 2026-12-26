import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/automation_rule.dart';
import '../models/drive_account.dart';
import '../models/task_record.dart';

class StorageService {
  StorageService({
    this._prefs,
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const _kAccountsKey = 'cloud_pdf_accounts_v1';
  static const _kRulesKey = 'cloud_pdf_rules_v1';
  static const _kTasksKey = 'cloud_pdf_tasks_v1';
  static const _kProcessedKey = 'cloud_pdf_processed_fingerprints_v1';
  static const _kDefaultPresetKey = 'cloud_pdf_default_preset_v1';
  static const _kPasswordPrefix = 'cloud_pdf_pwd_';
  static const _kFallbackPwdPrefix = 'cloud_pdf_pwd_fb_';

  SharedPreferences? _prefs;
  final FlutterSecureStorage _secureStorage;

  Future<SharedPreferences> _getPrefs() async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  Future<List<DriveAccount>> loadAccounts() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_kAccountsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => DriveAccount.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveAccounts(List<DriveAccount> accounts) async {
    final prefs = await _getPrefs();
    final encoded = jsonEncode(accounts.map((e) => e.toJson()).toList());
    await prefs.setString(_kAccountsKey, encoded);
  }

  Future<void> savePassword(String accountId, String password) async {
    try {
      await _secureStorage.write(
        key: '$_kPasswordPrefix$accountId',
        value: password,
      );
    } catch (_) {
      final prefs = await _getPrefs();
      await prefs.setString(
        '$_kFallbackPwdPrefix$accountId',
        base64Encode(utf8.encode(password)),
      );
    }
  }

  Future<String> loadPassword(String accountId) async {
    try {
      final value = await _secureStorage.read(key: '$_kPasswordPrefix$accountId');
      if (value != null) return value;
    } catch (_) {
      // Fall back to SharedPreferences if secure storage is unavailable in test/headless mode.
    }
    final prefs = await _getPrefs();
    final fb = prefs.getString('$_kFallbackPwdPrefix$accountId');
    if (fb == null) return '';
    try {
      return utf8.decode(base64Decode(fb));
    } catch (_) {
      return '';
    }
  }

  Future<void> deletePassword(String accountId) async {
    try {
      await _secureStorage.delete(key: '$_kPasswordPrefix$accountId');
    } catch (_) {}
    final prefs = await _getPrefs();
    await prefs.remove('$_kFallbackPwdPrefix$accountId');
  }

  Future<void> saveDriveSecret(String accountId, DriveSecret secret) async {
    await savePassword(accountId, secret.encode());
  }

  Future<DriveSecret> loadDriveSecret(String accountId) async {
    final raw = await loadPassword(accountId);
    return DriveSecret.decode(raw);
  }

  Future<List<AutomationRule>> loadRules() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_kRulesKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => AutomationRule.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveRules(List<AutomationRule> rules) async {
    final prefs = await _getPrefs();
    final encoded = jsonEncode(rules.map((e) => e.toJson()).toList());
    await prefs.setString(_kRulesKey, encoded);
  }

  Future<List<TaskRecord>> loadTasks() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_kTasksKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => TaskRecord.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveTasks(List<TaskRecord> tasks) async {
    final prefs = await _getPrefs();
    final trimmed = tasks.take(100).toList();
    final encoded = jsonEncode(trimmed.map((e) => e.toJson()).toList());
    await prefs.setString(_kTasksKey, encoded);
  }

  Future<void> prependTask(TaskRecord task) async {
    final existing = await loadTasks();
    final filtered = existing.where((t) => t.id != task.id).toList();
    filtered.insert(0, task);
    await saveTasks(filtered);
  }

  Future<Set<String>> loadProcessedFingerprints(String ruleId) async {
    final prefs = await _getPrefs();
    final list = prefs.getStringList('$_kProcessedKey:$ruleId');
    return list?.toSet() ?? <String>{};
  }

  Future<void> addProcessedFingerprints(
    String ruleId,
    Iterable<String> fingerprints,
  ) async {
    final prefs = await _getPrefs();
    final current = await loadProcessedFingerprints(ruleId);
    current.addAll(fingerprints);
    final capped = current.length > 500
        ? current.skip(current.length - 500).toList()
        : current.toList();
    await prefs.setStringList('$_kProcessedKey:$ruleId', capped);
  }

  Future<void> clearProcessedFingerprints(String ruleId) async {
    final prefs = await _getPrefs();
    await prefs.remove('$_kProcessedKey:$ruleId');
  }

  Future<PdfCompressionPreset> loadDefaultPreset() async {
    final prefs = await _getPrefs();
    return PdfCompressionPreset.fromId(
      prefs.getString(_kDefaultPresetKey) ?? 'balanced',
    );
  }

  Future<void> saveDefaultPreset(PdfCompressionPreset preset) async {
    final prefs = await _getPrefs();
    await prefs.setString(_kDefaultPresetKey, preset.id);
  }
}
