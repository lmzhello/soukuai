import 'dart:async';

import 'package:flutter/services.dart';

class IncomingPdfFile {
  const IncomingPdfFile({
    required this.name,
    required this.localPath,
    required this.sizeBytes,
    this.sourceUri,
  });

  final String name;
  final String localPath;
  final int sizeBytes;
  final String? sourceUri;

  factory IncomingPdfFile.fromMap(Map<dynamic, dynamic> map) {
    return IncomingPdfFile(
      name: (map['name'] as String?) ?? 'document.pdf',
      localPath: (map['localPath'] as String?) ?? '',
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      sourceUri: map['sourceUri'] as String?,
    );
  }
}

class SystemFileBridge {
  SystemFileBridge({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('com.lmzhello.cloud_pdf_pilot/system_files') {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  final MethodChannel _channel;
  final StreamController<List<IncomingPdfFile>> _incomingController =
      StreamController<List<IncomingPdfFile>>.broadcast();

  Stream<List<IncomingPdfFile>> get onIncomingFiles =>
      _incomingController.stream;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onIncomingFiles') {
      final rawList = (call.arguments as List<dynamic>?) ?? [];
      final files = rawList
          .whereType<Map<dynamic, dynamic>>()
          .map(IncomingPdfFile.fromMap)
          .where((f) => f.localPath.isNotEmpty)
          .toList();
      if (files.isNotEmpty) {
        _incomingController.add(files);
      }
    }
    return null;
  }

  Future<List<IncomingPdfFile>> consumePendingIncomingFiles() async {
    try {
      final rawList = await _channel.invokeListMethod<dynamic>(
        'consumePendingIncomingFiles',
      );
      if (rawList == null) return [];
      return rawList
          .whereType<Map<dynamic, dynamic>>()
          .map(IncomingPdfFile.fromMap)
          .where((f) => f.localPath.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<IncomingPdfFile>> pickSystemPdfs() async {
    final rawList = await _channel.invokeListMethod<dynamic>('pickSystemPdfs');
    if (rawList == null) return [];
    return rawList
        .whereType<Map<dynamic, dynamic>>()
        .map(IncomingPdfFile.fromMap)
        .where((f) => f.localPath.isNotEmpty)
        .toList();
  }

  Future<List<IncomingPdfFile>> pickSystemImages() async {
    final rawList = await _channel.invokeListMethod<dynamic>(
      'pickSystemImages',
    );
    if (rawList == null) return [];
    return rawList
        .whereType<Map<dynamic, dynamic>>()
        .map(IncomingPdfFile.fromMap)
        .where((f) => f.localPath.isNotEmpty)
        .toList();
  }

  Future<bool> saveFileToSystem({
    required String sourcePath,
    required String suggestedName,
    String? mimeType,
  }) async {
    final ok = await _channel.invokeMethod<bool>('saveFileToSystem', {
      'sourcePath': sourcePath,
      'suggestedName': suggestedName,
      'mimeType': ?mimeType,
    });
    return ok ?? false;
  }

  Future<void> shareFiles(List<String> paths) async {
    await _channel.invokeMethod<bool>('shareFiles', {'paths': paths});
  }

  void dispose() {
    _incomingController.close();
  }
}
