import 'package:flutter/services.dart';

enum PdfCompressionPreset {
  light,
  balanced,
  extreme;

  String get id => name;

  String get label => switch (this) {
    PdfCompressionPreset.light => '轻度压缩（保留矢量文字）',
    PdfCompressionPreset.balanced => '均衡压缩（推荐 · 130 DPI）',
    PdfCompressionPreset.extreme => '极致压缩（最小体积 · 96 DPI）',
  };

  String get description => switch (this) {
    PdfCompressionPreset.light => '仅重压缩内嵌大图，文字保持完全清晰可搜索',
    PdfCompressionPreset.balanced => '适合扫描件与图文混排，通常可减少 40%~70% 体积',
    PdfCompressionPreset.extreme => '适合手机快速浏览与归档，体积最小',
  };

  static PdfCompressionPreset fromId(String value) {
    return PdfCompressionPreset.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PdfCompressionPreset.balanced,
    );
  }
}

enum PdfSplitMode {
  ranges,
  extractSingle,
  everyN,
  singlePages;

  String get id => switch (this) {
    PdfSplitMode.ranges => 'ranges',
    PdfSplitMode.extractSingle => 'extract_single',
    PdfSplitMode.everyN => 'every_n',
    PdfSplitMode.singlePages => 'single_pages',
  };

  String get label => switch (this) {
    PdfSplitMode.ranges => '按页码范围拆分为多个文件',
    PdfSplitMode.extractSingle => '按页码范围提取为单个文件',
    PdfSplitMode.everyN => '按固定页数均分',
    PdfSplitMode.singlePages => '每页拆分为独立 PDF',
  };

  static PdfSplitMode fromId(String value) {
    return PdfSplitMode.values.firstWhere(
      (e) => e.id == value,
      orElse: () => PdfSplitMode.everyN,
    );
  }
}

class PdfInfoResult {
  const PdfInfoResult({
    required this.pageCount,
    required this.sizeBytes,
  });

  final int pageCount;
  final int sizeBytes;
}

class PdfCompressResult {
  const PdfCompressResult({
    required this.outputPath,
    required this.originalBytes,
    required this.compressedBytes,
    required this.pageCount,
    required this.keptOriginal,
  });

  final String outputPath;
  final int originalBytes;
  final int compressedBytes;
  final int pageCount;
  final bool keptOriginal;

  double get savedRatio {
    if (originalBytes <= 0) return 0;
    return (originalBytes - compressedBytes) / originalBytes;
  }
}

class PdfSplitResult {
  const PdfSplitResult({
    required this.outputPaths,
    required this.totalPages,
  });

  final List<String> outputPaths;
  final int totalPages;
}

class PdfMergeResult {
  const PdfMergeResult({
    required this.outputPath,
    required this.totalPages,
    required this.sizeBytes,
  });

  final String outputPath;
  final int totalPages;
  final int sizeBytes;
}

abstract class PdfEngineApi {
  Future<PdfInfoResult> getPdfInfo(String inputPath);

  Future<PdfCompressResult> compressPdf({
    required String inputPath,
    required String outputPath,
    required PdfCompressionPreset preset,
  });

  Future<PdfSplitResult> splitPdf({
    required String inputPath,
    required String outputDir,
    required String baseName,
    required PdfSplitMode mode,
    String? ranges,
    int? chunkSize,
  });

  Future<PdfMergeResult> mergePdfs({
    required List<String> inputPaths,
    required String outputPath,
  });
}

class LocalPdfEngine implements PdfEngineApi {
  LocalPdfEngine({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.lmzhello.local_pdf_engine/methods');

  final MethodChannel _channel;

  @override
  Future<PdfInfoResult> getPdfInfo(String inputPath) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'getPdfInfo',
      {'inputPath': inputPath},
    );
    if (result == null) {
      throw PlatformException(code: 'NULL_RESULT', message: '无法读取 PDF 信息');
    }
    return PdfInfoResult(
      pageCount: (result['pageCount'] as num).toInt(),
      sizeBytes: (result['sizeBytes'] as num).toInt(),
    );
  }

  @override
  Future<PdfCompressResult> compressPdf({
    required String inputPath,
    required String outputPath,
    required PdfCompressionPreset preset,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'compressPdf',
      {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'preset': preset.id,
      },
    );
    if (result == null) {
      throw PlatformException(code: 'NULL_RESULT', message: 'PDF 压缩未返回结果');
    }
    return PdfCompressResult(
      outputPath: result['outputPath'] as String,
      originalBytes: (result['originalBytes'] as num).toInt(),
      compressedBytes: (result['compressedBytes'] as num).toInt(),
      pageCount: (result['pageCount'] as num).toInt(),
      keptOriginal: (result['keptOriginal'] as bool?) ?? false,
    );
  }

  @override
  Future<PdfSplitResult> splitPdf({
    required String inputPath,
    required String outputDir,
    required String baseName,
    required PdfSplitMode mode,
    String? ranges,
    int? chunkSize,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'splitPdf',
      {
        'inputPath': inputPath,
        'outputDir': outputDir,
        'baseName': baseName,
        'mode': mode.id,
        'ranges': ranges,
        'chunkSize': chunkSize,
      },
    );
    if (result == null) {
      throw PlatformException(code: 'NULL_RESULT', message: 'PDF 拆分未返回结果');
    }
    final paths = (result['outputPaths'] as List<dynamic>)
        .map((e) => e.toString())
        .toList();
    return PdfSplitResult(
      outputPaths: paths,
      totalPages: (result['totalPages'] as num).toInt(),
    );
  }

  @override
  Future<PdfMergeResult> mergePdfs({
    required List<String> inputPaths,
    required String outputPath,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'mergePdfs',
      {
        'inputPaths': inputPaths,
        'outputPath': outputPath,
      },
    );
    if (result == null) {
      throw PlatformException(code: 'NULL_RESULT', message: 'PDF 合并未返回结果');
    }
    return PdfMergeResult(
      outputPath: result['outputPath'] as String,
      totalPages: (result['totalPages'] as num).toInt(),
      sizeBytes: (result['sizeBytes'] as num).toInt(),
    );
  }
}
