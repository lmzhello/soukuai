import 'dart:io';

import 'package:cloud_pdf_pilot/main.dart';
import 'package:cloud_pdf_pilot/models/automation_rule.dart';
import 'package:cloud_pdf_pilot/models/drive_account.dart';
import 'package:cloud_pdf_pilot/models/remote_file.dart';
import 'package:cloud_pdf_pilot/services/automation_scheduler.dart';
import 'package:cloud_pdf_pilot/services/cache_manager.dart';
import 'package:cloud_pdf_pilot/services/cloud_drive_client.dart';
import 'package:cloud_pdf_pilot/services/pdf_task_executor.dart';
import 'package:cloud_pdf_pilot/services/storage_service.dart';
import 'package:cloud_pdf_pilot/services/webdav_service.dart';
import 'package:cloud_pdf_pilot/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDriveClient implements CloudDriveClient {
  final Map<String, List<int>> uploaded = {};

  @override
  Future<void> testConnection(
    DriveAccount account,
    DriveSecret secret, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async {}

  @override
  Future<List<RemoteFile>> listDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remotePath, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async => [];

  @override
  Future<void> downloadToFile({
    required DriveAccount account,
    required DriveSecret secret,
    required RemoteFile file,
    required String localPath,
    DriveTransferProgress? onProgress,
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    await File(localPath).writeAsBytes(List.filled(2048, 65));
  }

  @override
  Future<void> uploadFromFile({
    required DriveAccount account,
    required DriveSecret secret,
    required String localPath,
    required String remotePath,
    String? overwriteRemoteId,
    DriveTransferProgress? onProgress,
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    uploaded[remotePath] = await File(localPath).readAsBytes();
  }

  @override
  Future<void> ensureDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remoteDirPath, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async {}
}

class _FakePdfEngine implements PdfEngineApi {
  Future<PdfOutputFileResult> _writeStub(String outputPath) async {
    await File(outputPath).writeAsBytes(List.filled(512, 66));
    return PdfOutputFileResult(
      outputPath: outputPath,
      pageCount: 3,
      sizeBytes: 512,
    );
  }

  @override
  Future<PdfAnalysisResult> analyzePdf(String inputPath) async {
    return const PdfAnalysisResult(
      pageCount: 3,
      sizeBytes: 2048,
      isEncrypted: false,
      imageCount: 2,
      estimatedImageBytes: 1500,
      hasSelectableText: true,
      author: 'tester',
      creator: 'test',
      producer: 'test',
      recommendation: 'ok',
    );
  }

  @override
  Future<PdfTextResult> extractText(String inputPath) async {
    return const PdfTextResult(text: 'Hello PDF', pageCount: 3, charCount: 9);
  }

  @override
  Future<List<String>> renderThumbnails({
    required String inputPath,
    required String outputDir,
    int maxWidth = 300,
  }) async => [];

  @override
  Future<PdfOutputFileResult> organizePages({
    required String inputPath,
    required String outputPath,
    required List<PdfPageSpec> pageSpecs,
  }) => _writeStub(outputPath);

  @override
  Future<PdfOutputFileResult> imagesToPdf({
    required List<String> imagePaths,
    required String outputPath,
    String pageSizeMode = 'a4',
  }) => _writeStub(outputPath);

  @override
  Future<List<String>> pdfToImages({
    required String inputPath,
    required String outputDir,
    required String baseName,
    double dpi = 150,
    bool stitchLongImage = false,
  }) async => [];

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
  }) => _writeStub(outputPath);

  @override
  Future<PdfOutputFileResult> addPageNumbers({
    required String inputPath,
    required String outputPath,
    String position = 'bottom_center',
    int startNumber = 1,
    String formatTemplate = '{n} / {total}',
  }) => _writeStub(outputPath);

  @override
  Future<PdfOutputFileResult> stampSignature({
    required String inputPath,
    required String outputPath,
    required String signaturePngPath,
    required int pageIndex,
    required double xRatio,
    required double yRatio,
    required double widthRatio,
  }) => _writeStub(outputPath);

  @override
  Future<PdfOutputFileResult> encryptPdf({
    required String inputPath,
    required String outputPath,
    required String userPassword,
    String ownerPassword = '',
    bool allowPrint = true,
    bool allowCopy = false,
  }) => _writeStub(outputPath);

  @override
  Future<PdfOutputFileResult> decryptPdf({
    required String inputPath,
    required String outputPath,
    required String password,
  }) => _writeStub(outputPath);

  @override
  Future<PdfOutputFileResult> stripMetadata({
    required String inputPath,
    required String outputPath,
  }) => _writeStub(outputPath);

  @override
  Future<PdfCompressResult> compressPdf({
    required String inputPath,
    required String outputPath,
    required PdfCompressionPreset preset,
  }) async {
    final originalBytes = await File(inputPath).length();
    await File(outputPath).writeAsBytes(List.filled(512, 66));
    return PdfCompressResult(
      outputPath: outputPath,
      originalBytes: originalBytes,
      compressedBytes: 512,
      pageCount: 3,
      keptOriginal: false,
    );
  }

  @override
  Future<PdfInfoResult> getPdfInfo(String inputPath) async {
    return const PdfInfoResult(pageCount: 3, sizeBytes: 2048);
  }

  @override
  Future<PdfMergeResult> mergePdfs({
    required List<String> inputPaths,
    required String outputPath,
  }) async {
    await File(outputPath).writeAsBytes(List.filled(1024, 67));
    return PdfMergeResult(
      outputPath: outputPath,
      totalPages: 6,
      sizeBytes: 1024,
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
    await Directory(outputDir).create(recursive: true);
    final p1 = '$outputDir/${baseName}_p1.pdf';
    await File(p1).writeAsBytes(List.filled(256, 68));
    return PdfSplitResult(outputPaths: [p1], totalPages: 3);
  }
}

void main() {
  test('DriveSecret encodes/decodes OAuth tokens and legacy plain passwords', () {
    final secret = DriveSecret(
      oauthClientId: 'cid-123',
      oauthClientSecret: 'sec-456',
      accessToken: 'ya29.abc',
      refreshToken: '1//xyz',
      tokenExpiry: DateTime.now().add(const Duration(hours: 1)),
    );
    final decoded = DriveSecret.decode(secret.encode());
    expect(decoded.oauthClientId, 'cid-123');
    expect(decoded.refreshToken, '1//xyz');
    expect(decoded.isAccessTokenValid, isTrue);

    final legacy = DriveSecret.decode('my-old-webdav-password');
    expect(legacy.password, 'my-old-webdav-password');
  });

  test('WebDavService parses OpenList/AList PROPFIND XML with Chinese paths', () {
    const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/dav/%E7%99%BE%E5%BA%A6%E7%BD%91%E7%9B%98/</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype><D:collection/></D:resourcetype>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/%E7%99%BE%E5%BA%A6%E7%BD%91%E7%9B%98/%E5%90%88%E5%90%8C/</D:href>
    <D:propstat>
      <D:prop>
        <D:displayname>合同</D:displayname>
        <D:resourcetype><D:collection/></D:resourcetype>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/dav/%E7%99%BE%E5%BA%A6%E7%BD%91%E7%9B%98/%E6%8A%A5%E5%91%8A2026.pdf</D:href>
    <D:propstat>
      <D:prop>
        <D:displayname>报告2026.pdf</D:displayname>
        <D:getcontentlength>1048576</D:getcontentlength>
        <D:getcontenttype>application/pdf</D:getcontenttype>
      </D:prop>
      <D:status>HTTP/1.1 200 OK</D:status>
    </D:propstat>
  </D:response>
</D:multistatus>''';

    final items = WebDavService.parsePropfindXml(
      xmlBody: xml,
      baseUrl: 'http://192.168.1.5:5244/dav',
      requestedDirPath: '/百度网盘',
    );

    expect(items.length, 2);
    expect(items[0].isDirectory, isTrue);
    expect(items[0].name, '合同');
    expect(items[0].path, '/百度网盘/合同');
    expect(items[1].isPdf, isTrue);
    expect(items[1].name, '报告2026.pdf');
    expect(items[1].sizeBytes, 1048576);
  });

  test('PdfTaskExecutor cleans temp cache completely after compress & upload', () async {
    SharedPreferences.setMockInitialValues({});
    final tempRoot = await Directory.systemTemp.createTemp('cloud_pdf_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final fakeClient = _FakeDriveClient();
    final cacheManager = CacheManager(overrideRootDir: tempRoot);
    final storage = StorageService();
    final executor = PdfTaskExecutor(
      driveClient: fakeClient,
      pdfEngine: _FakePdfEngine(),
      cacheManager: cacheManager,
      storage: storage,
    );

    const account = DriveAccount(
      id: 'acc1',
      name: 'Google Drive',
      baseUrl: 'https://www.googleapis.com/drive/v3',
      username: 'user@gmail.com',
      provider: DriveProviderPreset.googleDrive,
    );

    final result = await executor.compressFiles(
      account: account,
      secret: const DriveSecret(accessToken: 'ya29.test'),
      files: const [
        RemoteFile(
          name: 'scan.pdf',
          path: '/docs/scan.pdf',
          remoteId: 'file_123',
          isDirectory: false,
          sizeBytes: 2048,
        ),
      ],
      preset: PdfCompressionPreset.balanced,
      overwriteOriginal: false,
      targetDir: '/docs/out',
      suffix: '_min',
    );

    expect(result.inputBytes, 2048);
    expect(result.outputBytes, 512);
    expect(fakeClient.uploaded.containsKey('/docs/out/scan_min.pdf'), isTrue);
    expect(await cacheManager.getTotalCacheBytes(), 0);
  });

  testWidgets('CloudPdfPilotApp renders v2.0 Quick PDF toolbox by default', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final tempRoot = Directory.systemTemp.createTempSync('cloud_pdf_ui_');
    addTearDown(() {
      if (tempRoot.existsSync()) {
        tempRoot.deleteSync(recursive: true);
      }
    });

    final state = AppState(
      cacheManager: CacheManager(overrideRootDir: tempRoot),
      pdfEngine: _FakePdfEngine(),
      scheduler: _NoopScheduler(),
    );
    await tester.runAsync(() => state.init());

    await tester.pumpWidget(CloudPdfPilotApp(appState: state));
    expect(find.text('快捷 PDF 处理'), findsOneWidget);
    expect(find.text('选 PDF'), findsOneWidget);
    expect(find.text('图片转 PDF'), findsOneWidget);
  });
}

class _NoopScheduler extends AutomationScheduler {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> scheduleRule(AutomationRule rule) async {}

  @override
  Future<void> cancelRule(String ruleId) async {}

  @override
  Future<void> syncAllRules(List<AutomationRule> rules) async {}
}
