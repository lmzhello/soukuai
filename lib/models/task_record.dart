enum TaskOperationType {
  compress,
  split,
  merge,
  automation;

  String get label => switch (this) {
    TaskOperationType.compress => 'PDF 压缩',
    TaskOperationType.split => 'PDF 拆分',
    TaskOperationType.merge => 'PDF 合并',
    TaskOperationType.automation => '定时自动化',
  };

  static TaskOperationType fromId(String? id) {
    return TaskOperationType.values.firstWhere(
      (e) => e.name == id,
      orElse: () => TaskOperationType.compress,
    );
  }
}

enum TaskStatus {
  running,
  succeeded,
  failed;

  static TaskStatus fromId(String? id) {
    return TaskStatus.values.firstWhere(
      (e) => e.name == id,
      orElse: () => TaskStatus.succeeded,
    );
  }
}

class TaskRecord {
  const TaskRecord({
    required this.id,
    required this.title,
    required this.operationType,
    required this.accountName,
    required this.status,
    required this.createdAt,
    this.progress = 0.0,
    this.stageMessage = '',
    this.inputBytes = 0,
    this.outputBytes = 0,
    this.outputPaths = const [],
    this.finishedAt,
    this.errorMessage,
    this.isAutomated = false,
  });

  final String id;
  final String title;
  final TaskOperationType operationType;
  final String accountName;
  final TaskStatus status;
  final double progress;
  final String stageMessage;
  final int inputBytes;
  final int outputBytes;
  final List<String> outputPaths;
  final DateTime createdAt;
  final DateTime? finishedAt;
  final String? errorMessage;
  final bool isAutomated;

  double? get savedRatio {
    if (operationType != TaskOperationType.compress &&
        operationType != TaskOperationType.automation) {
      return null;
    }
    if (inputBytes <= 0 || outputBytes <= 0) return null;
    return (inputBytes - outputBytes) / inputBytes;
  }

  TaskRecord copyWith({
    TaskStatus? status,
    double? progress,
    String? stageMessage,
    int? inputBytes,
    int? outputBytes,
    List<String>? outputPaths,
    DateTime? finishedAt,
    String? errorMessage,
  }) {
    return TaskRecord(
      id: id,
      title: title,
      operationType: operationType,
      accountName: accountName,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      stageMessage: stageMessage ?? this.stageMessage,
      inputBytes: inputBytes ?? this.inputBytes,
      outputBytes: outputBytes ?? this.outputBytes,
      outputPaths: outputPaths ?? this.outputPaths,
      createdAt: createdAt,
      finishedAt: finishedAt ?? this.finishedAt,
      errorMessage: errorMessage ?? this.errorMessage,
      isAutomated: isAutomated,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'operationType': operationType.name,
    'accountName': accountName,
    'status': status.name,
    'progress': progress,
    'stageMessage': stageMessage,
    'inputBytes': inputBytes,
    'outputBytes': outputBytes,
    'outputPaths': outputPaths,
    'createdAt': createdAt.toIso8601String(),
    'finishedAt': finishedAt?.toIso8601String(),
    'errorMessage': errorMessage,
    'isAutomated': isAutomated,
  };

  factory TaskRecord.fromJson(Map<String, dynamic> json) {
    return TaskRecord(
      id: json['id'] as String,
      title: json['title'] as String,
      operationType: TaskOperationType.fromId(json['operationType'] as String?),
      accountName: (json['accountName'] as String?) ?? '',
      status: TaskStatus.fromId(json['status'] as String?),
      progress: (json['progress'] as num?)?.toDouble() ?? 1.0,
      stageMessage: (json['stageMessage'] as String?) ?? '',
      inputBytes: (json['inputBytes'] as num?)?.toInt() ?? 0,
      outputBytes: (json['outputBytes'] as num?)?.toInt() ?? 0,
      outputPaths: ((json['outputPaths'] as List<dynamic>?) ?? [])
          .map((e) => e.toString())
          .toList(),
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      finishedAt: json['finishedAt'] != null
          ? DateTime.tryParse(json['finishedAt'] as String)
          : null,
      errorMessage: json['errorMessage'] as String?,
      isAutomated: (json['isAutomated'] as bool?) ?? false,
    );
  }
}
