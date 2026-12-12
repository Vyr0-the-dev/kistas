import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class MediaMigrationResult {
  const MediaMigrationResult({
    required this.migratedFiles,
    required this.updatedQuestionEntries,
    required this.updatedStarredQuestions,
    required this.updatedScheduleBlocks,
    required this.normalizedStarredKeys,
  });

  final int migratedFiles;
  final int updatedQuestionEntries;
  final int updatedStarredQuestions;
  final int updatedScheduleBlocks;
  final int normalizedStarredKeys;

  bool get hasChanges =>
      migratedFiles > 0 ||
      updatedQuestionEntries > 0 ||
      updatedStarredQuestions > 0 ||
      updatedScheduleBlocks > 0 ||
      normalizedStarredKeys > 0;
}

class MediaStoreService {
  MediaStoreService._(
    this.rootDirectory, {
    this.isEphemeralTestFallback = false,
  });

  static const String mediaFolderName = 'kistas_media';
  static const String mediaRefPrefix = 'kistas_media/';
  static const int maxMediaBytes = 25 * 1024 * 1024;

  static final RegExp validMediaFileNameRegex =
      RegExp(r'^[a-f0-9]{16,64}\.(jpg|jpeg|png|webp)$');

  static MediaStoreService? _current;

  static MediaStoreService? get current => _current;

  static void setCurrent(MediaStoreService service) {
    _current = service;
  }

  final Directory rootDirectory;
  final bool isEphemeralTestFallback;

  Directory get mediaDirectory =>
      Directory(p.join(rootDirectory.path, mediaFolderName));

  static Future<MediaStoreService> init({Directory? rootDirectory}) async {
    Directory resolvedRoot;
    var isEphemeralTestFallback = false;
    if (rootDirectory != null) {
      resolvedRoot = rootDirectory;
    } else if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
      isEphemeralTestFallback = true;
      resolvedRoot = Directory.systemTemp.createTempSync('kistas_docs_');
    } else {
      try {
        resolvedRoot = await getApplicationDocumentsDirectory();
      } catch (_) {
        isEphemeralTestFallback = true;
        resolvedRoot = Directory.systemTemp.createTempSync('kistas_docs_');
      }
    }
    final service = MediaStoreService._(
      resolvedRoot,
      isEphemeralTestFallback: isEphemeralTestFallback,
    );
    if (isEphemeralTestFallback) {
      if (!service.mediaDirectory.existsSync()) {
        service.mediaDirectory.createSync(recursive: true);
      }
    } else {
      await service.ensureDirectory();
    }
    _current = service;
    return service;
  }

  Future<Directory> ensureDirectory() async {
    final dir = mediaDirectory;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static bool isValidMediaFileName(String fileName) {
    if (fileName.isEmpty ||
        fileName.contains('/') ||
        fileName.contains(r'\') ||
        fileName.contains('..') ||
        fileName.contains('\x00')) {
      return false;
    }
    return validMediaFileNameRegex.hasMatch(fileName);
  }

  static String? extractMediaFileName(String ref) {
    final trimmed = ref.trim();
    if (trimmed.isEmpty) return null;
    final normalized = trimmed.replaceAll(r'\', '/');
    if (normalized.startsWith(mediaRefPrefix)) {
      final candidate = normalized.substring(mediaRefPrefix.length);
      return isValidMediaFileName(candidate) ? candidate : null;
    }
    final marker = '/$mediaFolderName/';
    final idx = normalized.lastIndexOf(marker);
    if (idx >= 0) {
      final candidate = normalized.substring(idx + marker.length);
      return isValidMediaFileName(candidate) ? candidate : null;
    }
    if (isValidMediaFileName(normalized)) {
      return normalized;
    }
    return null;
  }

  static bool isMediaRef(String ref) {
    final normalized = ref.trim().replaceAll(r'\', '/');
    return normalized.startsWith(mediaRefPrefix);
  }

  static String resolvePathSync(String ref) {
    final service = _current;
    if (service == null) return ref;
    return service.resolvePath(ref);
  }

  static String toRelativeRefSync(String path) {
    final service = _current;
    if (service == null) return path;
    return service.toRelativeRef(path);
  }

  static String mediaBaseName(String ref) {
    final trimmed = ref.trim();
    if (trimmed.isEmpty) return '';
    final normalized = trimmed.replaceAll(r'\', '/');
    final extracted = extractMediaFileName(normalized);
    if (extracted != null) return extracted;
    final parts = normalized.split('/');
    for (var i = parts.length - 1; i >= 0; i--) {
      if (parts[i].isNotEmpty) return parts[i];
    }
    return trimmed;
  }

  String toRelativeRef(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return trimmed;
    final normalized = trimmed.replaceAll(r'\', '/');

    if (normalized.startsWith(mediaRefPrefix)) {
      final fileName = normalized.substring(mediaRefPrefix.length);
      if (!isValidMediaFileName(fileName)) {
        throw ArgumentError('Invalid media reference: $path');
      }
      return '$mediaRefPrefix$fileName';
    }

    final mediaDirNorm = mediaDirectory.path.replaceAll(r'\', '/');
    final expectedPrefix =
        mediaDirNorm.endsWith('/') ? mediaDirNorm : '$mediaDirNorm/';
    if (normalized.toLowerCase().startsWith(expectedPrefix.toLowerCase())) {
      final fileName = normalized.substring(expectedPrefix.length);
      if (isValidMediaFileName(fileName)) {
        return '$mediaRefPrefix$fileName';
      }
    }

    final extracted = extractMediaFileName(normalized);
    if (extracted != null && normalized.contains('/$mediaFolderName/')) {
      return '$mediaRefPrefix$extracted';
    }

    return trimmed;
  }

  File resolveValidatedMediaFile(String fileName) {
    if (!isValidMediaFileName(fileName)) {
      throw ArgumentError('Invalid or unsafe media filename: $fileName');
    }
    final resolvedPath = p.normalize(p.join(mediaDirectory.path, fileName));
    final expectedParent = p.normalize(mediaDirectory.path);
    if (!p.isWithin(expectedParent, resolvedPath)) {
      throw ArgumentError('Path traversal rejected for media file: $fileName');
    }
    return File(resolvedPath);
  }

  String resolvePath(String ref) {
    final trimmed = ref.trim();
    if (trimmed.isEmpty) return trimmed;
    final normalized = trimmed.replaceAll(r'\', '/');
    if (normalized.startsWith(mediaRefPrefix)) {
      final fileName = normalized.substring(mediaRefPrefix.length);
      return resolveValidatedMediaFile(fileName).path;
    }
    if (isValidMediaFileName(normalized)) {
      return resolveValidatedMediaFile(normalized).path;
    }
    return trimmed;
  }

  String _inferExtension(Uint8List bytes, {String? hintPath}) {
    if (hintPath != null && hintPath.trim().isNotEmpty) {
      final ext = p.extension(hintPath).toLowerCase().replaceFirst('.', '');
      if (ext == 'jpg' || ext == 'jpeg' || ext == 'png' || ext == 'webp') {
        return ext == 'jpeg' ? 'jpg' : ext;
      }
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    return 'jpg';
  }

  Future<String> storeBytes(
    Uint8List bytes, {
    String? extension,
    String? hintPath,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError('Cannot store empty media bytes.');
    }
    if (bytes.length > maxMediaBytes) {
      throw ArgumentError('Media exceeds maximum size (${bytes.length} bytes).');
    }
    await ensureDirectory();
    final ext = _normalizeExtension(extension) ??
        _inferExtension(bytes, hintPath: hintPath);
    final hash16 = sha256.convert(bytes).toString().substring(0, 16);
    final fileName = '$hash16.$ext';
    final target = resolveValidatedMediaFile(fileName);
    if (!await target.exists()) {
      final tmp = File('${target.path}.tmp.${DateTime.now().microsecondsSinceEpoch}');
      await tmp.writeAsBytes(bytes, flush: true);
      if (!await target.exists()) {
        await tmp.rename(target.path);
      } else {
        await tmp.delete();
      }
    }
    return '$mediaRefPrefix$fileName';
  }

  Future<String> storeFile(File sourceFile) async {
    final sourcePath = sourceFile.path;
    final existingName = extractMediaFileName(sourcePath);
    if (existingName != null) {
      final existingTarget = resolveValidatedMediaFile(existingName);
      if (await existingTarget.exists()) {
        return '$mediaRefPrefix$existingName';
      }
    }
    if (!await sourceFile.exists()) {
      throw FileSystemException('Source media file does not exist', sourcePath);
    }
    final bytes = await sourceFile.readAsBytes();
    return storeBytes(bytes, hintPath: sourcePath);
  }

  Future<String> writeValidatedMedia(String fileName, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxMediaBytes) {
      throw ArgumentError('Invalid media payload size: ${bytes.length}');
    }
    final target = resolveValidatedMediaFile(fileName);
    await ensureDirectory();
    if (!await target.exists() || await target.length() != bytes.length) {
      final tmp = File('${target.path}.tmp.${DateTime.now().microsecondsSinceEpoch}');
      await tmp.writeAsBytes(bytes, flush: true);
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    }
    return '$mediaRefPrefix$fileName';
  }

  Future<Uint8List?> readMediaBytes(String fileName) async {
    final target = resolveValidatedMediaFile(fileName);
    if (!await target.exists()) return null;
    return target.readAsBytes();
  }

  Future<bool> hasMedia(String fileName) async {
    if (!isValidMediaFileName(fileName)) return false;
    final target = resolveValidatedMediaFile(fileName);
    return target.exists();
  }

  Future<Map<String, int>> listMediaManifest() async {
    final dir = mediaDirectory;
    if (!await dir.exists()) return <String, int>{};
    final manifest = <String, int>{};
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!isValidMediaFileName(name)) continue;
      final stat = await entity.stat();
      manifest[name] = stat.size;
    }
    return manifest;
  }

  Future<({List<String> paths, int migratedCount, bool changed})>
      migratePathList(List<String> rawPaths) async {
    if (rawPaths.isEmpty) {
      return (paths: rawPaths, migratedCount: 0, changed: false);
    }
    final next = <String>[];
    var migratedCount = 0;
    var changed = false;

    for (final raw in rawPaths) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;

      if (isMediaRef(trimmed)) {
        final normalized = toRelativeRef(trimmed);
        next.add(normalized);
        if (normalized != raw) changed = true;
        continue;
      }

      final relativeCandidate = toRelativeRef(trimmed);
      if (isMediaRef(relativeCandidate)) {
        next.add(relativeCandidate);
        changed = true;
        continue;
      }

      final file = File(trimmed);
      if (await file.exists()) {
        try {
          final storedRef = await storeFile(file);
          next.add(storedRef);
          migratedCount += 1;
          changed = true;
          continue;
        } catch (e) {
          debugPrint('MediaStoreService: Legacy migration skipped for $trimmed: $e');
        }
      }
      next.add(trimmed);
    }

    return (paths: next, migratedCount: migratedCount, changed: changed);
  }

  String? _normalizeExtension(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final clean = raw.trim().toLowerCase().replaceFirst('.', '');
    if (clean == 'jpg' || clean == 'jpeg') return 'jpg';
    if (clean == 'png' || clean == 'webp') return clean;
    return null;
  }
}
