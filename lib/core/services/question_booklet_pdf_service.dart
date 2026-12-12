import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'media_store_service.dart';

enum BookletLayout {
  grid2x2,
  grid2x3,
  list1x2,
}

extension BookletLayoutX on BookletLayout {
  String get label {
    switch (this) {
      case BookletLayout.grid2x2:
        return '2×2 (4 Soru)';
      case BookletLayout.grid2x3:
        return '2×3 (6 Soru)';
      case BookletLayout.list1x2:
        return '1×2 (Geniş)';
    }
  }

  String get subtitle {
    switch (this) {
      case BookletLayout.grid2x2:
        return 'Dengeli kitapçık • En ideal okunurluk';
      case BookletLayout.grid2x3:
        return 'Ekonomik çıktı • Sayfada daha fazla soru';
      case BookletLayout.list1x2:
        return 'Büyük şekil + geniş elle çözüm alanı';
    }
  }

  int get columns => this == BookletLayout.list1x2 ? 1 : 2;
  int get rows => this == BookletLayout.grid2x3 ? 3 : 2;
  int get perPage => columns * rows;
}

enum BookletOrder {
  bySubjectTopic,
  newestFirst,
  shuffled,
}

extension BookletOrderX on BookletOrder {
  String get label {
    switch (this) {
      case BookletOrder.bySubjectTopic:
        return 'Ders & Konu';
      case BookletOrder.newestFirst:
        return 'En Yeni';
      case BookletOrder.shuffled:
        return 'Karışık';
    }
  }
}

class BookletQuestionItem {
  const BookletQuestionItem({
    required this.subject,
    required this.topic,
    required this.imagePath,
    required this.createdAt,
    this.bookName = '',
    this.note = '',
    this.tags = const [],
    this.isStarred = false,
    this.isSolved = false,
  });

  final String subject;
  final String topic;
  final String imagePath;
  final DateTime createdAt;
  final String bookName;
  final String note;
  final List<String> tags;
  final bool isStarred;
  final bool isSolved;
}

class BookletOptions {
  const BookletOptions({
    required this.title,
    this.subtitle = '',
    this.studentName = '',
    this.layout = BookletLayout.grid2x2,
    this.order = BookletOrder.bySubjectTopic,
    this.includeAppendixKey = true,
    this.accentColorHex = 0x0F766E,
    this.shuffleSeed,
  });

  final String title;
  final String subtitle;
  final String studentName;
  final BookletLayout layout;
  final BookletOrder order;
  final bool includeAppendixKey;
  final int accentColorHex;
  final int? shuffleSeed;
}

class BookletBuildResult {
  const BookletBuildResult({
    required this.bytes,
    required this.questionCount,
    required this.pageCount,
    required this.missingImageCount,
  });

  final Uint8List bytes;
  final int questionCount;
  final int pageCount;
  final int missingImageCount;
}

class BookletFontBundle {
  const BookletFontBundle({required this.regular, required this.bold});

  final pw.Font regular;
  final pw.Font bold;

  static Future<BookletFontBundle> loadFromAssets() async {
    final regularData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
    return BookletFontBundle(
      regular: pw.Font.ttf(regularData),
      bold: pw.Font.ttf(boldData),
    );
  }
}

class QuestionBookletPdfService {
  static Future<BookletBuildResult> generatePdfBytes({
    required List<BookletQuestionItem> items,
    required BookletOptions options,
    BookletFontBundle? fonts,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('Kitapçık oluşturmak için en az bir soru gerekir.');
    }

    final resolvedFonts = fonts ?? await BookletFontBundle.loadFromAssets();
    final ordered = _orderItems(items, options.order, options.shuffleSeed);

    final loadedImages = <pw.MemoryImage?>[];
    var missingCount = 0;
    for (final item in ordered) {
      final img = await _loadEmbeddableImage(item.imagePath);
      if (img == null) missingCount++;
      loadedImages.add(img);
    }

    final accent = PdfColor.fromInt(0xFF000000 | options.accentColorHex);
    const inkPrimary = PdfColor.fromInt(0xFF0F172A);
    const inkSecondary = PdfColor.fromInt(0xFF475569);
    const inkMuted = PdfColor.fromInt(0xFF64748B);
    const borderLight = PdfColor.fromInt(0xFFCBD5E1);
    const surfaceTint = PdfColor.fromInt(0xFFF8FAFC);

    final theme = pw.ThemeData.withFont(
      base: resolvedFonts.regular,
      bold: resolvedFonts.bold,
    );

    final doc = pw.Document(
      title: options.title,
      author: options.studentName.isEmpty ? 'Kıstas' : options.studentName,
      creator: 'Kıstas',
      theme: theme,
    );

    final perPage = options.layout.perPage;
    final questionPages = (ordered.length / perPage).ceil();
    final totalPages = questionPages + (options.includeAppendixKey ? 1 : 0);
    final subjectCounts = _countSubjects(ordered);
    final dateLabel = _formatDate(DateTime.now());

    for (var pageIdx = 0; pageIdx < questionPages; pageIdx++) {
      final start = pageIdx * perPage;
      final end = math.min(start + perPage, ordered.length);
      final isFirstPage = pageIdx == 0;

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(26, 24, 26, 22),
          build: (_) {
            final pageSlice = <({int number, BookletQuestionItem item, pw.MemoryImage? image})>[
              for (var i = start; i < end; i++)
                (number: i + 1, item: ordered[i], image: loadedImages[i]),
            ];

            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                if (isFirstPage)
                  _buildFirstPageHeader(
                    options: options,
                    accent: accent,
                    inkPrimary: inkPrimary,
                    inkSecondary: inkSecondary,
                    borderLight: borderLight,
                    surfaceTint: surfaceTint,
                    totalQuestions: ordered.length,
                    dateLabel: dateLabel,
                    subjectSummary: subjectCounts,
                  )
                else
                  _buildRunningHeader(
                    title: options.title,
                    dateLabel: dateLabel,
                    accent: accent,
                    inkSecondary: inkSecondary,
                    borderLight: borderLight,
                  ),
                pw.SizedBox(height: isFirstPage ? 12 : 8),
                pw.Expanded(
                  child: _buildQuestionGrid(
                    slice: pageSlice,
                    layout: options.layout,
                    accent: accent,
                    inkPrimary: inkPrimary,
                    inkSecondary: inkSecondary,
                    inkMuted: inkMuted,
                    borderLight: borderLight,
                    surfaceTint: surfaceTint,
                  ),
                ),
                pw.SizedBox(height: 8),
                _buildFooter(
                  pageNumber: pageIdx + 1,
                  totalPages: totalPages,
                  inkMuted: inkMuted,
                  borderLight: borderLight,
                ),
              ],
            );
          },
        ),
      );
    }

    if (options.includeAppendixKey) {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(26, 24, 26, 26),
          header: (_) => _buildRunningHeader(
            title: '${options.title} — Soru Dizini & Not Anahtarı',
            dateLabel: dateLabel,
            accent: accent,
            inkSecondary: inkSecondary,
            borderLight: borderLight,
          ),
          footer: (ctx) => _buildFooter(
            pageNumber: questionPages + ctx.pageNumber,
            totalPages: questionPages + ctx.pagesCount,
            inkMuted: inkMuted,
            borderLight: borderLight,
          ),
          build: (_) => [
            pw.SizedBox(height: 10),
            pw.Text(
              'Kontrol Çizelgesi',
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: inkPrimary,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Wrap(
              spacing: 6,
              runSpacing: 6,
              children: List.generate(ordered.length, (i) {
                return pw.Container(
                  width: 44,
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 4,
                  ),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: borderLight, width: 0.7),
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        '${i + 1}',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: inkPrimary,
                        ),
                      ),
                      pw.Container(
                        width: 9,
                        height: 9,
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: inkMuted, width: 0.8),
                          borderRadius: pw.BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
            pw.SizedBox(height: 14),
            pw.Text(
              'Soru Dizini, Kaynaklar ve Notlar',
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: inkPrimary,
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Table(
              border: pw.TableBorder.all(color: borderLight, width: 0.6),
              columnWidths: const {
                0: pw.FixedColumnWidth(32),
                1: pw.FlexColumnWidth(2.2),
                2: pw.FlexColumnWidth(1.5),
                3: pw.FlexColumnWidth(3.0),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: surfaceTint),
                  children: [
                    _tableHeaderCell('#', inkPrimary),
                    _tableHeaderCell('Ders / Konu', inkPrimary),
                    _tableHeaderCell('Kaynak', inkPrimary),
                    _tableHeaderCell('Not / Etiket', inkPrimary),
                  ],
                ),
                for (var i = 0; i < ordered.length; i++)
                  _buildAppendixRow(
                    index: i + 1,
                    item: ordered[i],
                    inkPrimary: inkPrimary,
                    inkSecondary: inkSecondary,
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final bytes = await doc.save();
    return BookletBuildResult(
      bytes: bytes,
      questionCount: ordered.length,
      pageCount: totalPages,
      missingImageCount: missingCount,
    );
  }

  static Future<({File file, BookletBuildResult result})> generateAndSaveFile({
    required List<BookletQuestionItem> items,
    required BookletOptions options,
    BookletFontBundle? fonts,
  }) async {
    final result = await generatePdfBytes(
      items: items,
      options: options,
      fonts: fonts,
    );
    final dir = await getTemporaryDirectory();
    final safeSlug = _slugifyFilename(options.title);
    final stamp = DateTime.now();
    final datePart =
        '${stamp.year}-${stamp.month.toString().padLeft(2, '0')}-${stamp.day.toString().padLeft(2, '0')}';
    final file = File('${dir.path}/${safeSlug}_$datePart.pdf');
    await file.writeAsBytes(result.bytes, flush: true);
    return (file: file, result: result);
  }

  static List<BookletQuestionItem> _orderItems(
    List<BookletQuestionItem> items,
    BookletOrder order,
    int? shuffleSeed,
  ) {
    final copy = List<BookletQuestionItem>.from(items);
    switch (order) {
      case BookletOrder.bySubjectTopic:
        copy.sort((a, b) {
          final s = a.subject.toLowerCase().compareTo(b.subject.toLowerCase());
          if (s != 0) return s;
          final t = a.topic.toLowerCase().compareTo(b.topic.toLowerCase());
          if (t != 0) return t;
          return b.createdAt.compareTo(a.createdAt);
        });
        return copy;
      case BookletOrder.newestFirst:
        copy.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return copy;
      case BookletOrder.shuffled:
        copy.shuffle(math.Random(shuffleSeed));
        return copy;
    }
  }

  static String _countSubjects(List<BookletQuestionItem> items) {
    final counts = <String, int>{};
    for (final item in items) {
      final key = item.subject.trim().isEmpty ? 'Genel' : item.subject.trim();
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(5).map((e) => '${e.key} (${e.value})').join('  •  ');
  }

  static Future<pw.MemoryImage?> _loadEmbeddableImage(String path) async {
    try {
      final file = File(MediaStoreService.resolvePathSync(path));
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;

      if (_isJpegOrPng(bytes)) {
        return pw.MemoryImage(bytes);
      }

      // Convert WebP/other platform-decodable formats to PNG for PDF embedding
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1400);
      final frame = await codec.getNextFrame();
      final pngData =
          await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      if (pngData == null) return null;
      return pw.MemoryImage(pngData.buffer.asUint8List());
    } catch (e) {
      debugPrint('QuestionBookletPdfService: Image load failed ($path): $e');
      return null;
    }
  }

  static bool _isJpegOrPng(Uint8List bytes) {
    if (bytes.length < 4) return false;
    final isPng = bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    return isPng || isJpeg;
  }

  static pw.Widget _buildFirstPageHeader({
    required BookletOptions options,
    required PdfColor accent,
    required PdfColor inkPrimary,
    required PdfColor inkSecondary,
    required PdfColor borderLight,
    required PdfColor surfaceTint,
    required int totalQuestions,
    required String dateLabel,
    required String subjectSummary,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: surfaceTint,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: borderLight, width: 0.8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: pw.BoxDecoration(
                  color: accent,
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Text(
                  'KISTAS',
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: pw.Text(
                  options.title,
                  style: pw.TextStyle(
                    fontSize: 13.5,
                    fontWeight: pw.FontWeight.bold,
                    color: inkPrimary,
                  ),
                ),
              ),
              pw.Text(
                '$totalQuestions Soru  •  $dateLabel',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: accent,
                ),
              ),
            ],
          ),
          if (options.subtitle.isNotEmpty ||
              options.studentName.isNotEmpty ||
              subjectSummary.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Row(
              children: [
                if (options.studentName.isNotEmpty) ...[
                  pw.Text(
                    'Öğrenci: ${options.studentName}   |   ',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: inkPrimary,
                    ),
                  ),
                ],
                pw.Expanded(
                  child: pw.Text(
                    subjectSummary.isNotEmpty
                        ? subjectSummary
                        : options.subtitle,
                    style: pw.TextStyle(fontSize: 8.5, color: inkSecondary),
                    maxLines: 1,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static pw.Widget _buildRunningHeader({
    required String title,
    required String dateLabel,
    required PdfColor accent,
    required PdfColor inkSecondary,
    required PdfColor borderLight,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 5),
      decoration: pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: borderLight, width: 0.7),
        ),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: accent,
            ),
          ),
          pw.Text(
            dateLabel,
            style: pw.TextStyle(fontSize: 8.5, color: inkSecondary),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildQuestionGrid({
    required List<({int number, BookletQuestionItem item, pw.MemoryImage? image})>
        slice,
    required BookletLayout layout,
    required PdfColor accent,
    required PdfColor inkPrimary,
    required PdfColor inkSecondary,
    required PdfColor inkMuted,
    required PdfColor borderLight,
    required PdfColor surfaceTint,
  }) {
    final rows = layout.rows;
    final cols = layout.columns;
    const gap = 10.0;

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        for (var r = 0; r < rows; r++) ...[
          if (r > 0) pw.SizedBox(height: gap),
          pw.Expanded(
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < cols; c++) ...[
                  if (c > 0) pw.SizedBox(width: gap),
                  pw.Expanded(
                    child: _buildCellOrEmpty(
                      indexInSlice: r * cols + c,
                      slice: slice,
                      isWideLayout: layout == BookletLayout.list1x2,
                      accent: accent,
                      inkPrimary: inkPrimary,
                      inkSecondary: inkSecondary,
                      inkMuted: inkMuted,
                      borderLight: borderLight,
                      surfaceTint: surfaceTint,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  static pw.Widget _buildCellOrEmpty({
    required int indexInSlice,
    required List<({int number, BookletQuestionItem item, pw.MemoryImage? image})>
        slice,
    required bool isWideLayout,
    required PdfColor accent,
    required PdfColor inkPrimary,
    required PdfColor inkSecondary,
    required PdfColor inkMuted,
    required PdfColor borderLight,
    required PdfColor surfaceTint,
  }) {
    if (indexInSlice >= slice.length) {
      return pw.SizedBox();
    }
    final entry = slice[indexInSlice];
    final item = entry.item;
    final headerText = [
      if (item.subject.trim().isNotEmpty) item.subject.trim(),
      if (item.topic.trim().isNotEmpty) item.topic.trim(),
    ].join(' • ');

    return pw.Container(
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: borderLight, width: 0.75),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            decoration: pw.BoxDecoration(
              color: surfaceTint,
              borderRadius: const pw.BorderRadius.vertical(
                top: pw.Radius.circular(5.5),
              ),
            ),
            child: pw.Row(
              children: [
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: pw.BoxDecoration(
                    color: accent,
                    borderRadius: pw.BorderRadius.circular(3.5),
                  ),
                  child: pw.Text(
                    '${entry.number}',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.SizedBox(width: 6),
                pw.Expanded(
                  child: pw.Text(
                    headerText.isEmpty ? 'Soru ${entry.number}' : headerText,
                    maxLines: 1,
                    style: pw.TextStyle(
                      fontSize: 8.2,
                      fontWeight: pw.FontWeight.bold,
                      color: inkPrimary,
                    ),
                  ),
                ),
                if (item.isStarred) ...[
                  pw.SizedBox(width: 4),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: pw.BoxDecoration(
                      color: const PdfColor.fromInt(0xFFFEF3C7),
                      borderRadius: pw.BorderRadius.circular(3),
                    ),
                    child: pw.Text(
                      'YILDIZLI',
                      style: pw.TextStyle(
                        fontSize: 6.5,
                        fontWeight: pw.FontWeight.bold,
                        color: const PdfColor.fromInt(0xFFB45309),
                      ),
                    ),
                  ),
                ],
                pw.SizedBox(width: 5),
                pw.Container(
                  width: 10,
                  height: 10,
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: inkMuted, width: 0.8),
                    borderRadius: pw.BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
          pw.Container(height: 0.6, color: borderLight),
          pw.Expanded(
            flex: isWideLayout ? 5 : 1,
            child: pw.Padding(
              padding: const pw.EdgeInsets.all(6),
              child: entry.image != null
                  ? pw.Center(
                      child: pw.Image(entry.image!, fit: pw.BoxFit.contain),
                    )
                  : pw.Center(
                      child: pw.Text(
                        'Görsel okunamadı',
                        style: pw.TextStyle(fontSize: 9, color: inkMuted),
                      ),
                    ),
            ),
          ),
          if (isWideLayout)
            pw.Expanded(
              flex: 2,
              child: pw.Container(
                margin: const pw.EdgeInsets.fromLTRB(8, 0, 8, 7),
                padding: const pw.EdgeInsets.all(6),
                decoration: pw.BoxDecoration(
                  borderRadius: pw.BorderRadius.circular(4),
                  border: pw.Border.all(
                    color: borderLight,
                    width: 0.5,
                    style: pw.BorderStyle.dashed,
                  ),
                ),
                child: pw.Align(
                  alignment: pw.Alignment.topLeft,
                  child: pw.Text(
                    'Çözüm Alanı',
                    style: pw.TextStyle(fontSize: 7.5, color: inkMuted),
                  ),
                ),
              ),
            )
          else if (item.bookName.trim().isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(7, 0, 7, 4),
              child: pw.Text(
                item.bookName.trim(),
                maxLines: 1,
                style: pw.TextStyle(fontSize: 7, color: inkSecondary),
              ),
            ),
        ],
      ),
    );
  }

  static pw.Widget _tableHeaderCell(String text, PdfColor color) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(5),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 8.5,
          fontWeight: pw.FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  static pw.TableRow _buildAppendixRow({
    required int index,
    required BookletQuestionItem item,
    required PdfColor inkPrimary,
    required PdfColor inkSecondary,
  }) {
    final subjectTopic = [
      if (item.subject.trim().isNotEmpty) item.subject.trim(),
      if (item.topic.trim().isNotEmpty) item.topic.trim(),
    ].join(' • ');
    final noteParts = <String>[
      if (item.tags.isNotEmpty) '[${item.tags.join(', ')}]',
      if (item.note.trim().isNotEmpty) item.note.trim(),
    ];

    return pw.TableRow(
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.all(5),
          child: pw.Text(
            '$index',
            style: pw.TextStyle(
              fontSize: 8.2,
              fontWeight: pw.FontWeight.bold,
              color: inkPrimary,
            ),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.all(5),
          child: pw.Text(
            subjectTopic.isEmpty ? 'Genel' : subjectTopic,
            style: pw.TextStyle(fontSize: 8.2, color: inkPrimary),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.all(5),
          child: pw.Text(
            item.bookName.trim().isEmpty ? '—' : item.bookName.trim(),
            style: pw.TextStyle(fontSize: 8, color: inkSecondary),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.all(5),
          child: pw.Text(
            noteParts.isEmpty ? '—' : noteParts.join(' '),
            style: pw.TextStyle(fontSize: 8, color: inkSecondary),
          ),
        ),
      ],
    );
  }

  static pw.Widget _buildFooter({
    required int pageNumber,
    required int totalPages,
    required PdfColor inkMuted,
    required PdfColor borderLight,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(top: 5),
      decoration: pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(color: borderLight, width: 0.6),
        ),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Kıstas • Kişisel Tekrar Kitapçığı',
            style: pw.TextStyle(fontSize: 8, color: inkMuted),
          ),
          pw.Text(
            'Sayfa $pageNumber / $totalPages',
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: inkMuted,
            ),
          ),
        ],
      ),
    );
  }

  static String _formatDate(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year}';

  static String _slugifyFilename(String raw) {
    final mapped = raw
        .replaceAll('İ', 'i')
        .replaceAll('I', 'i')
        .replaceAll('ı', 'i')
        .replaceAll('ğ', 'g')
        .replaceAll('Ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('Ü', 'u')
        .replaceAll('ş', 's')
        .replaceAll('Ş', 's')
        .replaceAll('ö', 'o')
        .replaceAll('Ö', 'o')
        .replaceAll('ç', 'c')
        .replaceAll('Ç', 'c')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return mapped.isEmpty ? 'kistas_kitapcik' : mapped;
  }
}
