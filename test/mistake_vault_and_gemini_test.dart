import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kistas/core/data/database_service.dart';
import 'package:kistas/core/data/entities/flashcard_entity.dart';
import 'package:kistas/core/data/entities/mock_exam_entity.dart';
import 'package:kistas/core/data/entities/notification_entity.dart';
import 'package:kistas/core/data/entities/question_entity.dart';
import 'package:kistas/core/data/entities/topic_entity.dart';
import 'package:kistas/core/models/question_entry.dart';
import 'package:kistas/core/models/starred_question.dart';
import 'package:kistas/core/repositories/app_repository.dart';
import 'package:kistas/core/services/gemini_client.dart';
import 'package:kistas/core/services/question_prompt_builder.dart';
import 'package:kistas/core/theme/app_theme.dart';
import 'package:kistas/core/widgets/full_screen_photo_viewer.dart';
import 'package:kistas/features/mistakes/screens/mistake_gallery_screen.dart';
import 'package:kistas/features/mistakes/screens/mistake_solve_screen.dart';

// 1x1 valid transparent PNG bytes for real Image.file / Image.memory rendering
final Uint8List _kSamplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _VaultTestDatabaseService extends DatabaseService {
  final List<QuestionEntity> _questions = [];

  @override
  Future<void> init() async {}

  @override
  Future<List<QuestionEntity>> getAllQuestions() async {
    final copy = [..._questions]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return copy;
  }

  @override
  Future<void> addQuestion(QuestionEntity entity) async {
    _questions.removeWhere((q) => q.originalId == entity.originalId);
    _questions.add(entity);
  }

  @override
  Future<void> deleteQuestion(String originalId) async {
    _questions.removeWhere((q) => q.originalId == originalId);
  }

  @override
  Future<void> markQuestionAsSolved(String originalId) async {
    for (final q in _questions) {
      if (q.originalId == originalId) q.isSolved = true;
    }
  }

  @override
  Future<List<MockExamEntity>> getAllMockExams() async => [];
  @override
  Future<List<TopicEntity>> getAllTopics() async => [];
  @override
  Future<List<FlashcardEntity>> getAllFlashcards() async => [];
  @override
  Future<List<NotificationEntity>> getAllNotifications() async => [];
  @override
  Future<void> clearAllData() async {
    _questions.clear();
  }
}

Future<String> _createTempImage(Directory dir, String name) async {
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(_kSamplePngBytes, flush: true);
  return file.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QuestionPromptBuilder', () {
    test('detects Geometry domain and generates visual step-by-step Turkish prompt', () {
      final domain = QuestionPromptBuilder.detectDomain(
        subject: 'Geometri',
        topic: 'Üçgende Benzerlik',
      );
      expect(domain, QuestionDomain.geometry);

      final prompt = QuestionPromptBuilder.buildPrompt(
        subject: 'Geometri',
        topic: 'Üçgende Benzerlik',
        bookName: '3D Geometri',
        note: 'Ek çizimi göremedim',
        customInstruction: 'Paralel çizgiyi kırmızı göster',
        style: QuestionSolveStyle.visualStepByStep,
      );

      expect(prompt, contains('Geometri'));
      expect(prompt, contains('ÜSTÜNE'));
      expect(prompt, contains('ek çizim'));
      expect(prompt, contains('Adım 1'));
      expect(prompt, contains('3D Geometri'));
      expect(prompt, contains('Ek çizimi göremedim'));
      expect(prompt, contains('Paralel çizgiyi kırmızı göster'));
    });

    test('supports Socratic hint mode without giving away final answer', () {
      final prompt = QuestionPromptBuilder.buildPrompt(
        subject: 'Fizik',
        topic: 'Optik',
        style: QuestionSolveStyle.socraticHint,
      );

      expect(prompt, contains('NİHAİ CEVABI VEYA DOĞRU ŞIKKI SÖYLEME'));
      expect(prompt, contains('İlk Hamle'));
    });
  });

  group('GeminiClient multimodal image solving', () {
    test('sends inlineData with TEXT+IMAGE modalities and parses interleaved response', () async {
      Map<String, dynamic>? capturedBody;
      Uri? capturedUri;

      final mockClient = MockClient((request) async {
        capturedUri = request.url;
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': '### Adım 1\nTabana dik indiriyoruz.'},
                      {
                        'inlineData': {
                          'mimeType': 'image/png',
                          'data': base64Encode(_kSamplePngBytes),
                        },
                      },
                      {'text': '### Sonuç\n**Cevap: C (12)**'},
                    ],
                  },
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final client = GeminiClient(client: mockClient);
      final result = await client.solveQuestionWithImage(
        apiKey: 'test-key-123',
        imageBytes: _kSamplePngBytes,
        mimeType: 'image/png',
        prompt: 'Geometri sorusunu üstüne çizerek çöz',
        requestAnnotatedImages: true,
      );

      expect(capturedUri.toString(), contains('gemini-2.5-flash-image'));
      expect(
        capturedBody?['generationConfig']?['responseModalities'],
        ['TEXT', 'IMAGE'],
      );
      expect(result.usedImageOutput, isTrue);
      expect(result.images.length, 1);
      expect(result.combinedText, contains('Tabana dik indiriyoruz'));
      expect(result.combinedText, contains('Cevap: C (12)'));
    });

    test('falls back cleanly to standard vision model when image output model is unavailable', () async {
      final calledModels = <String>[];

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        calledModels.add(path);
        if (path.contains('image')) {
          return http.Response('{"error": "not found"}', 404);
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': 'Adım adım yazılı çözüm: x = 45°'},
                    ],
                  },
                },
              ],
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final client = GeminiClient(client: mockClient);
      final result = await client.solveQuestionWithImage(
        apiKey: 'test-key-123',
        imageBytes: _kSamplePngBytes,
        mimeType: 'image/png',
        prompt: 'Çöz',
        requestAnnotatedImages: true,
      );

      expect(calledModels.length, greaterThanOrEqualTo(3));
      expect(result.usedImageOutput, isFalse);
      expect(result.fallbackNote, isNotNull);
      expect(result.combinedText, contains('x = 45°'));
    });
  });

  group('Yıldızlı Kasa persistence & backup', () {
    test('stores standalone starred questions, starred mistake keys, export/import, and cleanup', () async {
      SharedPreferences.setMockInitialValues({});
      final db = _VaultTestDatabaseService();
      await db.init();
      final repo = await AppRepository.init(db);

      final entry = QuestionEntry(
        id: 'q-101',
        bookName: 'Orijinal Geometri',
        subject: 'Geometri',
        topic: 'Çemberde Açı',
        correct: 8,
        wrong: 2,
        blank: 0,
        minutes: 15,
        note: 'Teğet-kiriş açısı',
        createdAt: DateTime(2026, 12, 6),
        imagePaths: const ['/tmp/m1.png', '/tmp/m2.png'],
      );
      await repo.addQuestionEntry(entry);

      final starredNow =
          await repo.toggleMistakePhotoStar('q-101', '/tmp/m1.png');
      expect(starredNow, isTrue);
      expect(repo.isMistakePhotoStarred('q-101', '/tmp/m1.png'), isTrue);
      expect(repo.isMistakePhotoStarred('q-101', '/tmp/m2.png'), isFalse);

      final standalone = StarredQuestion(
        id: 'star-1',
        subject: 'Matematik',
        topic: 'Türev',
        bookName: 'Barış Yayınları',
        note: 'Harika grafik yorumu',
        tags: const ['Sınavda Çıkar', 'Pratik Yol'],
        imagePaths: const ['/tmp/s1.png'],
        createdAt: DateTime(2026, 12, 6),
      );
      await repo.addStarredQuestion(standalone);
      expect(repo.totalStarredPhotoCount, 2);

      final exported = repo.exportData();
      await repo.clearAll();
      expect(repo.starredQuestions.value, isEmpty);
      expect(repo.starredMistakeKeys.value, isEmpty);
      expect(repo.totalStarredPhotoCount, 0);

      await repo.importData(exported);
      expect(repo.starredQuestions.value.length, 1);
      expect(repo.starredQuestions.value.first.topic, 'Türev');
      expect(repo.isMistakePhotoStarred('q-101', '/tmp/m1.png'), isTrue);
      expect(repo.totalStarredPhotoCount, 2);

      await repo.deleteQuestionEntry('q-101');
      expect(repo.isMistakePhotoStarred('q-101', '/tmp/m1.png'), isFalse);
      expect(repo.totalStarredPhotoCount, 1);
    });
  });

  group('MistakeGalleryScreen & MistakeSolveScreen UI flows', () {
    late Directory tempDir;
    late String mistakeImg;
    late String starredImg;

    setUpAll(() async {
      tempDir = await Directory.systemTemp.createTemp('kistas_vault_test_');
      mistakeImg = await _createTempImage(tempDir, 'mistake.png');
      starredImg = await _createTempImage(tempDir, 'starred.png');
    });

    tearDownAll(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('switches between Hata Defteri and Yıldızlı Kasa, opens fullscreen on photo tap, and opens Gemini solver sheet', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = _VaultTestDatabaseService();
      await db.init();
      final repo = await AppRepository.init(db);

      await repo.addQuestionEntry(
        QuestionEntry(
          id: 'm-1',
          bookName: '3D Geometri',
          subject: 'Geometri',
          topic: 'Dik Üçgen',
          correct: 5,
          wrong: 1,
          blank: 0,
          minutes: 10,
          note: 'Muhteşem üçlü çiz',
          createdAt: DateTime(2026, 12, 6),
          imagePaths: [mistakeImg],
        ),
      );
      await repo.addStarredQuestion(
        StarredQuestion(
          id: 's-1',
          subject: 'Matematik',
          topic: 'Parabol',
          bookName: 'Orijinal',
          note: 'Tepe noktası simetrisi',
          tags: const ['Sınavda Çıkar'],
          imagePaths: [starredImg],
          createdAt: DateTime(2026, 12, 6),
        ),
      );

      await tester.pumpWidget(
        AppRepositoryScope(
          repository: repo,
          child: MaterialApp(
            theme: buildAppTheme(repo.themeKey.value),
            home: const MistakeGalleryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Both tabs visible
      expect(find.text('Hata Defteri'), findsWidgets);
      expect(find.text('Yıldızlı Kasa'), findsOneWidget);

      // Switch to Yıldızlı Kasa tab and verify standalone topic appears
      await tester.tap(find.text('Yıldızlı Kasa'));
      await tester.pumpAndSettle();
      expect(find.text('Parabol'), findsOneWidget);

      // Open topic grid -> open detail view -> tap photo -> FullScreenPhotoViewer opens
      await tester.tap(find.text('Parabol'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Matematik').first);
      await tester.pumpAndSettle();

      expect(
        find.text('Gemini ile Çöz (Görselli + Türkçe Prompt)'),
        findsOneWidget,
      );

      // Tap photo hero to open FullScreenPhotoViewer
      await tester.tap(find.byType(Hero).first);
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPhotoViewer), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);

      // Close FullScreenPhotoViewer
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPhotoViewer), findsNothing);

      // Open Gemini solver sheet
      await tester.tap(find.text('Gemini ile Çöz (Görselli + Türkçe Prompt)'));
      await tester.pumpAndSettle();
      expect(find.text('Gemini ile Soru Çöz'), findsOneWidget);
      expect(find.text('Görselli Adım Adım'), findsOneWidget);
      expect(find.text('Gemini Uygulamasına Gönder'), findsOneWidget);
    });

    testWidgets('MistakeSolveScreen supports fullscreen photo tap in both mistake and starred modes', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = _VaultTestDatabaseService();
      await db.init();
      final repo = await AppRepository.init(db);

      await repo.addStarredQuestion(
        StarredQuestion(
          id: 's-2',
          subject: 'Geometri',
          topic: 'Çokgenler',
          imagePaths: [starredImg],
          createdAt: DateTime(2026, 12, 6),
        ),
      );

      await tester.pumpWidget(
        AppRepositoryScope(
          repository: repo,
          child: MaterialApp(
            theme: buildAppTheme(repo.themeKey.value),
            home: const MistakeSolveScreen(mode: MistakeSolveMode.starred),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Yıldızlı Kasa Tekrarı'), findsOneWidget);
      expect(find.text('Çokgenler'), findsOneWidget);

      // Tap image card to open fullscreen viewer
      await tester.tap(find.text('Tam Ekran'));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenPhotoViewer), findsOneWidget);
    });
  });
}
