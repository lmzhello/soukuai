import 'package:local_pdf_engine/local_pdf_engine.dart';

enum AutomationActionType {
  compress,
  split,
  mergeAll;

  String get label => switch (this) {
    AutomationActionType.compress => '自动批量压缩',
    AutomationActionType.split => '自动批量拆分',
    AutomationActionType.mergeAll => '自动合并目录内 PDF',
  };

  static AutomationActionType fromId(String? id) {
    return AutomationActionType.values.firstWhere(
      (e) => e.name == id,
      orElse: () => AutomationActionType.compress,
    );
  }
}

class AutomationRule {
  const AutomationRule({
    required this.id,
    required this.name,
    required this.accountId,
    required this.sourceDir,
    required this.outputDir,
    required this.actionType,
    this.enabled = true,
    this.compressPreset = PdfCompressionPreset.balanced,
    this.splitMode = PdfSplitMode.everyN,
    this.splitChunkSize = 10,
    this.splitRanges = '1-5',
    this.minSizeMb = 1.0,
    this.overwriteOriginal = false,
    this.outputSuffix = '_processed',
    this.intervalMinutes = 60,
    this.wifiOnly = true,
    this.chargingOnly = false,
    this.lastRunAt,
    this.lastSummary,
  });

  final String id;
  final String name;
  final String accountId;
  final String sourceDir;
  final String outputDir;
  final AutomationActionType actionType;
  final bool enabled;
  final PdfCompressionPreset compressPreset;
  final PdfSplitMode splitMode;
  final int splitChunkSize;
  final String splitRanges;
  final double minSizeMb;
  final bool overwriteOriginal;
  final String outputSuffix;
  final int intervalMinutes;
  final bool wifiOnly;
  final bool chargingOnly;
  final DateTime? lastRunAt;
  final String? lastSummary;

  String get intervalLabel {
    if (intervalMinutes < 60) return '每 $intervalMinutes 分钟';
    if (intervalMinutes == 60) return '每小时';
    if (intervalMinutes < 1440) return '每 ${intervalMinutes ~/ 60} 小时';
    if (intervalMinutes == 1440) return '每天';
    return '每 ${intervalMinutes ~/ 1440} 天';
  }

  AutomationRule copyWith({
    String? name,
    String? accountId,
    String? sourceDir,
    String? outputDir,
    AutomationActionType? actionType,
    bool? enabled,
    PdfCompressionPreset? compressPreset,
    PdfSplitMode? splitMode,
    int? splitChunkSize,
    String? splitRanges,
    double? minSizeMb,
    bool? overwriteOriginal,
    String? outputSuffix,
    int? intervalMinutes,
    bool? wifiOnly,
    bool? chargingOnly,
    DateTime? lastRunAt,
    String? lastSummary,
  }) {
    return AutomationRule(
      id: id,
      name: name ?? this.name,
      accountId: accountId ?? this.accountId,
      sourceDir: sourceDir ?? this.sourceDir,
      outputDir: outputDir ?? this.outputDir,
      actionType: actionType ?? this.actionType,
      enabled: enabled ?? this.enabled,
      compressPreset: compressPreset ?? this.compressPreset,
      splitMode: splitMode ?? this.splitMode,
      splitChunkSize: splitChunkSize ?? this.splitChunkSize,
      splitRanges: splitRanges ?? this.splitRanges,
      minSizeMb: minSizeMb ?? this.minSizeMb,
      overwriteOriginal: overwriteOriginal ?? this.overwriteOriginal,
      outputSuffix: outputSuffix ?? this.outputSuffix,
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      chargingOnly: chargingOnly ?? this.chargingOnly,
      lastRunAt: lastRunAt ?? this.lastRunAt,
      lastSummary: lastSummary ?? this.lastSummary,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'accountId': accountId,
    'sourceDir': sourceDir,
    'outputDir': outputDir,
    'actionType': actionType.name,
    'enabled': enabled,
    'compressPreset': compressPreset.id,
    'splitMode': splitMode.id,
    'splitChunkSize': splitChunkSize,
    'splitRanges': splitRanges,
    'minSizeMb': minSizeMb,
    'overwriteOriginal': overwriteOriginal,
    'outputSuffix': outputSuffix,
    'intervalMinutes': intervalMinutes,
    'wifiOnly': wifiOnly,
    'chargingOnly': chargingOnly,
    'lastRunAt': lastRunAt?.toIso8601String(),
    'lastSummary': lastSummary,
  };

  factory AutomationRule.fromJson(Map<String, dynamic> json) {
    return AutomationRule(
      id: json['id'] as String,
      name: json['name'] as String,
      accountId: json['accountId'] as String,
      sourceDir: (json['sourceDir'] as String?) ?? '/',
      outputDir: (json['outputDir'] as String?) ?? '/',
      actionType: AutomationActionType.fromId(json['actionType'] as String?),
      enabled: (json['enabled'] as bool?) ?? true,
      compressPreset: PdfCompressionPreset.fromId(
        (json['compressPreset'] as String?) ?? 'balanced',
      ),
      splitMode: PdfSplitMode.fromId(
        (json['splitMode'] as String?) ?? 'every_n',
      ),
      splitChunkSize: (json['splitChunkSize'] as num?)?.toInt() ?? 10,
      splitRanges: (json['splitRanges'] as String?) ?? '1-5',
      minSizeMb: (json['minSizeMb'] as num?)?.toDouble() ?? 1.0,
      overwriteOriginal: (json['overwriteOriginal'] as bool?) ?? false,
      outputSuffix: (json['outputSuffix'] as String?) ?? '_processed',
      intervalMinutes: (json['intervalMinutes'] as num?)?.toInt() ?? 60,
      wifiOnly: (json['wifiOnly'] as bool?) ?? true,
      chargingOnly: (json['chargingOnly'] as bool?) ?? false,
      lastRunAt: json['lastRunAt'] != null
          ? DateTime.tryParse(json['lastRunAt'] as String)
          : null,
      lastSummary: json['lastSummary'] as String?,
    );
  }
}
