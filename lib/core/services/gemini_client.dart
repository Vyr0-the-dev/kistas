import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class GeminiContentPart {
  const GeminiContentPart.text(this.text)
      : imageBytes = null,
        mimeType = null;

  const GeminiContentPart.image({
    required Uint8List bytes,
    required this.mimeType,
  })  : text = null,
        imageBytes = bytes;

  final String? text;
  final Uint8List? imageBytes;
  final String? mimeType;

  bool get isImage => imageBytes != null && imageBytes!.isNotEmpty;
}

class GeminiMultimodalResponse {
  const GeminiMultimodalResponse({
    required this.parts,
    required this.modelUsed,
    required this.usedImageOutput,
    this.fallbackNote,
  });

  final List<GeminiContentPart> parts;
  final String modelUsed;
  final bool usedImageOutput;
  final String? fallbackNote;

  String get combinedText => parts
      .where((p) => !p.isImage && (p.text?.trim().isNotEmpty ?? false))
      .map((p) => p.text!.trim())
      .join('\n\n');

  List<Uint8List> get images => parts
      .where((p) => p.isImage)
      .map((p) => p.imageBytes!)
      .toList(growable: false);
}

class _GeminiHttpException implements Exception {
  const _GeminiHttpException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  bool get isAuthError => statusCode == 401 || statusCode == 403;

  @override
  String toString() => message;
}

class GeminiClient {
  GeminiClient({http.Client? client}) : _client = client ?? http.Client();

  static const String defaultVisionModel = 'gemini-2.5-flash';
  static const List<String> defaultImageOutputModels = [
    'gemini-2.5-flash-image',
    'gemini-2.0-flash-exp-image-generation',
  ];

  final http.Client _client;

  static String detectMimeType(String path, Uint8List bytes) {
    if (bytes.length >= 4) {
      if (bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47) {
        return 'image/png';
      }
      if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
        return 'image/jpeg';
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
        return 'image/webp';
      }
    }
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  static bool isImageOutputModel(String model) {
    final lower = model.trim().toLowerCase();
    return lower.contains('image') || lower == 'gemini-2.0-flash-exp';
  }

  Future<List<String>> listModels(String apiKey) async {
    debugPrint(
      'GeminiClient: Modeller isteniyor... API Key uzunluğu: ${apiKey.length}',
    );
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models?key=$apiKey',
    );

    try {
      final response = await _client.get(uri);
      debugPrint(
        'GeminiClient: Model listesi yanıt kodu: ${response.statusCode}',
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('GeminiClient: Model listesi hatası: ${response.body}');
        throw Exception('Model listesi alınamadı: ${response.statusCode}');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final models = data['models'] as List<dynamic>?;
      if (models == null) {
        debugPrint('GeminiClient: Model listesi boş döndü.');
        return [];
      }

      final list = models
          .map((e) => e['name'] as String)
          .where((name) => name.contains('gemini'))
          .map((name) => name.replaceFirst('models/', ''))
          .toList();

      debugPrint('GeminiClient: Bulunan modeller: $list');
      return list;
    } catch (e) {
      debugPrint('GeminiClient: listModels Exception: $e');
      rethrow;
    }
  }

  Future<String> generateText({
    required String apiKey,
    required String prompt,
    String model = 'gemini-1.5-flash-latest',
  }) async {
    debugPrint('GeminiClient: generateText çağrıldı. Model: $model');
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );

    try {
      final response = await _client.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': prompt}
              ]
            }
          ],
        }),
      );

      debugPrint(
        'GeminiClient: generateText yanıt kodu: ${response.statusCode}',
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('GeminiClient: generateText hatası: ${response.body}');
        throw Exception('Gemini isteği başarısız: ${response.statusCode}');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = data['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) {
        debugPrint(
          'GeminiClient: Yanıt içinde candidate yok. Body: ${response.body}',
        );
        throw Exception('Gemini yanıtı boş.');
      }
      final content = candidates.first['content'] as Map<String, dynamic>?;
      final parts = content?['parts'] as List<dynamic>?;
      if (parts == null || parts.isEmpty) {
        debugPrint('GeminiClient: Parts boş veya null.');
        throw Exception('Gemini yanıtı formatı hatalı.');
      }
      final text = parts.first['text'] as String?;
      if (text == null || text.trim().isEmpty) {
        debugPrint('GeminiClient: Yanıt metni boş. Body: ${response.body}');
        throw Exception('Gemini yanıtı okunamadı.');
      }
      return text.trim();
    } catch (e) {
      debugPrint('GeminiClient: generateText Exception: $e');
      rethrow;
    }
  }

  Future<GeminiMultimodalResponse> solveQuestionWithImage({
    required String apiKey,
    required Uint8List imageBytes,
    required String mimeType,
    required String prompt,
    String preferredModel = '',
    bool requestAnnotatedImages = true,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw Exception('Gemini API anahtarı boş.');
    }
    if (imageBytes.isEmpty) {
      throw Exception('Soru fotoğrafı okunamadı.');
    }

    final base64Image = base64Encode(imageBytes);
    final trimmedPreferred = preferredModel.trim();

    if (requestAnnotatedImages) {
      final imageCandidates = {
        if (trimmedPreferred.isNotEmpty && isImageOutputModel(trimmedPreferred))
          trimmedPreferred,
        ...defaultImageOutputModels,
      }.toList();

      Object? lastImageError;
      for (final candidate in imageCandidates) {
        try {
          final parts = await _postMultimodalRequest(
            apiKey: trimmedKey,
            model: candidate,
            mimeType: mimeType,
            base64Image: base64Image,
            prompt: prompt,
            includeImageModality: true,
            timeout: timeout,
          );
          final hasImage = parts.any((p) => p.isImage);
          return GeminiMultimodalResponse(
            parts: parts,
            modelUsed: candidate,
            usedImageOutput: hasImage,
          );
        } on _GeminiHttpException catch (e) {
          if (e.isAuthError) rethrow;
          lastImageError = e;
          debugPrint(
            'GeminiClient: Görsel çıkış modeli ($candidate) denemesi başarısız: $e',
          );
        } catch (e) {
          lastImageError = e;
          debugPrint(
            'GeminiClient: Görsel çıkış modeli ($candidate) istisnası: $e',
          );
        }
      }

      final visionCandidates = _visionCandidatesFor(trimmedPreferred);
      Object? lastVisionError = lastImageError;
      for (final candidate in visionCandidates) {
        try {
          final parts = await _postMultimodalRequest(
            apiKey: trimmedKey,
            model: candidate,
            mimeType: mimeType,
            base64Image: base64Image,
            prompt: prompt,
            includeImageModality: false,
            timeout: timeout,
          );
          return GeminiMultimodalResponse(
            parts: parts,
            modelUsed: candidate,
            usedImageOutput: false,
            fallbackNote:
                'Görsel çizim modeli bu API anahtarında desteklenmediği için adım adım yazılı çözüm ($candidate) üretildi. Üstüne çizimli çözüm için Gemini Uygulamasına Gönder seçeneğini de kullanabilirsin.',
          );
        } on _GeminiHttpException catch (e) {
          if (e.isAuthError) rethrow;
          lastVisionError = e;
        } catch (e) {
          lastVisionError = e;
        }
      }

      throw lastVisionError ?? Exception('Gemini soru çözümü alınamadı.');
    }

    final visionCandidates = _visionCandidatesFor(trimmedPreferred);
    Object? lastError;
    for (final candidate in visionCandidates) {
      try {
        final parts = await _postMultimodalRequest(
          apiKey: trimmedKey,
          model: candidate,
          mimeType: mimeType,
          base64Image: base64Image,
          prompt: prompt,
          includeImageModality: false,
          timeout: timeout,
        );
        return GeminiMultimodalResponse(
          parts: parts,
          modelUsed: candidate,
          usedImageOutput: false,
        );
      } on _GeminiHttpException catch (e) {
        if (e.isAuthError) rethrow;
        lastError = e;
      } catch (e) {
        lastError = e;
      }
    }

    throw lastError ?? Exception('Gemini soru çözümü alınamadı.');
  }

  List<String> _visionCandidatesFor(String preferredModel) {
    final result = <String>[];
    if (preferredModel.isNotEmpty && !isImageOutputModel(preferredModel)) {
      result.add(preferredModel);
    }
    for (final fallback in const [
      defaultVisionModel,
      'gemini-2.0-flash',
      'gemini-1.5-flash-latest',
    ]) {
      if (!result.contains(fallback)) {
        result.add(fallback);
      }
    }
    return result;
  }

  Future<List<GeminiContentPart>> _postMultimodalRequest({
    required String apiKey,
    required String model,
    required String mimeType,
    required String base64Image,
    required String prompt,
    required bool includeImageModality,
    required Duration timeout,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );

    final body = <String, dynamic>{
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'inlineData': {
                'mimeType': mimeType,
                'data': base64Image,
              },
            },
            {'text': prompt},
          ],
        }
      ],
      if (includeImageModality)
        'generationConfig': {
          'responseModalities': ['TEXT', 'IMAGE'],
        },
    };

    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(timeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _GeminiHttpException(
        response.statusCode,
        'Gemini isteği başarısız (${response.statusCode})',
      );
    }

    final decodedBody = utf8.decode(response.bodyBytes);
    final data = jsonDecode(decodedBody) as Map<String, dynamic>;
    final candidates = data['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw Exception('Gemini yanıtı boş döndü.');
    }

    final firstCandidate = candidates.first as Map<String, dynamic>;
    final content = firstCandidate['content'] as Map<String, dynamic>?;
    final rawParts = content?['parts'] as List<dynamic>?;
    if (rawParts == null || rawParts.isEmpty) {
      throw Exception('Gemini yanıt içeriği okunamadı.');
    }

    final parsedParts = <GeminiContentPart>[];
    for (final raw in rawParts) {
      if (raw is! Map<String, dynamic>) continue;

      final text = raw['text'];
      if (text is String && text.trim().isNotEmpty) {
        parsedParts.add(GeminiContentPart.text(text.trim()));
      }

      final inline = raw['inlineData'] ?? raw['inline_data'];
      if (inline is Map<String, dynamic>) {
        final rawData = inline['data'];
        final respMime =
            (inline['mimeType'] ?? inline['mime_type'])?.toString() ??
                'image/png';
        if (rawData is String && rawData.isNotEmpty) {
          try {
            final decoded = base64Decode(rawData);
            if (decoded.isNotEmpty) {
              parsedParts.add(
                GeminiContentPart.image(bytes: decoded, mimeType: respMime),
              );
            }
          } catch (e) {
            debugPrint('GeminiClient: Görsel base64 çözümlenemedi: $e');
          }
        }
      }
    }

    if (parsedParts.isEmpty) {
      throw Exception('Gemini yanıtında metin veya görsel bulunamadı.');
    }
    return parsedParts;
  }
}
