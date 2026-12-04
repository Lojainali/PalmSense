import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// The app's private support folder, looked up once at startup (main.dart).
/// Photo and profile-picture copies live here. It stays null in tests and if
/// the lookup fails; the stores then keep no copies instead of failing.
class AppStorage {
  AppStorage._();

  static Directory? supportDirectory;

  static Future<void> load() async {
    try {
      supportDirectory = await getApplicationSupportDirectory();
    } catch (_) {
      supportDirectory = null;
    }
  }

  /// For the stores' default: fails when no folder was loaded.
  static Future<Directory> requireSupportDirectory() async =>
      supportDirectory ?? (throw StateError('App storage is not available'));
}
