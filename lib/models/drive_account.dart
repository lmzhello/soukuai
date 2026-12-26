enum DriveProviderPreset {
  openList,
  jianguoyun,
  nextcloud,
  customWebDav;

  String get label => switch (this) {
    DriveProviderPreset.openList => 'OpenList / AList（百度/阿里/夸克/GD/OD）',
    DriveProviderPreset.jianguoyun => '坚果云 WebDAV',
    DriveProviderPreset.nextcloud => 'Nextcloud / OwnCloud',
    DriveProviderPreset.customWebDav => '自定义 WebDAV / NAS',
  };

  String get defaultUrlHint => switch (this) {
    DriveProviderPreset.openList => 'http://192.168.1.10:5244/dav',
    DriveProviderPreset.jianguoyun => 'https://dav.jianguoyun.com/dav',
    DriveProviderPreset.nextcloud => 'https://cloud.example.com/remote.php/dav/files/用户名',
    DriveProviderPreset.customWebDav => 'https://your-nas.example.com:5006',
  };

  static DriveProviderPreset fromId(String? id) {
    return DriveProviderPreset.values.firstWhere(
      (e) => e.name == id,
      orElse: () => DriveProviderPreset.openList,
    );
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
