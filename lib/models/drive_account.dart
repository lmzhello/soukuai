import 'dart:convert';

enum DriveProviderPreset {
  googleDrive,
  openList,
  jianguoyun,
  nextcloud,
  customWebDav;

  String get label => switch (this) {
    DriveProviderPreset.googleDrive => 'Google Drive（官方直连 · 无需服务器）',
    DriveProviderPreset.openList => 'OpenList / AList（百度/阿里/夸克/OD）',
    DriveProviderPreset.jianguoyun => '坚果云 WebDAV',
    DriveProviderPreset.nextcloud => 'Nextcloud / OwnCloud',
    DriveProviderPreset.customWebDav => '自定义 WebDAV / NAS',
  };

  String get defaultUrlHint => switch (this) {
    DriveProviderPreset.googleDrive => 'https://www.googleapis.com/drive/v3',
    DriveProviderPreset.openList => 'http://192.168.1.10:5244/dav',
    DriveProviderPreset.jianguoyun => 'https://dav.jianguoyun.com/dav',
    DriveProviderPreset.nextcloud => 'https://cloud.example.com/remote.php/dav/files/用户名',
    DriveProviderPreset.customWebDav => 'https://your-nas.example.com:5006',
  };

  bool get isGoogleDrive => this == DriveProviderPreset.googleDrive;

  static DriveProviderPreset fromId(String? id) {
    return DriveProviderPreset.values.firstWhere(
      (e) => e.name == id,
      orElse: () => DriveProviderPreset.openList,
    );
  }
}

class DriveSecret {
  const DriveSecret({
    this.password = '',
    this.oauthClientId = '',
    this.oauthClientSecret = '',
    this.accessToken = '',
    this.refreshToken = '',
    this.tokenExpiry,
  });

  final String password;
  final String oauthClientId;
  final String oauthClientSecret;
  final String accessToken;
  final String refreshToken;
  final DateTime? tokenExpiry;

  bool get isAccessTokenValid {
    if (accessToken.isEmpty) return false;
    if (tokenExpiry == null) return true;
    return DateTime.now().isBefore(
      tokenExpiry!.subtract(const Duration(minutes: 2)),
    );
  }

  DriveSecret copyWith({
    String? password,
    String? oauthClientId,
    String? oauthClientSecret,
    String? accessToken,
    String? refreshToken,
    DateTime? tokenExpiry,
  }) {
    return DriveSecret(
      password: password ?? this.password,
      oauthClientId: oauthClientId ?? this.oauthClientId,
      oauthClientSecret: oauthClientSecret ?? this.oauthClientSecret,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      tokenExpiry: tokenExpiry ?? this.tokenExpiry,
    );
  }

  String encode() => jsonEncode({
    '_v': 2,
    'password': password,
    'oauthClientId': oauthClientId,
    'oauthClientSecret': oauthClientSecret,
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'tokenExpiry': tokenExpiry?.toIso8601String(),
  });

  factory DriveSecret.decode(String raw) {
    if (raw.isEmpty) return const DriveSecret();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['_v'] == 2) {
        return DriveSecret(
          password: (decoded['password'] as String?) ?? '',
          oauthClientId: (decoded['oauthClientId'] as String?) ?? '',
          oauthClientSecret: (decoded['oauthClientSecret'] as String?) ?? '',
          accessToken: (decoded['accessToken'] as String?) ?? '',
          refreshToken: (decoded['refreshToken'] as String?) ?? '',
          tokenExpiry: decoded['tokenExpiry'] != null
              ? DateTime.tryParse(decoded['tokenExpiry'] as String)
              : null,
        );
      }
    } catch (_) {
      // Legacy plain password string stored by v1.0.0.
    }
    return DriveSecret(password: raw);
  }
}

class DriveAccount {
  const DriveAccount({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.username,
    this.rootPath = '/',
    this.provider = DriveProviderPreset.openList,
    this.createdAt,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String username;
  final String rootPath;
  final DriveProviderPreset provider;
  final DateTime? createdAt;

  bool get isGoogleDrive => provider.isGoogleDrive;

  DriveAccount copyWith({
    String? name,
    String? baseUrl,
    String? username,
    String? rootPath,
    DriveProviderPreset? provider,
  }) {
    return DriveAccount(
      id: id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      username: username ?? this.username,
      rootPath: rootPath ?? this.rootPath,
      provider: provider ?? this.provider,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    'username': username,
    'rootPath': rootPath,
    'provider': provider.name,
    'createdAt': createdAt?.toIso8601String(),
  };

  factory DriveAccount.fromJson(Map<String, dynamic> json) {
    return DriveAccount(
      id: json['id'] as String,
      name: json['name'] as String,
      baseUrl: json['baseUrl'] as String,
      username: (json['username'] as String?) ?? '',
      rootPath: (json['rootPath'] as String?) ?? '/',
      provider: DriveProviderPreset.fromId(json['provider'] as String?),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String)
          : null,
    );
  }
}
