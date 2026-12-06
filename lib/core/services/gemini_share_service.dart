import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

class GeminiShareResult {
  const GeminiShareResult({
    required this.launchedGeminiDirectly,
    required this.usedSystemShareSheet,
    required this.promptCopied,
  });

  final bool launchedGeminiDirectly;
  final bool usedSystemShareSheet;
  final bool promptCopied;
}

class GeminiShareService {
  static const MethodChannel _channel =
      MethodChannel('com.example.app/gemini_share');

  static Future<GeminiShareResult> sendPhotosAndPromptToGemini({
    required List<String> imagePaths,
    required String prompt,
    String? subject,
    bool forceSystemShareSheet = false,
  }) async {
    final validPaths =
        imagePaths.where((p) => p.trim().isNotEmpty).toList(growable: false);
    if (validPaths.isEmpty) {
      throw ArgumentError('Paylaşılacak fotoğraf bulunamadı.');
    }

    final trimmedPrompt = prompt.trim();
    var promptCopied = false;
    if (trimmedPrompt.isNotEmpty) {
      try {
        await Clipboard.setData(ClipboardData(text: trimmedPrompt));
        promptCopied = true;
      } catch (e) {
        debugPrint('GeminiShareService: Clipboard copy failed: $e');
      }
    }

    if (!forceSystemShareSheet && !kIsWeb && Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMethod<dynamic>(
          'shareToGemini',
          <String, dynamic>{
            'imagePath': validPaths.first,
            'imagePaths': validPaths,
            'prompt': trimmedPrompt,
          },
        );
        if (raw is Map && raw['launchedDirectly'] == true) {
          return GeminiShareResult(
            launchedGeminiDirectly: true,
            usedSystemShareSheet: false,
            promptCopied: promptCopied,
          );
        }
      } on MissingPluginException {
        // Fall through to system share sheet on non-Android or test hosts.
      } catch (e) {
        debugPrint('GeminiShareService: Direct Android share failed: $e');
      }
    }

    await Share.shareXFiles(
      validPaths.map(XFile.new).toList(growable: false),
      text: trimmedPrompt,
      subject:
          subject?.trim().isEmpty ?? true ? 'Kıstas Soru Çözümü' : subject,
    );

    return GeminiShareResult(
      launchedGeminiDirectly: false,
      usedSystemShareSheet: true,
      promptCopied: promptCopied,
    );
  }
}
