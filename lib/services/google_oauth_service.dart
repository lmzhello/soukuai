import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/drive_account.dart';

class GoogleAuthResult {
  const GoogleAuthResult({
    required this.secret,
    required this.email,
  });

  final DriveSecret secret;
  final String email;
}

class GoogleOAuthException implements Exception {
  GoogleOAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

class GoogleOAuthService {
  GoogleOAuthService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 30),
              validateStatus: (s) => s != null && s < 600,
            ),
          );

  static const _authEndpoint = 'https://accounts.google.com/o/oauth2/v2/auth';
  static const _tokenEndpoint = 'https://oauth2.googleapis.com/token';
  static const _userInfoEndpoint =
      'https://www.googleapis.com/oauth2/v2/userinfo';
  static const _scopes =
      'https://www.googleapis.com/auth/drive https://www.googleapis.com/auth/userinfo.email';

  final Dio _dio;

  Future<GoogleAuthResult> authorizeViaBrowser({
    required String clientId,
    String clientSecret = '',
  }) async {
    final cleanClientId = clientId.trim();
    final cleanSecret = clientSecret.trim();
    if (cleanClientId.isEmpty) {
      throw GoogleOAuthException('请先填写 Google OAuth Client ID（桌面应用类型）');
    }

    final verifier = _generateCodeVerifier();
    final challenge = _codeChallengeS256(verifier);
    final state = _generateRandomUrlSafe(24);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';

    try {
      final authUri = Uri.parse(_authEndpoint).replace(
        queryParameters: {
          'client_id': cleanClientId,
          'redirect_uri': redirectUri,
          'response_type': 'code',
          'scope': _scopes,
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
          'access_type': 'offline',
          'prompt': 'consent',
          'state': state,
        },
      );

      final launched = await launchUrl(
        authUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw GoogleOAuthException('无法打开系统浏览器，请检查浏览器设置');
      }

      final code = await _waitForAuthCode(server, expectedState: state);

      final tokenPayload = <String, dynamic>{
        'client_id': cleanClientId,
        'code': code,
        'code_verifier': verifier,
        'grant_type': 'authorization_code',
        'redirect_uri': redirectUri,
      };
      if (cleanSecret.isNotEmpty) {
        tokenPayload['client_secret'] = cleanSecret;
      }

      final tokenResp = await _dio.post<Map<String, dynamic>>(
        _tokenEndpoint,
        data: tokenPayload,
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );

      final data = tokenResp.data ?? {};
      if ((tokenResp.statusCode ?? 0) >= 400 || data['access_token'] == null) {
        final errDesc =
            data['error_description'] ?? data['error'] ?? '换取访问令牌失败';
        throw GoogleOAuthException('Google 授权失败：$errDesc');
      }

      final accessToken = data['access_token'] as String;
      final refreshToken = (data['refresh_token'] as String?) ?? '';
      final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
      final expiry = DateTime.now().add(Duration(seconds: expiresIn));

      String email = '';
      try {
        final userResp = await _dio.get<Map<String, dynamic>>(
          _userInfoEndpoint,
          options: Options(
            headers: {'Authorization': 'Bearer $accessToken'},
          ),
        );
        email = (userResp.data?['email'] as String?) ?? '';
      } catch (_) {}

      return GoogleAuthResult(
        email: email,
        secret: DriveSecret(
          oauthClientId: cleanClientId,
          oauthClientSecret: cleanSecret,
          accessToken: accessToken,
          refreshToken: refreshToken,
          tokenExpiry: expiry,
        ),
      );
    } finally {
      await server.close(force: true);
    }
  }

  Future<DriveSecret> refreshAccessToken(DriveSecret current) async {
    if (current.refreshToken.isEmpty || current.oauthClientId.isEmpty) {
      throw GoogleOAuthException('登录令牌已过期，请在网盘设置中重新授权 Google 账号');
    }
    final payload = <String, dynamic>{
      'client_id': current.oauthClientId,
      'refresh_token': current.refreshToken,
      'grant_type': 'refresh_token',
    };
    if (current.oauthClientSecret.isNotEmpty) {
      payload['client_secret'] = current.oauthClientSecret;
    }

    final resp = await _dio.post<Map<String, dynamic>>(
      _tokenEndpoint,
      data: payload,
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final data = resp.data ?? {};
    if ((resp.statusCode ?? 0) >= 400 || data['access_token'] == null) {
      final errDesc = data['error_description'] ?? data['error'] ?? '刷新令牌失败';
      throw GoogleOAuthException('Google 令牌刷新失败：$errDesc');
    }

    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    return current.copyWith(
      accessToken: data['access_token'] as String,
      tokenExpiry: DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }

  Future<String> _waitForAuthCode(
    HttpServer server, {
    required String expectedState,
  }) async {
    final completer = Completer<String>();

    late StreamSubscription<HttpRequest> sub;
    sub = server.listen((request) async {
      if (request.uri.path != '/callback') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final params = request.uri.queryParameters;
      final error = params['error'];
      final returnedState = params['state'];
      final code = params['code'];

      request.response.headers.contentType = ContentType.html;
      if (error != null) {
        request.response.write(
          _resultHtml('授权已取消', '错误信息：$error，你可以关闭此页面并返回 CloudPDF Pilot。'),
        );
        await request.response.close();
        if (!completer.isCompleted) {
          completer.completeError(GoogleOAuthException('用户取消或拒绝授权: $error'));
        }
      } else if (returnedState != expectedState || code == null || code.isEmpty) {
        request.response.write(
          _resultHtml('授权校验失败', '状态校验不匹配，请返回 App 重试。'),
        );
        await request.response.close();
        if (!completer.isCompleted) {
          completer.completeError(GoogleOAuthException('OAuth 回调校验失败'));
        }
      } else {
        request.response.write(
          _resultHtml('Google Drive 授权成功', '已完成授权，请切换回 CloudPDF Pilot 继续操作。'),
        );
        await request.response.close();
        if (!completer.isCompleted) {
          completer.complete(code);
        }
      }
      await sub.cancel();
    });

    return completer.future.timeout(
      const Duration(minutes: 5),
      onTimeout: () async {
        await sub.cancel();
        throw GoogleOAuthException('等待浏览器授权超时（5 分钟），请重试');
      },
    );
  }

  String _resultHtml(String title, String body) => '''<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>$title</title>
<style>body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;background:#f8fafc;color:#0f172a;}
.card{background:#fff;padding:28px 24px;border-radius:16px;box-shadow:0 8px 30px rgba(0,0,0,.08);max-width:380px;text-align:center;}
h2{margin:0 0 10px;color:#2563eb;}p{margin:0;line-height:1.6;color:#475569;}</style>
</head><body><div class="card"><h2>$title</h2><p>$body</p></div></body></html>''';

  String _generateCodeVerifier() => _generateRandomUrlSafe(64);

  String _generateRandomUrlSafe(int byteLength) {
    final rand = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rand.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  String _codeChallengeS256(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }
}
