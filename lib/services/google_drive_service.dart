import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/drive_account.dart';
import '../models/remote_file.dart';
import '../utils/formatters.dart';
import 'cloud_drive_client.dart';
import 'google_oauth_service.dart';

class GoogleDriveException implements Exception {
  GoogleDriveException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode != null ? '[$statusCode] $message' : message;
}

class GoogleDriveService implements CloudDriveClient {
  GoogleDriveService({
    Dio? dio,
    GoogleOAuthService? oauthService,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 20),
               receiveTimeout: const Duration(minutes: 5),
               sendTimeout: const Duration(minutes: 5),
               validateStatus: (status) => status != null && status < 600,
             ),
           ),
       _oauth = oauthService ?? GoogleOAuthService();

  static const _driveFilesApi = 'https://www.googleapis.com/drive/v3/files';
  static const _driveUploadApi =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const _folderMime = 'application/vnd.google-apps.folder';

  final Dio _dio;
  final GoogleOAuthService _oauth;
  final Map<String, String> _folderIdCache = {};

  Future<DriveSecret> _ensureValidSecret(
    DriveSecret secret,
    SecretUpdatedCallback? onSecretUpdated,
  ) async {
    if (secret.isAccessTokenValid) {
      return secret;
    }
    if (secret.refreshToken.isNotEmpty) {
      final refreshed = await _oauth.refreshAccessToken(secret);
      await onSecretUpdated?.call(refreshed);
      return refreshed;
    }
    if (secret.accessToken.isNotEmpty) {
      return secret;
    }
    throw GoogleDriveException('Google Drive 尚未授权，请先登录 Google 账号');
  }

  Map<String, String> _authHeaders(DriveSecret secret) => {
    'Authorization': 'Bearer ${secret.accessToken}',
  };

  @override
  Future<void> testConnection(
    DriveAccount account,
    DriveSecret secret, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    final valid = await _ensureValidSecret(secret, onSecretUpdated);
    final resp = await _dio.get<Map<String, dynamic>>(
      'https://www.googleapis.com/drive/v3/about',
      queryParameters: {'fields': 'user(emailAddress,displayName)'},
      options: Options(headers: _authHeaders(valid)),
    );
    _assertSuccess(resp, '验证 Google Drive 连接失败');
  }

  @override
  Future<List<RemoteFile>> listDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remotePath, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    final valid = await _ensureValidSecret(secret, onSecretUpdated);
    final normDir = normalizeRemotePath(remotePath);
    final folderId = await _resolveFolderId(
      account.id,
      valid,
      normDir,
      createIfMissing: false,
    );
    if (folderId == null) {
      throw GoogleDriveException('Google Drive 目录不存在: $normDir', statusCode: 404);
    }

    final items = <RemoteFile>[];
    String? pageToken;

    do {
      final resp = await _dio.get<Map<String, dynamic>>(
        _driveFilesApi,
        queryParameters: {
          'q': "'$folderId' in parents and trashed = false",
          'fields':
              'nextPageToken,files(id,name,mimeType,size,modifiedTime,md5Checksum)',
          'pageSize': 200,
          'orderBy': 'folder,name',
          'pageToken': ?pageToken,
        },
        options: Options(headers: _authHeaders(valid)),
      );
      _assertSuccess(resp, '读取 Google Drive 目录失败');

      final data = resp.data ?? {};
      final files = (data['files'] as List<dynamic>?) ?? [];
      for (final raw in files) {
        final f = raw as Map<String, dynamic>;
        final id = f['id'] as String;
        final name = (f['name'] as String?) ?? 'untitled';
        final mime = (f['mimeType'] as String?) ?? '';
        final isDir = mime == _folderMime;
        final itemPath = joinRemotePath(normDir, name);

        if (isDir) {
          _folderIdCache['${account.id}:$itemPath'] = id;
        }

        items.add(
          RemoteFile(
            name: name,
            path: itemPath,
            isDirectory: isDir,
            remoteId: id,
            sizeBytes: int.tryParse((f['size'] ?? '').toString()) ?? 0,
            modifiedAt: f['modifiedTime'] != null
                ? DateTime.tryParse(f['modifiedTime'] as String)
                : null,
            etag: f['md5Checksum'] as String?,
            mimeType: mime,
          ),
        );
      }

      pageToken = data['nextPageToken'] as String?;
    } while (pageToken != null && pageToken.isNotEmpty);

    items.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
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
    final valid = await _ensureValidSecret(secret, onSecretUpdated);
    final fileId =
        file.remoteId ?? await _findFileIdByPath(account.id, valid, file.path);
    if (fileId == null) {
      throw GoogleDriveException('找不到云端文件: ${file.path}', statusCode: 404);
    }

    final resp = await _dio.download(
      '$_driveFilesApi/$fileId',
      localPath,
      queryParameters: {'alt': 'media'},
      onReceiveProgress: onProgress,
      options: Options(headers: _authHeaders(valid)),
    );
    final status = resp.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw GoogleDriveException('下载 Google Drive 文件失败', statusCode: status);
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
    final valid = await _ensureValidSecret(secret, onSecretUpdated);
    final localFile = File(localPath);
    if (!await localFile.exists()) {
      throw GoogleDriveException('本地临时文件不存在: $localPath');
    }

    final normPath = normalizeRemotePath(remotePath);
    final parentDir = parentRemoteDir(normPath);
    final fileName = normPath.split('/').last;

    final targetId =
        overwriteRemoteId ??
        await _findFileIdByPath(account.id, valid, normPath);

    if (targetId != null) {
      final length = await localFile.length();
      final resp = await _dio.patch<dynamic>(
        '$_driveUploadApi/$targetId',
        queryParameters: {'uploadType': 'media'},
        data: localFile.openRead(),
        onSendProgress: onProgress,
        options: Options(
          headers: {
            ..._authHeaders(valid),
            Headers.contentTypeHeader: 'application/pdf',
            Headers.contentLengthHeader: length,
          },
        ),
      );
      _assertSuccess(resp, '覆盖更新 Google Drive 文件失败');
      return;
    }

    final parentId = await _resolveFolderId(
      account.id,
      valid,
      parentDir,
      createIfMissing: true,
    );
    if (parentId == null) {
      throw GoogleDriveException('无法定位或创建目标目录: $parentDir');
    }

    const boundary = 'cloud_pdf_pilot_multipart_boundary_v1';
    final metaJson = jsonEncode({
      'name': fileName,
      'parents': [parentId],
    });
    final fileBytes = await localFile.readAsBytes();

    final bodyBuilder = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'))
      ..add(utf8.encode(metaJson))
      ..add(utf8.encode('\r\n--$boundary\r\n'))
      ..add(utf8.encode('Content-Type: application/pdf\r\n\r\n'))
      ..add(fileBytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final payload = bodyBuilder.takeBytes();
    final resp = await _dio.post<dynamic>(
      _driveUploadApi,
      queryParameters: {'uploadType': 'multipart'},
      data: Stream.fromIterable([payload]),
      onSendProgress: onProgress,
      options: Options(
        headers: {
          ..._authHeaders(valid),
          Headers.contentTypeHeader: 'multipart/related; boundary=$boundary',
          Headers.contentLengthHeader: payload.length,
        },
      ),
    );
    _assertSuccess(resp, '上传到 Google Drive 失败');
  }

  @override
  Future<void> ensureDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remoteDirPath, {
    SecretUpdatedCallback? onSecretUpdated,
  }) async {
    final valid = await _ensureValidSecret(secret, onSecretUpdated);
    await _resolveFolderId(
      account.id,
      valid,
      normalizeRemotePath(remoteDirPath),
      createIfMissing: true,
    );
  }

  Future<String?> _resolveFolderId(
    String accountId,
    DriveSecret secret,
    String normDirPath, {
    required bool createIfMissing,
  }) async {
    if (normDirPath == '/') return 'root';
    final cacheKey = '$accountId:$normDirPath';
    if (_folderIdCache.containsKey(cacheKey)) {
      return _folderIdCache[cacheKey];
    }

    final segments = normDirPath.split('/').where((s) => s.isNotEmpty).toList();
    String currentParentId = 'root';
    String currentPath = '';

    for (final seg in segments) {
      currentPath = '$currentPath/$seg';
      final segKey = '$accountId:$currentPath';
      if (_folderIdCache.containsKey(segKey)) {
        currentParentId = _folderIdCache[segKey]!;
        continue;
      }

      final escapedName = _escapeDriveQuery(seg);
      final resp = await _dio.get<Map<String, dynamic>>(
        _driveFilesApi,
        queryParameters: {
          'q':
              "name = '$escapedName' and '$currentParentId' in parents and mimeType = '$_folderMime' and trashed = false",
          'fields': 'files(id)',
          'pageSize': 1,
        },
        options: Options(headers: _authHeaders(secret)),
      );
      _assertSuccess(resp, '查找 Google Drive 目录失败');

      final files = (resp.data?['files'] as List<dynamic>?) ?? [];
      if (files.isNotEmpty) {
        currentParentId = (files.first as Map<String, dynamic>)['id'] as String;
      } else if (createIfMissing) {
        final createResp = await _dio.post<Map<String, dynamic>>(
          _driveFilesApi,
          data: {
            'name': seg,
            'mimeType': _folderMime,
            'parents': [currentParentId],
          },
          options: Options(headers: _authHeaders(secret)),
        );
        _assertSuccess(createResp, '创建 Google Drive 目录失败: $seg');
        currentParentId = createResp.data!['id'] as String;
      } else {
        return null;
      }
      _folderIdCache[segKey] = currentParentId;
    }

    return currentParentId;
  }

  Future<String?> _findFileIdByPath(
    String accountId,
    DriveSecret secret,
    String remotePath,
  ) async {
    final normPath = normalizeRemotePath(remotePath);
    if (normPath == '/') return 'root';
    final parentDir = parentRemoteDir(normPath);
    final fileName = normPath.split('/').last;
    final parentId = await _resolveFolderId(
      accountId,
      secret,
      parentDir,
      createIfMissing: false,
    );
    if (parentId == null) return null;

    final escapedName = _escapeDriveQuery(fileName);
    final resp = await _dio.get<Map<String, dynamic>>(
      _driveFilesApi,
      queryParameters: {
        'q':
            "name = '$escapedName' and '$parentId' in parents and trashed = false",
        'fields': 'files(id)',
        'pageSize': 1,
      },
      options: Options(headers: _authHeaders(secret)),
    );
    _assertSuccess(resp, '查询 Google Drive 文件失败');
    final files = (resp.data?['files'] as List<dynamic>?) ?? [];
    if (files.isEmpty) return null;
    return (files.first as Map<String, dynamic>)['id'] as String;
  }

  String _escapeDriveQuery(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  void _assertSuccess(Response<dynamic> resp, String fallbackMsg) {
    final status = resp.statusCode ?? 0;
    if (status >= 200 && status < 300) return;
    String detail = fallbackMsg;
    final data = resp.data;
    if (data is Map<String, dynamic>) {
      final err = data['error'];
      if (err is Map<String, dynamic> && err['message'] != null) {
        detail = '$fallbackMsg: ${err['message']}';
      }
    }
    throw GoogleDriveException(detail, statusCode: status);
  }
}
