import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

import '../models/drive_account.dart';
import '../models/remote_file.dart';
import '../utils/formatters.dart';
import 'cloud_drive_client.dart';

typedef TransferProgressCallback = void Function(int sentOrReceived, int total);

class WebDavException implements Exception {
  WebDavException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode != null ? '[$statusCode] $message' : message;
}

class WebDavService implements CloudDriveClient {
  WebDavService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(minutes: 5),
              sendTimeout: const Duration(minutes: 5),
              validateStatus: (status) => status != null && status < 500,
            ),
          );

  final Dio _dio;

  Map<String, String> _authHeaders(DriveAccount account, String password) {
    final headers = <String, String>{};
    if (account.username.isNotEmpty || password.isNotEmpty) {
      final token = base64Encode(utf8.encode('${account.username}:$password'));
      headers['Authorization'] = 'Basic $token';
    }
    return headers;
  }

  String _cleanBaseUrl(String raw) {
    var url = raw.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  String buildUrl(
    DriveAccount account,
    String remotePath, {
    bool trailingSlash = false,
  }) {
    final base = _cleanBaseUrl(account.baseUrl);
    final norm = normalizeRemotePath(remotePath);
    if (norm == '/') {
      return trailingSlash ? '$base/' : base;
    }
    final encoded = norm
        .split('/')
        .where((s) => s.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    return trailingSlash ? '$base/$encoded/' : '$base/$encoded';
  }

  @override
  Future<void> testConnection(
    DriveAccount account,
    DriveSecret secret, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    await listDirectory(account, secret, account.rootPath);
  }

  @override
  Future<List<RemoteFile>> listDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remotePath, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    final password = secret.password;
    final normDir = normalizeRemotePath(remotePath);
    final url = buildUrl(account, normDir, trailingSlash: true);
    const propfindBody = '''<?xml version="1.0" encoding="utf-8" ?>
<D:propfind xmlns:D="DAV:">
  <D:prop>
    <D:displayname/>
    <D:getcontentlength/>
    <D:getlastmodified/>
    <D:getetag/>
    <D:getcontenttype/>
    <D:resourcetype/>
  </D:prop>
</D:propfind>''';

    final Response<String> response;
    try {
      response = await _dio.request<String>(
        url,
        data: propfindBody,
        options: Options(
          method: 'PROPFIND',
          responseType: ResponseType.plain,
          headers: {
            ..._authHeaders(account, password),
            'Depth': '1',
            'Content-Type': 'application/xml; charset=utf-8',
          },
        ),
      );
    } on DioException catch (e) {
      throw WebDavException('连接网盘失败: ${e.message ?? e.type.name}');
    }

    final status = response.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw WebDavException('认证失败，请检查用户名或密码/应用密码', statusCode: status);
    }
    if (status == 404) {
      throw WebDavException('目录不存在: $normDir', statusCode: status);
    }
    if (status < 200 || status >= 300) {
      throw WebDavException('WebDAV PROPFIND 失败', statusCode: status);
    }

    final body = response.data ?? '';
    return parsePropfindXml(
      xmlBody: body,
      baseUrl: account.baseUrl,
      requestedDirPath: normDir,
    );
  }

  @override
  Future<void> downloadToFile({
    required DriveAccount account,
    required DriveSecret secret,
    required RemoteFile file,
    required String localPath,
    DriveTransferProgress? onProgress,
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    final url = buildUrl(account, file.path);
    try {
      final response = await _dio.download(
        url,
        localPath,
        onReceiveProgress: onProgress,
        options: Options(
          headers: _authHeaders(account, secret.password),
          followRedirects: true,
        ),
      );
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        throw WebDavException('拉取云端文件失败: ${file.path}', statusCode: status);
      }
    } on DioException catch (e) {
      throw WebDavException('拉取云端文件出错: ${e.message ?? e.type.name}');
    }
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
    final file = File(localPath);
    if (!await file.exists()) {
      throw WebDavException('本地临时文件不存在: $localPath');
    }
    final length = await file.length();
    final url = buildUrl(account, remotePath);

    try {
      final response = await _dio.put<dynamic>(
        url,
        data: file.openRead(),
        onSendProgress: onProgress,
        options: Options(
          headers: {
            ..._authHeaders(account, secret.password),
            Headers.contentLengthHeader: length,
            Headers.contentTypeHeader: 'application/pdf',
          },
        ),
      );
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        throw WebDavException('回传云端失败: $remotePath', statusCode: status);
      }
    } on DioException catch (e) {
      throw WebDavException('回传云端出错: ${e.message ?? e.type.name}');
    }
  }

  @override
  Future<void> ensureDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remoteDirPath, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    final norm = normalizeRemotePath(remoteDirPath);
    if (norm == '/') return;

    final segments = norm.split('/').where((s) => s.isNotEmpty).toList();
    String current = '';
    for (final seg in segments) {
      current = '$current/$seg';
      final url = buildUrl(account, current, trailingSlash: true);
      try {
        final resp = await _dio.request<dynamic>(
          url,
          options: Options(
            method: 'MKCOL',
            headers: _authHeaders(account, secret.password),
          ),
        );
        final status = resp.statusCode ?? 0;
        if (status == 401 || status == 403) {
          throw WebDavException('没有创建目录的权限: $current', statusCode: status);
        }
      } on DioException catch (e) {
        throw WebDavException('创建目录失败: ${e.message ?? e.type.name}');
      }
    }
  }

  static List<RemoteFile> parsePropfindXml({
    required String xmlBody,
    required String baseUrl,
    required String requestedDirPath,
  }) {
    if (xmlBody.trim().isEmpty) return [];
    final doc = XmlDocument.parse(xmlBody);
    final baseUri = Uri.parse(baseUrl.trim());
    var basePath = baseUri.path;
    if (basePath.endsWith('/') && basePath.length > 1) {
      basePath = basePath.substring(0, basePath.length - 1);
    }
    final normRequested = normalizeRemotePath(requestedDirPath);

    final items = <RemoteFile>[];
    final responses = doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local.toLowerCase() == 'response');

    for (final resp in responses) {
      final hrefEl = _firstChildByLocalName(resp, 'href');
      if (hrefEl == null) continue;
      final rawHref = hrefEl.innerText.trim();
      if (rawHref.isEmpty) continue;

      String hrefPath = rawHref;
      if (rawHref.startsWith('http://') || rawHref.startsWith('https://')) {
        hrefPath = Uri.parse(rawHref).path;
      }

      String decodedPath;
      try {
        decodedPath = Uri.decodeFull(hrefPath);
      } catch (_) {
        decodedPath = hrefPath;
      }

      if (basePath.isNotEmpty &&
          basePath != '/' &&
          decodedPath.startsWith(basePath)) {
        decodedPath = decodedPath.substring(basePath.length);
      }

      final normalizedItemPath = normalizeRemotePath(decodedPath);
      if (normalizedItemPath == normRequested) {
        continue;
      }

      final propEl = _findPropElement(resp);
      final resTypeEl = propEl != null
          ? _firstChildByLocalName(propEl, 'resourcetype')
          : null;
      final hasCollection =
          resTypeEl != null &&
          resTypeEl.descendants
              .whereType<XmlElement>()
              .any((e) => e.name.local.toLowerCase() == 'collection');

      final sizeText = propEl != null
          ? _firstChildByLocalName(propEl, 'getcontentlength')?.innerText.trim()
          : null;
      final sizeBytes = int.tryParse(sizeText ?? '') ?? 0;

      final isDirectory = hasCollection || (rawHref.endsWith('/') && sizeBytes == 0);

      final displayName = propEl != null
          ? _firstChildByLocalName(propEl, 'displayname')?.innerText.trim()
          : null;
      final fallbackName = normalizedItemPath.split('/').last;
      final name = (displayName != null && displayName.isNotEmpty)
          ? displayName
          : fallbackName;

      final lastModText = propEl != null
          ? _firstChildByLocalName(propEl, 'getlastmodified')?.innerText.trim()
          : null;
      DateTime? modifiedAt;
      if (lastModText != null && lastModText.isNotEmpty) {
        modifiedAt = DateTime.tryParse(lastModText);
        if (modifiedAt == null) {
          try {
            modifiedAt = HttpDate.parse(lastModText);
          } catch (_) {}
        }
      }

      final etag = propEl != null
          ? _firstChildByLocalName(propEl, 'getetag')?.innerText.trim()
          : null;
      final mimeType = propEl != null
          ? _firstChildByLocalName(propEl, 'getcontenttype')?.innerText.trim()
          : null;

      items.add(
        RemoteFile(
          name: name,
          path: normalizedItemPath,
          isDirectory: isDirectory,
          sizeBytes: sizeBytes,
          modifiedAt: modifiedAt,
          etag: etag,
          mimeType: mimeType,
        ),
      );
    }

    items.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  static XmlElement? _firstChildByLocalName(XmlElement parent, String local) {
    final target = local.toLowerCase();
    for (final child in parent.childElements) {
      if (child.name.local.toLowerCase() == target) {
        return child;
      }
    }
    return null;
  }

  static XmlElement? _findPropElement(XmlElement responseEl) {
    for (final propstat in responseEl.childElements) {
      if (propstat.name.local.toLowerCase() != 'propstat') continue;
      final statusEl = _firstChildByLocalName(propstat, 'status');
      final statusText = statusEl?.innerText ?? '200';
      if (statusText.contains('200')) {
        final prop = _firstChildByLocalName(propstat, 'prop');
        if (prop != null) return prop;
      }
    }
    for (final el in responseEl.descendants.whereType<XmlElement>()) {
      if (el.name.local.toLowerCase() == 'prop') return el;
    }
    return null;
  }
}
