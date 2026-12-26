import '../models/drive_account.dart';
import '../models/remote_file.dart';

typedef DriveTransferProgress = void Function(int sentOrReceived, int total);
typedef SecretUpdatedCallback = Future<void> Function(DriveSecret updated);

abstract class CloudDriveClient {
  Future<void> testConnection(
    DriveAccount account,
    DriveSecret secret, {
    SecretUpdatedCallback? onSecretUpdated,
  });

  Future<List<RemoteFile>> listDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remotePath, {
    SecretUpdatedCallback? onSecretUpdated,
  });

  Future<void> downloadToFile({
    required DriveAccount account,
    required DriveSecret secret,
    required RemoteFile file,
    required String localPath,
    DriveTransferProgress? onProgress,
    SecretUpdatedCallback? onSecretUpdated,
  });

  Future<void> uploadFromFile({
    required DriveAccount account,
    required DriveSecret secret,
    required String localPath,
    required String remotePath,
    String? overwriteRemoteId,
    DriveTransferProgress? onProgress,
    SecretUpdatedCallback? onSecretUpdated,
  });

  Future<void> ensureDirectory(
    DriveAccount account,
    DriveSecret secret,
    String remoteDirPath, {
    SecretUpdatedCallback? onSecretUpdated,
  });
}
