import 'dart:io';
import 'app_storage.dart';

/// Keeps each account's profile picture as a private copy on this phone.
/// The image picker's own path is a temporary cache file that Android may
/// delete, and one shared setting would show a picture to every account.
class AvatarStore {
  final Future<Directory> Function() _baseDirectory;

  AvatarStore({Future<Directory> Function()? baseDirectory})
      : _baseDirectory = baseDirectory ?? AppStorage.requireSupportDirectory;

  static String _prefix(String email) =>
      '${email.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}-';

  Future<Directory?> _avatars({required bool create}) async {
    try {
      final base = await _baseDirectory();
      final dir = Directory('${base.path}${Platform.pathSeparator}avatars');
      if (create) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<List<File>> _filesFor(String email) async {
    final dir = await _avatars(create: false);
    if (dir == null || email.trim().isEmpty) return const [];
    try {
      // Synchronous on purpose: a few directory entries, and it also works
      // inside widget tests, where real asynchronous file calls never finish.
      if (!dir.existsSync()) return const [];
      final prefix = _prefix(email);
      return dir
          .listSync()
          .whereType<File>()
          .where((file) => file.uri.pathSegments.last.startsWith(prefix))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// The saved picture for [email], or null when there is none.
  Future<String?> pathFor(String email) async {
    final files = await _filesFor(email);
    return files.isEmpty ? null : files.last.path;
  }

  /// Copies [picked] as the picture for [email] and removes the older one.
  /// A new name each time keeps Flutter's image cache from showing the old
  /// picture. Returns the saved path, or null if nothing was saved.
  Future<String?> save(String email, File picked) async {
    if (email.trim().isEmpty) return null;
    final dir = await _avatars(create: true);
    if (dir == null) return null;
    final previous = await _filesFor(email);
    try {
      final saved = await picked.copy('${dir.path}${Platform.pathSeparator}'
          '${_prefix(email)}${DateTime.now().microsecondsSinceEpoch}.img');
      for (final old in previous) {
        if (old.path != saved.path) await old.delete();
      }
      return saved.path;
    } catch (_) {
      return null;
    }
  }

  /// Removes the picture for [email], e.g. when the account is deleted.
  Future<void> delete(String email) async {
    for (final file in await _filesFor(email)) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }
}
