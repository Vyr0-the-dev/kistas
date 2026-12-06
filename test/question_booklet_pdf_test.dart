import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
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
import 'package:kistas/core/services/question_booklet_pdf_service.dart';
import 'package:kistas/core/theme/app_theme.dart';
import 'package:kistas/features/mistakes/screens/mistake_gallery_screen.dart';

final Uint8List _kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _PdfTestDatabaseService extends DatabaseService {
  final List<QuestionEntity> _questions = [];

  @override
  Future<void> init() async {}

  @override
  Future<List<QuestionEntity>> getAllQuestions() async => [..._questions];

  @override
  Future<void> addQuestion(QuestionEntity entity) async {
    _questions.removeWhere((q) => q.originalId == entity.originalId);
    _questions.add(entity);
  }

  @override
  Future<List<MockExamEntity>> getAllMockExams() async => [];
  @override
  Future<List<TopicEntity>> getAllTopics() async => [];
  @override
  Future<List<FlashcardEntity>> getAllFlashcards() async => [];
  @override
  Future<List<NotificationEntity>> getAllNotifications() async => [];
}

Future<BookletFontBundle> _loadLocalFonts() async {
  final regBytes =
      await File('assets/fonts/Roboto-Regular.ttf').readAsBytes();
  final boldBytes =
      await File('assets/fonts/Roboto-Bold.ttf').readAsBytes();
  return BookletFontBundle(
    regular: pw.Font.ttf(ByteData.sublistView(regBytes)),
    bold: pw.Font.ttf(ByteData.sublistView(boldBytes)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QuestionBookletPdfService', () {
    late Directory tempDir;
    late String img1;
    late String img2;
    late BookletFontBundle fonts;

    setUpAll(() async {
      tempDir = await Directory.systemTemp.createTemp('kistas_pdf_test_');
      img1 = '${tempDir.path}/q1.png';
      img2 = '${tempDir.path}/q2.png';
      await File(img1).writeAsBytes(_kTinyPng, flush: true);
      await File(img2).writeAsBytes(_kTinyPng, flush: true);
      fonts = await _loadLocalFonts();
    });

    tearDownAll(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('generates valid multi-page PDF with Turkish characters and appendix key', () async {
      final items = [
        for (var i = 0; i < 5; i++)
          BookletQuestionItem(
            subject: i.isEven ? 'Geometri' : 'Türkçe',
            topic: i.isEven ? 'Üçgende Açı & Çember' : 'Paragraf Öğesi',
            bookName: '3D Yayınları',
            note: 'Şekildeki ek çizime dikkat: ğ ş ı İ ö ü ç',
            tags: const ['Sınavda Çıkar', 'Ek Çizim'],
            imagePath: i.isEven ? img1 : img2,
            createdAt: DateTime(2026, 12, 6, 10, i),
            isStarred: i.isEven,
          ),
      ];

      final result = await QuestionBookletPdfService.generatePdfBytes(
        items: items,
        options: const BookletOptions(
          title: 'Yıldızlı Kasa Tekrar Kitapçığı — Çağdaş Öğrenci',
          studentName: 'Furkan',
          layout: BookletLayout.grid2x2,
          order: BookletOrder.bySubjectTopic,
          includeAppendixKey: true,
        ),
        fonts: fonts,
      );

      expect(result.questionCount, 5);
      // 5 questions at 4/page => 2 question pages + 1 appendix page = 3
      expect(result.pageCount, 3);
      expect(result.missingImageCount, 0);
      expect(result.bytes.length, greaterThan(1000));
      expect(ascii.decode(result.bytes.sublist(0, 5)), '%PDF-');
    });

    test('handles 1x2 and 2x3 layouts and tolerates missing image files gracefully', () async {
      final items = [
        BookletQuestionItem(
          subject: 'Fizik',
          topic: 'Optik',
          imagePath: img1,
          createdAt: DateTime(2026, 12, 6),
        ),
        BookletQuestionItem(
          subject: 'Kimya',
          topic: 'Gazlar',
          imagePath: '${tempDir.path}/does_not_exist.png',
          createdAt: DateTime(2026, 12, 6),
        ),
      ];

      final wide = await QuestionBookletPdfService.generatePdfBytes(
        items: items,
        options: const BookletOptions(
          title: 'Geniş Çözüm Testi',
          layout: BookletLayout.list1x2,
          includeAppendixKey: false,
        ),
        fonts: fonts,
      );

      expect(wide.pageCount, 1);
      expect(wide.missingImageCount, 1);
      expect(ascii.decode(wide.bytes.sublist(0, 5)), '%PDF-');

      final compact = await QuestionBookletPdfService.generatePdfBytes(
        items: items,
        options: const BookletOptions(
          title: 'Ekonomik Test',
          layout: BookletLayout.grid2x3,
          order: BookletOrder.shuffled,
          shuffleSeed: 42,
          includeAppendixKey: false,
        ),
        fonts: fonts,
      );

      expect(compact.pageCount, 1);
      expect(compact.missingImageCount, 1);
    });

    testWidgets('MistakeGalleryScreen exposes PDF Kitapçık action and opens export sheet', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = _PdfTestDatabaseService();
      await db.init();
      final repo = await AppRepository.init(db);

      await repo.addQuestionEntry(
        QuestionEntry(
          id: 'm-pdf-1',
          bookName: 'Orijinal',
          subject: 'Geometri',
          topic: 'Üçgenler',
          correct: 4,
          wrong: 1,
          blank: 0,
          minutes: 10,
          note: 'Dik indir',
          createdAt: DateTime(2026, 12, 6),
          imagePaths: [img1],
        ),
      );
      await repo.addStarredQuestion(
        StarredQuestion(
          id: 's-pdf-1',
          subject: 'Matematik',
          topic: 'Türev',
          imagePaths: [img2],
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

      await tester.tap(find.byTooltip('PDF Kitapçık Oluştur'));
      await tester.pumpAndSettle();

      expect(find.text('PDF Test Kitapçığı Oluştur'), findsOneWidget);
      expect(find.text('2×2 (4 Soru)'), findsOneWidget);
      expect(find.text('2×3 (6 Soru)'), findsOneWidget);
      expect(find.text('1×2 (Geniş)'), findsOneWidget);
      expect(find.text('PDF Oluştur ve Paylaş / Yazdır'), findsOneWidget);
    });
  });
}
