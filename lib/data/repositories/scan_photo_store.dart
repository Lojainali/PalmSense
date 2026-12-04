import 'dart:io';
import 'app_storage.dart';

/// Keeps a private copy of each scanned photo on this phone, named by scan id.
/// The server keeps only the photo's hash, so older scans have no copy.
/// Every failure is treated as "no photo"; it never fails a scan.
class ScanPhotoStore {
  final Future<Directory> Function() _baseDirectory;
  Directory? _directory;

  ScanPhotoStore({Future<Directory> Function()? baseDirectory})
      : _baseDirectory = baseDirectory ?? AppStorage.requireSupportDirectory;

  static final RegExp _unsafe = RegExp(r'[^A-Za-z0-9_-]');

  Future<Directory?> _photos({required bool create}) async {
    try {
      final base = _directory ??= await _baseDirectory();
      final photos =
          Directory('${base.path}${Platform.pathSeparator}scan_photos');
      if (create) await photos.create(recursive: true);
      return photos;
    } catch (_) {
      return null;
    }
  }

  File _fileIn(Directory photos, String scanId) => File(
      '${photos.path}${Platform.pathSeparator}${scanId.replaceAll(_unsafe, '_')}.img');

  /// Copies [photo] for [scanId]; returns the copy, or null if it failed.
  Future<File?> save(String scanId, File photo) async {
    if (scanId.trim().isEmpty) return null;
    final photos = await _photos(create: true);
    if (photos == null) return null;
    try {
      return await photo.copy(_fileIn(photos, scanId).path);
    } catch (_) {
      return null;
    }
  }

  /// Path of the kept photo for each scan id that has one.
  Future<Map<String, String>> pathsFor(Iterable<String> scanIds) async {
    final photos = await _photos(create: false);
    if (photos == null) return const {};
    final found = <String, String>{};
    for (final id in scanIds) {
      if (id.trim().isEmpty) continue;
      final file = _fileIn(photos, id);
      try {
        if (await file.exists()) found[id] = file.path;
      } catch (_) {}
    }
    return found;
  }

  /// Deletes the kept local photos for [scanIds]; ignores missing files.
  Future<void> deleteFor(Iterable<String> scanIds) async {
    final photos = await _photos(create: false);
    if (photos == null) return;
    for (final id in scanIds) {
      if (id.trim().isEmpty) continue;
      final file = _fileIn(photos, id);
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}
