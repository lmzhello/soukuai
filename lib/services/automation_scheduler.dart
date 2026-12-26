import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:workmanager/workmanager.dart';

import '../models/automation_rule.dart';
import 'cache_manager.dart';
import 'drive_client_router.dart';
import 'pdf_task_executor.dart';
import 'storage_service.dart';

const String kAutomationTaskName = 'cloud_pdf_automation_rule_run';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      final storage = StorageService();
      final executor = PdfTaskExecutor(
        driveClient: DriveClientRouter(),
        pdfEngine: LocalPdfEngine(),
        cacheManager: CacheManager(),
        storage: storage,
      );

      final rules = await storage.loadRules();
      final ruleId = inputData?['ruleId'] as String?;

      final targetRules = ruleId != null
          ? rules.where((r) => r.id == ruleId && r.enabled).toList()
          : rules.where((r) => r.enabled).toList();

      if (targetRules.isEmpty) {
        return true;
      }

      final updatedRules = List<AutomationRule>.from(rules);
      for (final rule in targetRules) {
        final summary = await executor.executeAutomationRule(rule: rule);
        final idx = updatedRules.indexWhere((r) => r.id == rule.id);
        if (idx != -1) {
          updatedRules[idx] = updatedRules[idx].copyWith(
            lastRunAt: DateTime.now(),
            lastSummary: summary,
          );
        }
      }
      await storage.saveRules(updatedRules);
      return true;
    } catch (_) {
      return false;
    }
  });
}

class AutomationScheduler {
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      await Workmanager().initialize(callbackDispatcher);
      _initialized = true;
    } catch (_) {
      // Ignore on unsupported platforms (e.g., unit test runner).
    }
  }

  String _uniqueName(String ruleId) => 'cloud_pdf_rule_$ruleId';

  Future<void> scheduleRule(AutomationRule rule) async {
    await initialize();
    if (!_initialized) return;

    if (!rule.enabled) {
      await cancelRule(rule.id);
      return;
    }

    final minutes = max(15, rule.intervalMinutes);
    await Workmanager().registerPeriodicTask(
      _uniqueName(rule.id),
      kAutomationTaskName,
      frequency: Duration(minutes: minutes),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
      inputData: {'ruleId': rule.id},
      constraints: Constraints(
        networkType: rule.wifiOnly
            ? NetworkType.unmetered
            : NetworkType.connected,
        requiresCharging: rule.chargingOnly,
      ),
    );
  }

  Future<void> cancelRule(String ruleId) async {
    if (!_initialized) return;
    try {
      await Workmanager().cancelByUniqueName(_uniqueName(ruleId));
    } catch (_) {}
  }

  Future<void> syncAllRules(List<AutomationRule> rules) async {
    await initialize();
    if (!_initialized) return;
    for (final rule in rules) {
      if (rule.enabled) {
        await scheduleRule(rule);
      } else {
        await cancelRule(rule.id);
      }
    }
  }
}
