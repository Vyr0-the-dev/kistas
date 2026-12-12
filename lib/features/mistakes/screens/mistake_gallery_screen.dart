import 'dart:io';

import 'package:flutter/material.dart';

import 'package:kistas/core/models/question_entry.dart';
import 'package:kistas/core/models/starred_question.dart';
import 'package:kistas/core/repositories/app_repository.dart';
import 'package:kistas/core/services/media_store_service.dart';
import 'package:kistas/core/services/platform_media_picker.dart';
import 'package:kistas/core/theme/app_colors.dart';
import 'package:kistas/core/theme/subject_colors.dart';
import 'package:kistas/core/widgets/delete_helpers.dart';
import 'package:kistas/core/widgets/desktop_page_frame.dart';
import 'package:kistas/core/widgets/full_screen_photo_viewer.dart';
import 'package:kistas/core/widgets/glass_panel.dart';
import 'package:kistas/core/widgets/in_app_notice.dart';
import 'package:kistas/features/questions/screens/entry_wizard_screen.dart';
import '../widgets/booklet_export_sheet.dart';
import '../widgets/gemini_question_solver_sheet.dart';
import '../widgets/starred_question_sheet.dart';
import 'mistake_solve_screen.dart';

enum MistakeVaultTab { mistakes, starred }

class MistakeGalleryScreen extends StatefulWidget {
  const MistakeGalleryScreen({
    super.key,
    this.topicFilter,
    this.initialTab = MistakeVaultTab.mistakes,
  });

  final String? topicFilter;
  final MistakeVaultTab initialTab;

  @override
  State<MistakeGalleryScreen> createState() => _MistakeGalleryScreenState();
}

class _MistakeGalleryScreenState extends State<MistakeGalleryScreen> {
  late MistakeVaultTab _activeTab;
  String? _selectedTopic;
  bool _showAllPhotos = false;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _selectedTopic = widget.topicFilter;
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
                final mistakeItems = _buildMistakeItems(entries);
                final starredItems = _buildStarredItems(
                  entries,
                  starredStandalone,
                  starredKeys,
                );
                final activeItems = _activeTab == MistakeVaultTab.mistakes
                    ? mistakeItems
                    : starredItems;

                final titleText = _selectedTopic ??
                    (_activeTab == MistakeVaultTab.mistakes
                        ? 'Hata Defteri'
                        : 'Yıldızlı Kasa');

                final canNavigateBack = (_selectedTopic != null &&
                        widget.topicFilter == null) ||
                    Navigator.of(context).canPop();

                return Scaffold(
                  backgroundColor: colors.background,
                  appBar: AppBar(
                    backgroundColor: Colors.transparent,
                    title: Text(titleText),
                    centerTitle: !canNavigateBack &&
                        MediaQuery.of(context).size.width >= 900
                        ? false
                        : true,
                    automaticallyImplyLeading: false,
                    leading: canNavigateBack
                        ? IconButton(
                            icon: const Icon(Icons.arrow_back),
                            onPressed: () {
                              if (_selectedTopic != null &&
                                  widget.topicFilter == null) {
                                setState(() => _selectedTopic = null);
                              } else {
                                Navigator.pop(context);
                              }
                            },
                          )
                        : null,
                    actions: [
                      if (mistakeItems.isNotEmpty || starredItems.isNotEmpty)
                        IconButton(
                          tooltip: 'PDF Kitapçık Oluştur',
                          icon: Icon(
                            Icons.picture_as_pdf_outlined,
                            color: colors.primary,
                          ),
                          onPressed: () => showQuestionBookletPdfSheet(
                            context,
                            initialSource:
                                _activeTab == MistakeVaultTab.starred
                                    ? BookletSourceFilter.starredOnly
                                    : BookletSourceFilter.unsolvedMistakes,
                            initialTopic: _selectedTopic,
                          ),
                        ),
                      IconButton(
                        tooltip: _activeTab == MistakeVaultTab.mistakes
                            ? 'Hata Çöz Modu'
                            : 'Yıldızlı Kasa Tekrarı',
                        icon: Icon(
                          Icons.auto_awesome_motion,
                          color: _activeTab == MistakeVaultTab.mistakes
                              ? colors.success
                              : colors.warning,
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => MistakeSolveScreen(
                              mode: _activeTab == MistakeVaultTab.mistakes
                                  ? MistakeSolveMode.mistakes
                                  : MistakeSolveMode.starred,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  body: DesktopPageFrame(
                    maxWidth: 1120,
                    child: Column(
                      children: [
                        if (_selectedTopic == null)
                          _buildVaultTabBar(
                            colors,
                            mistakeCount: mistakeItems.length,
                            starredCount: starredItems.length,
                          ),
                        if (_selectedTopic == null && activeItems.isNotEmpty)
                          _buildViewModeStrip(colors, activeItems.length),
                        Expanded(
                          child: activeItems.isEmpty
                              ? _buildEmptyState(context, colors)
                              : (_selectedTopic != null || _showAllPhotos)
                                  ? _buildPhotoGrid(
                                      context,
                                      repository,
                                      activeItems,
                                      starredKeys,
                                    )
                                  : _buildTopicDeck(colors, activeItems),
                        ),
                      ],
                    ),
                  ),
                  floatingActionButton: FloatingActionButton.extended(
                    onPressed: () => _activeTab == MistakeVaultTab.mistakes
                        ? _addNewMistake(context)
                        : _addNewStarred(context),
                    backgroundColor: _activeTab == MistakeVaultTab.mistakes
                        ? colors.primary
                        : colors.warning,
                    foregroundColor: Colors.white,
                    icon: Icon(
                      _activeTab == MistakeVaultTab.mistakes
                          ? Icons.add_a_photo_outlined
                          : Icons.star_rounded,
                    ),
                    label: Text(
                      _activeTab == MistakeVaultTab.mistakes
                          ? 'Hata Ekle'
                          : 'Kasaya Ekle',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  List<_VaultPhotoItem> _buildMistakeItems(List<QuestionEntry> entries) {
    final items = <_VaultPhotoItem>[];
    for (final entry in entries) {
      for (var i = 0; i < entry.imagePaths.length; i++) {
        items.add(
          _VaultPhotoItem(
            uid: 'mistake_${entry.id}_$i',
            subject: entry.subject,
            topic: entry.topic,
            bookName: entry.bookName,
            note: entry.note,
            tags: entry.errorTags,
            imagePath: entry.imagePaths[i],
            allImagePaths: entry.imagePaths,
            imageIndex: i,
            createdAt: entry.createdAt,
            sourceMistake: entry,
          ),
        );
      }
    }
    return items;
  }

  List<_VaultPhotoItem> _buildStarredItems(
    List<QuestionEntry> entries,
    List<StarredQuestion> standalone,
    Set<String> starredKeys,
  ) {
    final items = <_VaultPhotoItem>[];

    for (final q in standalone) {
      for (var i = 0; i < q.imagePaths.length; i++) {
        items.add(
          _VaultPhotoItem(
            uid: 'starred_${q.id}_$i',
            subject: q.subject,
            topic: q.topic,
            bookName: q.bookName,
            note: q.note,
            tags: q.tags,
            imagePath: q.imagePaths[i],
            allImagePaths: q.imagePaths,
            imageIndex: i,
            createdAt: q.createdAt,
            sourceStarred: q,
          ),
        );
      }
    }

    for (final entry in entries) {
      for (var i = 0; i < entry.imagePaths.length; i++) {
        final path = entry.imagePaths[i];
        if (starredKeys
            .contains(AppRepository.mistakePhotoKey(entry.id, path))) {
          items.add(
            _VaultPhotoItem(
              uid: 'starred_mistake_${entry.id}_$i',
              subject: entry.subject,
              topic: entry.topic,
              bookName: entry.bookName,
              note: entry.note,
              tags: entry.errorTags,
              imagePath: path,
              allImagePaths: entry.imagePaths,
              imageIndex: i,
              createdAt: entry.createdAt,
              sourceMistake: entry,
            ),
          );
        }
      }
    }

    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  Widget _buildVaultTabBar(
    AppColorsExtension colors, {
    required int mistakeCount,
    required int starredCount,
  }) {
    final isWide = MediaQuery.of(context).size.width >= 720;
    final bar = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _VaultSegmentButton(
              label: 'Hata Defteri',
              count: mistakeCount,
              icon: Icons.collections_bookmark_outlined,
              selected: _activeTab == MistakeVaultTab.mistakes,
              activeColor: colors.primary,
              onTap: () => setState(() {
                _activeTab = MistakeVaultTab.mistakes;
                _selectedTopic = widget.topicFilter;
              }),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _VaultSegmentButton(
              label: 'Yıldızlı Kasa',
              count: starredCount,
              icon: Icons.star_rounded,
              selected: _activeTab == MistakeVaultTab.starred,
              activeColor: colors.warning,
              onTap: () => setState(() {
                _activeTab = MistakeVaultTab.starred;
                _selectedTopic = widget.topicFilter;
              }),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: isWide
          ? Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: bar,
              ),
            )
          : bar,
    );
  }

  Widget _buildViewModeStrip(AppColorsExtension colors, int totalPhotos) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          Text(
            '$totalPhotos fotoğraf',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          ChoiceChip(
            label: const Text('Konular'),
            selected: !_showAllPhotos,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            selectedColor: colors.primary.withValues(alpha: 0.16),
            backgroundColor: colors.subtleFill,
            side: BorderSide(
              color: !_showAllPhotos ? colors.primary : colors.border,
            ),
            labelStyle: TextStyle(
              color: !_showAllPhotos ? colors.primary : colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
            onSelected: (_) => setState(() => _showAllPhotos = false),
          ),
          const SizedBox(width: 6),
          ChoiceChip(
            label: const Text('Tümü'),
            selected: _showAllPhotos,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            selectedColor: colors.primary.withValues(alpha: 0.16),
            backgroundColor: colors.subtleFill,
            side: BorderSide(
              color: _showAllPhotos ? colors.primary : colors.border,
            ),
            labelStyle: TextStyle(
              color: _showAllPhotos ? colors.primary : colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
            onSelected: (_) => setState(() => _showAllPhotos = true),
          ),
        ],
      ),
    );
  }

  Widget _buildTopicDeck(AppColorsExtension colors, List<_VaultPhotoItem> items) {
    final topicGroups = <String, List<_VaultPhotoItem>>{};
    for (final item in items) {
      topicGroups.putIfAbsent(item.topic, () => []).add(item);
    }

    final topics = topicGroups.keys.toList()..sort();

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 920
            ? 4
            : (constraints.maxWidth >= 620 ? 3 : 2);
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            childAspectRatio: 1.05,
          ),
          itemCount: topics.length,
          itemBuilder: (context, index) {
        final topic = topics[index];
        final group = topicGroups[topic]!;
        final first = group.first;
        final subjectStyle =
            SubjectColors.of(first.subject, isDark: colors.isDark);

        return GestureDetector(
          onTap: () => setState(() => _selectedTopic = topic),
          child: GlassPanel(
            padding: EdgeInsets.zero,
            radius: BorderRadius.circular(22),
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Opacity(
                      opacity: colors.isDark ? 0.22 : 0.16,
                      child: Image.file(
                        File(MediaStoreService.resolvePathSync(first.imagePath)),
                        fit: BoxFit.cover,
                        cacheWidth: 320,
                        errorBuilder: (_, _, _) => Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: subjectStyle.tint,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: subjectStyle.border),
                        ),
                        child: Text(
                          first.subject.isEmpty ? 'Genel' : first.subject,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: subjectStyle.accent,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        topic.isEmpty ? 'Konusuz' : topic,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${group.length} Soru',
                        style: TextStyle(
                          color: _activeTab == MistakeVaultTab.starred
                              ? colors.warning
                              : colors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
        );
      },
    );
  }

  Widget _buildPhotoGrid(
    BuildContext context,
    AppRepository repository,
    List<_VaultPhotoItem> allItems,
    Set<String> starredKeys,
  ) {
    final filtered = _selectedTopic == null
        ? allItems
        : allItems.where((i) => i.topic == _selectedTopic).toList();

    if (filtered.isEmpty) {
      return _buildEmptyState(context, AppColors.of(context));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 920
            ? 4
            : (constraints.maxWidth >= 620 ? 3 : 2);
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 0.72,
          ),
          itemCount: filtered.length,
          itemBuilder: (context, index) {
            final item = filtered[index];
            final isStarred = item.sourceStarred != null ||
                (item.sourceMistake != null &&
                    starredKeys.contains(
                      AppRepository.mistakePhotoKey(
                        item.sourceMistake!.id,
                        item.imagePath,
                      ),
                    ));
            return _VaultPhotoCard(
              item: item,
              isStarred: isStarred,
              onOpenDetail: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _QuestionPhotoDetailScreen(item: item),
                ),
              ),
              onOpenFullScreen: () => _openItemFullScreen(context, item),
              onToggleStar: () => _handleToggleStar(context, repository, item),
            );
          },
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context, AppColorsExtension colors) {
    final isStarredTab = _activeTab == MistakeVaultTab.starred;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: (isStarredTab ? colors.warning : colors.primary)
                    .withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isStarredTab
                    ? Icons.star_outline_rounded
                    : Icons.image_not_supported_outlined,
                size: 38,
                color: isStarredTab ? colors.warning : colors.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isStarredTab
                  ? 'Yıldızlı Kasa henüz boş'
                  : 'Henüz hatalı soru kaydetmedin',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isStarredTab
                  ? 'Sınavda çıkabilecek kaliteli soruları buraya ekle ya da Hata Defterindeki önemli soruları yıldızla.'
                  : 'Yapamadığın soruların fotoğrafını çekip ekle; tam ekran incele veya Gemini ile adım adım çözdür.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 22),
            ElevatedButton.icon(
              onPressed: () => isStarredTab
                  ? _addNewStarred(context)
                  : _addNewMistake(context),
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isStarredTab ? colors.warning : colors.primary,
                foregroundColor: Colors.white,
              ),
              icon: Icon(
                isStarredTab ? Icons.star_rounded : Icons.add_a_photo_outlined,
              ),
              label: Text(
                isStarredTab ? 'Yıldızlı Soru Ekle' : 'Fotoğraf Ekle',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleToggleStar(
    BuildContext context,
    AppRepository repository,
    _VaultPhotoItem item,
  ) async {
    if (item.sourceMistake != null) {
      final entry = item.sourceMistake!;
      final nowStarred =
          await repository.toggleMistakePhotoStar(entry.id, item.imagePath);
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

  Future<void> _addNewMistake(BuildContext context) async {
    final repo = AppRepositoryScope.of(context);
    final persistedPath = await PlatformMediaPicker.pickSingleImage(
      context,
      mediaStore: repo.mediaStore,
    );
    if (persistedPath == null || !context.mounted) return;

    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryWizardScreen(
          type: EntryType.question,
          initialImagePath: persistedPath,
        ),
      ),
    );
  }

  Future<void> _addNewStarred(BuildContext context) async {
    final created = await showAddStarredQuestionSheet(
      context,
      initialTopic: _selectedTopic,
    );
    if (created != null && context.mounted) {
      InAppNotice.show(context, 'Soru Yıldızlı Kasaya kaydedildi.');
    }
  }
}

void _openItemFullScreen(BuildContext context, _VaultPhotoItem item) {
  FullScreenPhotoViewer.openFiles(
    context,
    paths: item.allImagePaths,
    initialIndex: item.imageIndex,
    title: item.topic.isEmpty ? item.subject : '${item.subject} • ${item.topic}',
    caption: item.note.isNotEmpty ? item.note : item.bookName,
    actionsBuilder: (viewerContext, activeIndex) {
      final activePath = item.allImagePaths[activeIndex];
      return [
        IconButton(
          tooltip: 'Gemini ile Çöz',
          icon: const Icon(Icons.auto_awesome, color: Colors.amberAccent),
          onPressed: () => showGeminiQuestionSolverSheet(
            viewerContext,
            imagePath: activePath,
            allImagePaths: item.allImagePaths,
            subject: item.subject,
            topic: item.topic,
            bookName: item.bookName,
            note: item.note,
          ),
        ),
      ];
    },
  );
}

class _VaultSegmentButton extends StatelessWidget {
  const _VaultSegmentButton({
    required this.label,
    required this.count,
    required this.icon,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  final String label;
  final int count;
  final IconData icon;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: selected
              ? activeColor.withValues(alpha: colors.isDark ? 0.22 : 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? activeColor.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? activeColor : colors.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? activeColor : colors.textSecondary,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? activeColor.withValues(alpha: 0.2)
                    : colors.subtleFill,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  color: selected ? activeColor : colors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VaultPhotoItem {
  const _VaultPhotoItem({
    required this.uid,
    required this.subject,
    required this.topic,
    required this.bookName,
    required this.note,
    required this.tags,
    required this.imagePath,
    required this.allImagePaths,
    required this.imageIndex,
    required this.createdAt,
    this.sourceMistake,
    this.sourceStarred,
  });

  final String uid;
  final String subject;
  final String topic;
  final String bookName;
  final String note;
  final List<String> tags;
  final String imagePath;
  final List<String> allImagePaths;
  final int imageIndex;
  final DateTime createdAt;
  final QuestionEntry? sourceMistake;
  final StarredQuestion? sourceStarred;

  bool get isSolved => sourceMistake?.isSolved ?? false;
  bool get isStandaloneStarred => sourceStarred != null;
}

class _VaultPhotoCard extends StatelessWidget {
  const _VaultPhotoCard({
    required this.item,
    required this.isStarred,
    required this.onOpenDetail,
    required this.onOpenFullScreen,
    required this.onToggleStar,
  });

  final _VaultPhotoItem item;
  final bool isStarred;
  final VoidCallback onOpenDetail;
  final VoidCallback onOpenFullScreen;
  final VoidCallback onToggleStar;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final subjectStyle = SubjectColors.of(item.subject, isDark: colors.isDark);

    return GestureDetector(
      onTap: onOpenDetail,
      child: GlassPanel(
        padding: EdgeInsets.zero,
        radius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: item.uid,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(18),
                      ),
                      child: Image.file(
                        File(MediaStoreService.resolvePathSync(item.imagePath)),
                        fit: BoxFit.cover,
                        cacheWidth: 420,
                        errorBuilder: (_, _, _) => Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (item.isSolved)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.success.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'Çözüldü',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: GestureDetector(
                      onTap: onToggleStar,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.52),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isStarred
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          size: 18,
                          color: isStarred ? Colors.amber : Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: GestureDetector(
                      onTap: onOpenFullScreen,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.56),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.fullscreen_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.subject.isEmpty ? 'Genel' : item.subject,
                    style: TextStyle(
                      color: subjectStyle.accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.topic.isEmpty
                        ? _formatDate(item.createdAt)
                        : item.topic,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _formatDate(item.createdAt),
                    style: TextStyle(color: colors.textMuted, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) => '${date.day}.${date.month}.${date.year}';
}

class _QuestionPhotoDetailScreen extends StatefulWidget {
  const _QuestionPhotoDetailScreen({required this.item});

  final _VaultPhotoItem item;

  @override
  State<_QuestionPhotoDetailScreen> createState() =>
      _QuestionPhotoDetailScreenState();
}

class _QuestionPhotoDetailScreenState
    extends State<_QuestionPhotoDetailScreen> {
  late _VaultPhotoItem _item;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
  }

  @override
  Widget build(BuildContext context) {
    final repository = AppRepositoryScope.of(context);
    final colors = AppColors.of(context);
    final subjectStyle = SubjectColors.of(_item.subject, isDark: colors.isDark);

    return ValueListenableBuilder<Set<String>>(
      valueListenable: repository.starredMistakeKeys,
      builder: (context, starredKeys, _) {
        final isStarred = _item.isStandaloneStarred ||
            (_item.sourceMistake != null &&
                starredKeys.contains(
                  AppRepository.mistakePhotoKey(
                    _item.sourceMistake!.id,
                    _item.imagePath,
                  ),
                ));

        return Scaffold(
          backgroundColor: colors.background,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            title: Text(
              _item.topic.isEmpty ? _item.subject : _item.topic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                tooltip: isStarred
                    ? 'Yıldızlı Kasadan Çıkar'
                    : 'Yıldızlı Kasaya Ekle',
                icon: Icon(
                  isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                  color: isStarred ? colors.warning : colors.textSecondary,
                ),
                onPressed: () => _toggleStar(context, repository),
              ),
              if (_item.sourceStarred != null)
                IconButton(
                  tooltip: 'Düzenle',
                  icon: Icon(Icons.edit_outlined, color: colors.textSecondary),
                  onPressed: () async {
                    final updated = await showAddStarredQuestionSheet(
                      context,
                      existing: _item.sourceStarred,
                    );
                    if (updated != null && mounted) {
                      final safeIdx = _item.imageIndex
                          .clamp(0, updated.imagePaths.length - 1);
                      setState(() {
                        _item = _VaultPhotoItem(
                          uid: _item.uid,
                          subject: updated.subject,
                          topic: updated.topic,
                          bookName: updated.bookName,
                          note: updated.note,
                          tags: updated.tags,
                          imagePath: updated.imagePaths[safeIdx],
                          allImagePaths: updated.imagePaths,
                          imageIndex: safeIdx,
                          createdAt: updated.createdAt,
                          sourceStarred: updated,
                        );
                      });
                    }
                  },
                ),
              IconButton(
                tooltip: 'Sil',
                icon: Icon(Icons.delete_outline, color: colors.danger),
                onPressed: () => _deleteItem(context),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
            children: [
              GestureDetector(
                onTap: () => _openItemFullScreen(context, _item),
                child: GlassPanel(
                  padding: EdgeInsets.zero,
                  radius: BorderRadius.circular(22),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: SizedBox(
                      height: 310,
                      width: double.infinity,
                      child: ColoredBox(
                        color: Colors.black,
                        child: Stack(
                          fit: StackFit.expand,
                          alignment: Alignment.center,
                          children: [
                            Hero(
                              tag: _item.uid,
                              child: Image.file(
                                File(MediaStoreService.resolvePathSync(_item.imagePath)),
                                fit: BoxFit.contain,
                                width: double.infinity,
                                height: double.infinity,
                                errorBuilder: (_, _, _) => const Padding(
                                  padding: EdgeInsets.all(36),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.broken_image_outlined,
                                        color: Colors.white54,
                                        size: 48,
                                      ),
                                      SizedBox(height: 8),
                                      Text(
                                        'Görsel bulunamadı',
                                        style: TextStyle(color: Colors.white70),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            right: 12,
                            bottom: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.fullscreen_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                  SizedBox(width: 5),
                                  Text(
                                    'Tam Ekran',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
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
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () => showGeminiQuestionSolverSheet(
                  context,
                  imagePath: _item.imagePath,
                  allImagePaths: _item.allImagePaths,
                  subject: _item.subject,
                  topic: _item.topic,
                  bookName: _item.bookName,
                  note: _item.note,
                ),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('Gemini\'a Gönder ve Çözdür'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _openItemFullScreen(context, _item),
                      icon: const Icon(Icons.fullscreen_rounded),
                      label: const Text('Tam Ekran'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  if (_item.sourceMistake != null && !_item.isSolved) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          await repository
                              .markQuestionAsSolved(_item.sourceMistake!.id);
                          if (!context.mounted) return;
                          InAppNotice.show(
                            context,
                            'Soru çözüldü olarak işaretlendi.',
                          );
                          Navigator.of(context).pop();
                        },
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Çözdüm'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.success,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              GlassPanel(
                padding: const EdgeInsets.all(16),
                radius: BorderRadius.circular(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _DetailChip(
                          label: _item.subject.isEmpty ? 'Genel' : _item.subject,
                          color: subjectStyle.accent,
                        ),
                        if (isStarred)
                          _DetailChip(
                            label: 'Yıldızlı Kasa',
                            color: colors.warning,
                            icon: Icons.star_rounded,
                          ),
                        if (_item.isSolved)
                          _DetailChip(
                            label: 'Çözüldü',
                            color: colors.success,
                            icon: Icons.check_rounded,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _item.topic.isEmpty ? 'Konusuz' : _item.topic,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Kaynak: ${_item.bookName.isEmpty ? "Belirtilmedi" : _item.bookName}',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    if (_item.tags.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _item.tags
                            .map(
                              (tag) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.subtleFill,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: colors.border),
                                ),
                                child: Text(
                                  tag,
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    if (_item.note.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.subtleFill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _item.note,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _toggleStar(
    BuildContext context,
    AppRepository repository,
  ) async {
    if (_item.sourceMistake != null) {
      final nowStarred = await repository.toggleMistakePhotoStar(
        _item.sourceMistake!.id,
        _item.imagePath,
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

    if (_item.sourceStarred != null) {
      final deleted =
          await deleteStarredQuestionWithUndo(context, _item.sourceStarred!);
      if (deleted && context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  Future<void> _deleteItem(BuildContext context) async {
    if (_item.sourceStarred != null) {
      final deleted =
          await deleteStarredQuestionWithUndo(context, _item.sourceStarred!);
      if (deleted && context.mounted) {
        Navigator.of(context).pop();
      }
      return;
    }

    if (_item.sourceMistake != null) {
      final deleted =
          await deleteQuestionEntryWithUndo(context, _item.sourceMistake!);
      if (deleted && context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }
}

class _DetailChip extends StatelessWidget {
  const _DetailChip({
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
