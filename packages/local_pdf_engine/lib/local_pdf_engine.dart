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

class PdfAnalysisResult {
  const PdfAnalysisResult({
    required this.pageCount,
    required this.sizeBytes,
    required this.isEncrypted,
    required this.imageCount,
    required this.estimatedImageBytes,
    required this.hasSelectableText,
    required this.author,
    required this.creator,
    required this.producer,
    required this.recommendation,
  });

  final int pageCount;
  final int sizeBytes;
  final bool isEncrypted;
  final int imageCount;
  final int estimatedImageBytes;
  final bool hasSelectableText;
  final String author;
  final String creator;
  final String producer;
  final String recommendation;
}

class PdfTextResult {
  const PdfTextResult({
    required this.text,
    required this.pageCount,
    required this.charCount,
  });

  final String text;
  final int pageCount;
  final int charCount;
}

class PdfPageSpec {
  const PdfPageSpec({
    required this.pageIndex,
    this.rotation = 0,
  });

  final int pageIndex;
  final int rotation;

  Map<String, dynamic> toMap() => {
    'pageIndex': pageIndex,
    'rotation': rotation,
  };
}

class PdfOutputFileResult {
  const PdfOutputFileResult({
    required this.outputPath,
    required this.pageCount,
    required this.sizeBytes,
  });

  final String outputPath;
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

  Future<PdfAnalysisResult> analyzePdf(String inputPath);

  Future<PdfTextResult> extractText(String inputPath);

  Future<List<String>> renderThumbnails({
    required String inputPath,
    required String outputDir,
    int maxWidth = 300,
  });

  Future<PdfOutputFileResult> organizePages({
    required String inputPath,
    required String outputPath,
    required List<PdfPageSpec> pageSpecs,
  });

  Future<PdfOutputFileResult> imagesToPdf({
    required List<String> imagePaths,
    required String outputPath,
    String pageSizeMode = 'a4',
  });

  Future<List<String>> pdfToImages({
    required String inputPath,
    required String outputDir,
    required String baseName,
    double dpi = 150,
    bool stitchLongImage = false,
  });

  Future<PdfOutputFileResult> addWatermark({
    required String inputPath,
    required String outputPath,
    required String text,
    double opacity = 0.25,
    double angleDegrees = -35,
    double fontSize = 28,
    bool tiled = true,
    String colorHex = '#64748B',
  });

  Future<PdfOutputFileResult> addPageNumbers({
    required String inputPath,
    required String outputPath,
    String position = 'bottom_center',
    int startNumber = 1,
    String formatTemplate = '{n} / {total}',
  });

  Future<PdfOutputFileResult> stampSignature({
    required String inputPath,
    required String outputPath,
    required String signaturePngPath,
    required int pageIndex,
    required double xRatio,
    required double yRatio,
    required double widthRatio,
  });

  Future<PdfOutputFileResult> encryptPdf({
    required String inputPath,
    required String outputPath,
    required String userPassword,
    String ownerPassword = '',
    bool allowPrint = true,
    bool allowCopy = false,
  });

  Future<PdfOutputFileResult> decryptPdf({
    required String inputPath,
    required String outputPath,
    required String password,
  });

  Future<PdfOutputFileResult> stripMetadata({
    required String inputPath,
    required String outputPath,
  });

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
    : _channel =
          channel ??
          const MethodChannel('com.lmzhello.local_pdf_engine/methods');

  final MethodChannel _channel;

  PdfOutputFileResult _parseOutputFile(
    Map<String, dynamic>? result,
    String errMsg,
  ) {
    if (result == null) {
      throw PlatformException(code: 'NULL_RESULT', message: errMsg);
    }
    return PdfOutputFileResult(
      outputPath: result['outputPath'] as String,
      pageCount: (result['pageCount'] as num).toInt(),
      sizeBytes: (result['sizeBytes'] as num).toInt(),
    );
  }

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
  Future<PdfAnalysisResult> analyzePdf(String inputPath) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'analyzePdf',
      {'inputPath': inputPath},
    );
    if (result == null) {
      throw PlatformException(code: 'NULL_RESULT', message: '无法分析 PDF 体积构成');
    }
    return PdfAnalysisResult(
      pageCount: (result['pageCount'] as num).toInt(),
      sizeBytes: (result['sizeBytes'] as num).toInt(),
      isEncrypted: (result['isEncrypted'] as bool?) ?? false,
      imageCount: (result['imageCount'] as num).toInt(),
      estimatedImageBytes: (result['estimatedImageBytes'] as num).toInt(),
      hasSelectableText: (result['hasSelectableText'] as bool?) ?? false,
      author: (result['author'] as String?) ?? '',
      creator: (result['creator'] as String?) ?? '',
      producer: (result['producer'] as String?) ?? '',
      recommendation: (result['recommendation'] as String?) ?? '',
    );
  }

  @override
  Future<PdfTextResult> extractText(String inputPath) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'extractText',
      {'inputPath': inputPath},
    );
    if (result == null) {
      throw PlatformException(code: 'NULL_RESULT', message: '无法提取 PDF 文字');
    }
    return PdfTextResult(
      text: (result['text'] as String?) ?? '',
      pageCount: (result['pageCount'] as num).toInt(),
      charCount: (result['charCount'] as num).toInt(),
    );
  }

  @override
  Future<List<String>> renderThumbnails({
    required String inputPath,
    required String outputDir,
    int maxWidth = 300,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'renderThumbnails',
      {
        'inputPath': inputPath,
        'outputDir': outputDir,
        'maxWidth': maxWidth,
      },
    );
    if (result == null) return [];
    return (result['thumbnailPaths'] as List<dynamic>)
        .map((e) => e.toString())
        .toList();
  }

  @override
  Future<PdfOutputFileResult> organizePages({
    required String inputPath,
    required String outputPath,
    required List<PdfPageSpec> pageSpecs,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'organizePages',
      {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'pageSpecs': pageSpecs.map((e) => e.toMap()).toList(),
      },
    );
    return _parseOutputFile(result, '整理页面失败');
  }

  @override
  Future<PdfOutputFileResult> imagesToPdf({
    required List<String> imagePaths,
    required String outputPath,
    String pageSizeMode = 'a4',
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'imagesToPdf',
      {
        'imagePaths': imagePaths,
        'outputPath': outputPath,
        'pageSizeMode': pageSizeMode,
      },
    );
    return _parseOutputFile(result, '图片转 PDF 失败');
  }

  @override
  Future<List<String>> pdfToImages({
    required String inputPath,
    required String outputDir,
    required String baseName,
    double dpi = 150,
    bool stitchLongImage = false,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'pdfToImages',
      {
        'inputPath': inputPath,
        'outputDir': outputDir,
        'baseName': baseName,
        'dpi': dpi,
        'stitchLongImage': stitchLongImage,
      },
    );
    if (result == null) return [];
    return (result['outputPaths'] as List<dynamic>)
        .map((e) => e.toString())
        .toList();
  }

  @override
  Future<PdfOutputFileResult> addWatermark({
    required String inputPath,
    required String outputPath,
    required String text,
    double opacity = 0.25,
    double angleDegrees = -35,
    double fontSize = 28,
    bool tiled = true,
    String colorHex = '#64748B',
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'addWatermark',
      {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'text': text,
        'opacity': opacity,
        'angleDegrees': angleDegrees,
        'fontSize': fontSize,
        'tiled': tiled,
        'colorHex': colorHex,
      },
    );
    return _parseOutputFile(result, '添加水印失败');
  }

  @override
  Future<PdfOutputFileResult> addPageNumbers({
    required String inputPath,
    required String outputPath,
    String position = 'bottom_center',
    int startNumber = 1,
    String formatTemplate = '{n} / {total}',
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'addPageNumbers',
      {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'position': position,
        'startNumber': startNumber,
        'formatTemplate': formatTemplate,
      },
    );
    return _parseOutputFile(result, '添加页码失败');
  }

  @override
  Future<PdfOutputFileResult> stampSignature({
    required String inputPath,
    required String outputPath,
    required String signaturePngPath,
    required int pageIndex,
    required double xRatio,
    required double yRatio,
    required double widthRatio,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'stampSignature',
      {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'signaturePngPath': signaturePngPath,
        'pageIndex': pageIndex,
        'xRatio': xRatio,
        'yRatio': yRatio,
        'widthRatio': widthRatio,
      },
    );
    return _parseOutputFile(result, '电子签名盖章失败');
  }

  @override
  Future<PdfOutputFileResult> encryptPdf({
    required String inputPath,
    required String outputPath,
    required String userPassword,
    String ownerPassword = '',
    bool allowPrint = true,
    bool allowCopy = false,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'encryptPdf',
      {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'userPassword': userPassword,
        'ownerPassword': ownerPassword,
        'allowPrint': allowPrint,
        'allowCopy': allowCopy,
      },
    );
    return _parseOutputFile(result, 'PDF 加密失败');
  }

  @override
  Future<PdfOutputFileResult> decryptPdf({
    required String inputPath,
    required String outputPath,
    required String password,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'decryptPdf',
      {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'password': password,
      },
    );
    return _parseOutputFile(result, 'PDF 解密失败');
  }

  @override
  Future<PdfOutputFileResult> stripMetadata({
    required String inputPath,
    required String outputPath,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'stripMetadata',
      {
        'inputPath': inputPath,
        'outputPath': outputPath,
      },
    );
    return _parseOutputFile(result, '清理元数据失败');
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
