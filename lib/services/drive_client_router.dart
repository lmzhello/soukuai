import '../models/drive_account.dart';
import '../models/remote_file.dart';
import 'cloud_drive_client.dart';
import 'google_drive_service.dart';
import 'webdav_service.dart';

class DriveClientRouter implements CloudDriveClient {
  DriveClientRouter({
    WebDavService? webDav,
    GoogleDriveService? googleDrive,
  }) : _webDav = webDav ?? WebDavService(),
       _googleDrive = googleDrive ?? GoogleDriveService();

  final WebDavService _webDav;
  final GoogleDriveService _googleDrive;

  CloudDriveClient _select(DriveAccount account) =>
      account.isGoogleDrive ? _googleDrive : _webDav;

  @override
  Future<void> testConnection(
    DriveAccount account,
    DriveSecret secret, {
    SecretUpdatedCallback? onSecretUpdated,
  }) => _select(account).testConnection(
    account,
    secret,
    onSecretUpdated: onSecretUpdated,
  );

  @override
  Future<List<RemoteFile>> listDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remotePath, {
    SecretUpdatedCallback? onSecretUpdated,
  }) => _select(account).listDirectory(
    account,
    secret,
    remotePath,
    onSecretUpdated: onSecretUpdated,
  );

  @override
  Future<void> downloadToFile({
    required DriveAccount account,
    required DriveSecret secret,
    required RemoteFile file,
    required String localPath,
    DriveTransferProgress? onProgress,
    SecretUpdatedCallback? onSecretUpdated,
  }) => _select(account).downloadToFile(
    account: account,
    secret: secret,
    file: file,
    localPath: localPath,
    onProgress: onProgress,
    onSecretUpdated: onSecretUpdated,
  );

  @override
  Future<void> uploadFromFile({
    required DriveAccount account,
    required DriveSecret secret,
    required String localPath,
    required String remotePath,
    String? overwriteRemoteId,
    DriveTransferProgress? onProgress,
    SecretUpdatedCallback? onSecretUpdated,
  }) => _select(account).uploadFromFile(
    account: account,
    secret: secret,
    localPath: localPath,
    remotePath: remotePath,
    overwriteRemoteId: overwriteRemoteId,
    onProgress: onProgress,
    onSecretUpdated: onSecretUpdated,
  );

  @override
  Future<void> ensureDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remoteDirPath, {
    SecretUpdatedCallback? onSecretUpdated,
  }) => _select(account).ensureDirectory(
    account,
    secret,
    remoteDirPath,
    onSecretUpdated: onSecretUpdated,
  );
}
