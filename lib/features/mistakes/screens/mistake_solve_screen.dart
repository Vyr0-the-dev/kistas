import 'dart:io';

import 'package:flutter/material.dart';
import 'package:kistas/core/models/question_entry.dart';
import 'package:kistas/core/models/starred_question.dart';
import 'package:kistas/core/repositories/app_repository.dart';
import 'package:kistas/core/services/media_store_service.dart';
import 'package:kistas/core/theme/app_colors.dart';
import 'package:kistas/core/widgets/delete_helpers.dart';
import 'package:kistas/core/widgets/full_screen_photo_viewer.dart';
import 'package:kistas/core/widgets/glass_panel.dart';
import 'package:kistas/core/widgets/in_app_notice.dart';
import '../widgets/gemini_question_solver_sheet.dart';

enum MistakeSolveMode { mistakes, starred }

class MistakeSolveScreen extends StatefulWidget {
  const MistakeSolveScreen({
    super.key,
    this.mode = MistakeSolveMode.mistakes,
  });

  final MistakeSolveMode mode;

  @override
  State<MistakeSolveScreen> createState() => _MistakeSolveScreenState();
}

class _MistakeSolveScreenState extends State<MistakeSolveScreen> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = AppRepositoryScope.of(context);
    final colors = AppColors.of(context);

    return ValueListenableBuilder<List<QuestionEntry>>(
      valueListenable: repository.questionEntries,
      builder: (context, entries, _) {
        return ValueListenableBuilder<List<StarredQuestion>>(
          valueListenable: repository.starredQuestions,
          builder: (context, starredStandalone, _) {
            return ValueListenableBuilder<Set<String>>(
              valueListenable: repository.starredMistakeKeys,
              builder: (context, starredKeys, _) {
                final items = widget.mode == MistakeSolveMode.mistakes
                    ? _buildUnsolvedMistakeItems(entries)
                    : _buildStarredItems(
                        entries,
                        starredStandalone,
                        starredKeys,
                      );

                final safeIndex =
                    items.isEmpty ? 0 : _currentIndex.clamp(0, items.length - 1);
                final isStarredMode = widget.mode == MistakeSolveMode.starred;

                return Scaffold(
                  backgroundColor: colors.background,
                  appBar: AppBar(
                    backgroundColor: Colors.transparent,
                    title: Text(
                      isStarredMode ? 'Yıldızlı Kasa Tekrarı' : 'Hata Çöz Modu',
                    ),
                    centerTitle: true,
                    actions: [
                      if (items.isNotEmpty)
                        IconButton(
                          tooltip: 'Kaydı Sil',
                          icon: Icon(Icons.delete_outline, color: colors.danger),
                          onPressed: () => _deleteItem(
                            items[safeIndex],
                            items.length,
                          ),
                        ),
                    ],
                  ),
                  body: items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  isStarredMode
                                      ? Icons.star_outline_rounded
                                      : Icons.check_circle_outline,
                                  size: 80,
                                  color: isStarredMode
                                      ? colors.warning
                                      : colors.success,
                                ),
                                const SizedBox(height: 20),
                                Text(
                                  isStarredMode
                                      ? 'Yıldızlı Kasada soru bulunmuyor.'
                                      : 'Tebrikler! Tüm hataları çözdün.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 28),
                                ElevatedButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('Geri Dön'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: LinearProgressIndicator(
                                        minHeight: 6,
                                        value: (safeIndex + 1) / items.length,
                                        backgroundColor: colors.subtleFill,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          isStarredMode
                                              ? colors.warning
                                              : colors.primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    '${safeIndex + 1} / ${items.length}',
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: PageView.builder(
                                controller: _pageController,
                                onPageChanged: (index) =>
                                    setState(() => _currentIndex = index),
                                itemCount: items.length,
                                itemBuilder: (context, index) {
                                  final item = items[index];
                                  final isStarred =
                                      item.sourceStarred != null ||
                                          (item.sourceMistake != null &&
                                              starredKeys.contains(
                                                AppRepository.mistakePhotoKey(
                                                  item.sourceMistake!.id,
                                                  item.primaryImagePath,
                                                ),
                                              ));
                                  return _SolveQuestionCard(
                                    item: item,
                                    isStarred: isStarred,
                                    onToggleStar: () => _toggleStar(
                                      context,
                                      repository,
                                      item,
                                    ),
                                    onSolveWithGemini: () =>
                                        showGeminiQuestionSolverSheet(
                                      context,
                                      imagePath: item.primaryImagePath,
                                      allImagePaths: item.imagePaths,
                                      subject: item.subject,
                                      topic: item.topic,
                                      bookName: item.bookName,
                                      note: item.note,
                                    ),
                                  );
                                },
                              ),
                            ),
                            _buildActions(items, safeIndex),
                          ],
                        ),
                );
              },
            );
          },
        );
      },
    );
  }

  List<_SolveItem> _buildUnsolvedMistakeItems(List<QuestionEntry> entries) {
    return entries
        .where((e) => e.imagePaths.isNotEmpty && !e.isSolved)
        .map(
          (e) => _SolveItem(
            subject: e.subject,
            topic: e.topic,
            bookName: e.bookName,
            note: e.note,
            imagePaths: e.imagePaths,
            primaryImageIndex: 0,
            sourceMistake: e,
          ),
        )
        .toList();
  }

  List<_SolveItem> _buildStarredItems(
    List<QuestionEntry> entries,
    List<StarredQuestion> standalone,
    Set<String> starredKeys,
  ) {
    final result = <_SolveItem>[];
    for (final q in standalone) {
      if (q.imagePaths.isEmpty) continue;
      result.add(
        _SolveItem(
          subject: q.subject,
          topic: q.topic,
          bookName: q.bookName,
          note: q.note,
          imagePaths: q.imagePaths,
          primaryImageIndex: 0,
          sourceStarred: q,
        ),
      );
    }
    for (final entry in entries) {
      for (var i = 0; i < entry.imagePaths.length; i++) {
        final path = entry.imagePaths[i];
        if (starredKeys
            .contains(AppRepository.mistakePhotoKey(entry.id, path))) {
          result.add(
            _SolveItem(
              subject: entry.subject,
              topic: entry.topic,
              bookName: entry.bookName,
              note: entry.note,
              imagePaths: entry.imagePaths,
              primaryImageIndex: i,
              sourceMistake: entry,
            ),
          );
        }
      }
    }
    return result;
  }

  Future<void> _toggleStar(
    BuildContext context,
    AppRepository repository,
    _SolveItem item,
  ) async {
    if (item.sourceMistake != null) {
      final nowStarred = await repository.toggleMistakePhotoStar(
        item.sourceMistake!.id,
        item.primaryImagePath,
      );
      if (!context.mounted) return;
      InAppNotice.show(
        context,
        nowStarred
            ? 'Yıldızlı Kasaya eklendi.'
            : 'Yıldızlı Kasadan çıkarıldı.',
      );
      return;
    }

    if (item.sourceStarred != null) {
      await deleteStarredQuestionWithUndo(context, item.sourceStarred!);
    }
  }

  Future<void> _deleteItem(_SolveItem item, int remainingBefore) async {
    var deleted = false;
    if (item.sourceStarred != null) {
      deleted =
          await deleteStarredQuestionWithUndo(context, item.sourceStarred!);
    } else if (item.sourceMistake != null) {
      deleted =
          await deleteQuestionEntryWithUndo(context, item.sourceMistake!);
    }

    if (deleted &&
        mounted &&
        _currentIndex >= remainingBefore - 1 &&
        _currentIndex > 0) {
      setState(() => _currentIndex = remainingBefore - 2);
    }
  }

  Widget _buildActions(List<_SolveItem> items, int safeIndex) {
    final colors = AppColors.of(context);
    final item = items[safeIndex];
    final isLast = safeIndex >= items.length - 1;
    final isStarredMode = widget.mode == MistakeSolveMode.starred;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => showGeminiQuestionSolverSheet(
                context,
                imagePath: item.primaryImagePath,
                allImagePaths: item.imagePaths,
                subject: item.subject,
                topic: item.topic,
                bookName: item.bookName,
                note: item.note,
              ),
              icon: Icon(Icons.auto_awesome_rounded, color: colors.primary),
              label: const Text('Gemini\'a Gönder ve Çözdür'),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.textPrimary,
                side: BorderSide(color: colors.primary.withValues(alpha: 0.5)),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    if (isStarredMode && safeIndex > 0) {
                      _pageController.previousPage(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeInOut,
                      );
                    } else if (isLast) {
                      _pageController.animateToPage(
                        0,
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeInOut,
                      );
                    } else {
                      _pageController.nextPage(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeInOut,
                      );
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    side: BorderSide(color: colors.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    isStarredMode
                        ? (safeIndex > 0 ? 'Önceki' : 'Başa Dön')
                        : (isLast ? 'Başa Dön' : 'Atla'),
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    if (isStarredMode) {
                      if (isLast) {
                        _pageController.animateToPage(
                          0,
                          duration: const Duration(milliseconds: 350),
                          curve: Curves.easeInOut,
                        );
                      } else {
                        _pageController.nextPage(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeInOut,
                        );
                      }
                    } else if (item.sourceMistake != null) {
                      _markSolved(item.sourceMistake!, items.length);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor:
                        isStarredMode ? colors.warning : colors.success,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    isStarredMode
                        ? (isLast ? 'Tekrarı Başlat' : 'Sonraki')
                        : 'Çözdüm!',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _markSolved(QuestionEntry entry, int remainingBefore) async {
    final repository = AppRepositoryScope.of(context);
    if (_currentIndex >= remainingBefore - 1 && _currentIndex > 0) {
      setState(() => _currentIndex = remainingBefore - 2);
    }
    await repository.markQuestionAsSolved(entry.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        ApiResponseSnackBar(message: 'Harika! Bir hata daha eksildi.'),
      );
    }
  }
}

class _SolveItem {
  const _SolveItem({
    required this.subject,
    required this.topic,
    required this.bookName,
    required this.note,
    required this.imagePaths,
    required this.primaryImageIndex,
    this.sourceMistake,
    this.sourceStarred,
  });

  final String subject;
  final String topic;
  final String bookName;
  final String note;
  final List<String> imagePaths;
  final int primaryImageIndex;
  final QuestionEntry? sourceMistake;
  final StarredQuestion? sourceStarred;

  String get primaryImagePath => imagePaths[primaryImageIndex];
}

class _SolveQuestionCard extends StatelessWidget {
  const _SolveQuestionCard({
    required this.item,
    required this.isStarred,
    required this.onToggleStar,
    required this.onSolveWithGemini,
  });

  final _SolveItem item;
  final bool isStarred;
  final VoidCallback onToggleStar;
  final VoidCallback onSolveWithGemini;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: GlassPanel(
        padding: const EdgeInsets.all(14),
        radius: BorderRadius.circular(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.subject.isEmpty ? 'Genel' : item.subject,
                        style: TextStyle(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (item.topic.isNotEmpty)
                        Text(
                          item.topic,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: isStarred
                      ? 'Yıldızlı Kasadan Çıkar'
                      : 'Yıldızlı Kasaya Ekle',
                  visualDensity: VisualDensity.compact,
                  onPressed: onToggleStar,
                  icon: Icon(
                    isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                    color: isStarred ? colors.warning : colors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: GestureDetector(
                onTap: () => FullScreenPhotoViewer.openFiles(
                  context,
                  paths: item.imagePaths,
                  initialIndex: item.primaryImageIndex,
                  title: item.topic.isEmpty
                      ? item.subject
                      : '${item.subject} • ${item.topic}',
                  caption: item.note.isNotEmpty ? item.note : item.bookName,
                  actionsBuilder: (viewerContext, activeIndex) => [
                    IconButton(
                      tooltip: 'Gemini ile Çöz',
                      icon: const Icon(
                        Icons.auto_awesome,
                        color: Colors.amberAccent,
                      ),
                      onPressed: () => showGeminiQuestionSolverSheet(
                        viewerContext,
                        imagePath: item.imagePaths[activeIndex],
                        allImagePaths: item.imagePaths,
                        subject: item.subject,
                        topic: item.topic,
                        bookName: item.bookName,
                        note: item.note,
                      ),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    color: Colors.black,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.file(
                          File(MediaStoreService.resolvePathSync(item.primaryImagePath)),
                          fit: BoxFit.contain,
                          cacheWidth: 900,
                          errorBuilder: (_, _, _) => Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.broken_image_outlined,
                                  size: 48,
                                  color: Colors.white54,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Görsel bulunamadı',
                                  style: TextStyle(color: colors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          right: 10,
                          bottom: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.fullscreen_rounded,
                                  color: Colors.white,
                                  size: 15,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  item.imagePaths.length > 1
                                      ? 'Tam Ekran (${item.imagePaths.length})'
                                      : 'Tam Ekran',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (item.note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                item.note,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ApiResponseSnackBar extends SnackBar {
  ApiResponseSnackBar({super.key, required String message})
      : super(
          content: Text(message),
          backgroundColor: Colors.green.withValues(alpha: 0.85),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        );
}
