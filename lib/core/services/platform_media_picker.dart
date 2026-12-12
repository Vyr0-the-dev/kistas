import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../theme/app_colors.dart';
import 'media_store_service.dart';

enum _PickAction {
  camera,
  gallery,
  filePicker,
  clipboard,
}

class PlatformMediaPicker {
  PlatformMediaPicker._();

  static bool get isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  static bool get supportsClipboardPaste => !kIsWeb && Platform.isWindows;

  static Future<MediaStoreService> _resolveStore(
    MediaStoreService? override,
  ) async {
    return override ?? MediaStoreService.current ?? await MediaStoreService.init();
  }

  /// Shows a platform-appropriate source sheet and returns stored relative
  /// media refs (`kistas_media/<hash>.<ext>`).
  static Future<List<String>> pickImages(
    BuildContext context, {
    bool allowMultiple = false,
    MediaStoreService? mediaStore,
  }) async {
    final colors = AppColors.of(context);
    final action = await showModalBottomSheet<_PickAction>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isDesktop) ...[
              ListTile(
                leading: Icon(
                  Icons.camera_alt_outlined,
                  color: colors.textPrimary,
                ),
                title: Text(
                  'Kameradan Çek',
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () => Navigator.pop(sheetContext, _PickAction.camera),
              ),
              ListTile(
                leading: Icon(
                  Icons.photo_library_outlined,
                  color: colors.textPrimary,
                ),
                title: Text(
                  'Galeriden Seç',
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () => Navigator.pop(sheetContext, _PickAction.gallery),
              ),
            ] else ...[
              if (supportsClipboardPaste)
                ListTile(
                  leading: Icon(
                    Icons.content_paste_rounded,
                    color: colors.primary,
                  ),
                  title: Text(
                    'Panodan Yapıştır (Ctrl+V)',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Ekran görüntüsü veya kopyalanmış görsel',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  onTap: () =>
                      Navigator.pop(sheetContext, _PickAction.clipboard),
                ),
              ListTile(
                leading: Icon(
                  Icons.folder_open_outlined,
                  color: colors.textPrimary,
                ),
                title: Text(
                  allowMultiple ? 'Bilgisayardan Görsel Seç' : 'Dosyadan Seç',
                  style: TextStyle(color: colors.textPrimary),
                ),
                subtitle: Text(
                  'PNG, JPG veya WEBP',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
                onTap: () =>
                    Navigator.pop(sheetContext, _PickAction.filePicker),
              ),
            ],
          ],
        ),
      ),
    );

    if (action == null) return const [];
    switch (action) {
      case _PickAction.camera:
        final ref = await pickFromMobileSource(
          ImageSource.camera,
          mediaStore: mediaStore,
        );
        return ref == null ? const [] : [ref];
      case _PickAction.gallery:
        final ref = await pickFromMobileSource(
          ImageSource.gallery,
          mediaStore: mediaStore,
        );
        return ref == null ? const [] : [ref];
      case _PickAction.filePicker:
        return pickFromFiles(
          allowMultiple: allowMultiple,
          mediaStore: mediaStore,
        );
      case _PickAction.clipboard:
        final ref = await pasteImageFromClipboard(mediaStore: mediaStore);
        return ref == null ? const [] : [ref];
    }
  }

  static Future<String?> pickSingleImage(
    BuildContext context, {
    MediaStoreService? mediaStore,
  }) async {
    final list = await pickImages(
      context,
      allowMultiple: false,
      mediaStore: mediaStore,
    );
    return list.isEmpty ? null : list.first;
  }

  static Future<String?> pickFromMobileSource(
    ImageSource source, {
    MediaStoreService? mediaStore,
  }) async {
    final picker = ImagePicker();
    final xFile = await picker.pickImage(source: source);
    if (xFile == null) return null;
    final store = await _resolveStore(mediaStore);
    return store.storeFile(File(xFile.path));
  }

  static Future<List<String>> pickFromFiles({
    bool allowMultiple = true,
    MediaStoreService? mediaStore,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      allowMultiple: allowMultiple,
    );
    if (result == null || result.files.isEmpty) return const [];
    final store = await _resolveStore(mediaStore);
    final refs = <String>[];
    for (final item in result.files) {
      final path = item.path;
      if (path != null && path.trim().isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          refs.add(await store.storeFile(file));
        }
      } else if (item.bytes != null && item.bytes!.isNotEmpty) {
        refs.add(await store.storeBytes(item.bytes!, hintPath: item.name));
      }
    }
    return refs;
  }

  /// Reads an image or copied image file from the Windows clipboard and stores
  /// it content-addressed in [MediaStoreService]. Returns relative ref or null.
  static Future<String?> pasteImageFromClipboard({
    MediaStoreService? mediaStore,
  }) async {
    if (!supportsClipboardPaste) return null;
    final tempOut = File(
      p.join(
        Directory.systemTemp.path,
        'kistas_clip_${DateTime.now().microsecondsSinceEpoch}.png',
      ),
    );
    const script = r'''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
  $img = [System.Windows.Forms.Clipboard]::GetImage()
  if ($null -ne $img) {
    $img.Save($env:KISTAS_CLIP_OUT, [System.Drawing.Imaging.ImageFormat]::Png)
    $img.Dispose()
    Write-Output "IMAGE_OK"
    exit 0
  }
}
if ([System.Windows.Forms.Clipboard]::ContainsFileDropList()) {
  $files = [System.Windows.Forms.Clipboard]::GetFileDropList()
  foreach ($f in $files) {
    if ($f -match '\.(png|jpe?g|webp)$' -and (Test-Path -LiteralPath $f)) {
      Write-Output "FILE:$f"
      exit 0
    }
  }
}
exit 2
''';

    try {
      final result = await Process.run(
        'powershell.exe',
        ['-NoProfile', '-NonInteractive', '-STA', '-Command', script],
        environment: {'KISTAS_CLIP_OUT': tempOut.path},
      );
      if (result.exitCode != 0) {
        return null;
      }
      final stdoutText = result.stdout.toString().trim();
      final store = await _resolveStore(mediaStore);
      if (stdoutText.startsWith('FILE:')) {
        final filePath = stdoutText.substring('FILE:'.length).trim();
        final sourceFile = File(filePath);
        if (await sourceFile.exists()) {
          return await store.storeFile(sourceFile);
        }
        return null;
      }
      if (await tempOut.exists()) {
        final bytes = await tempOut.readAsBytes();
        if (bytes.isNotEmpty) {
          return await store.storeBytes(bytes, extension: 'png');
        }
      }
      return null;
    } catch (e) {
      debugPrint('PlatformMediaPicker: Clipboard paste failed: $e');
      return null;
    } finally {
      if (await tempOut.exists()) {
        try {
          await tempOut.delete();
        } catch (e) {
          debugPrint('PlatformMediaPicker: Temp clipboard cleanup failed: $e');
        }
      }
    }
  }
}
