import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class GitHubTokenStore {
  Future<String?> read();
  Future<void> write(String? token);
}

class SecureGitHubTokenStore implements GitHubTokenStore {
  const SecureGitHubTokenStore();

  static const _key = 'github.token';
  // The app uses ad-hoc signing and doesn't share Keychain items with other apps.
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: 'dev.cyper.eggplantMarkdown',
      usesDataProtectionKeychain: false,
    ),
  );

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? token) => token == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: token);
}
