import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/models/exam_profile.dart';
import '../../../core/models/mock_exam.dart';
import '../../../core/models/question_entry.dart';
import '../../../core/models/starred_question.dart';
import '../../../core/models/study_schedule_block.dart';
import '../../../core/models/topic_summary.dart';
import '../../../core/repositories/app_repository.dart';
import '../../../core/services/media_store_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/platform_media_picker.dart';
import '../../../core/sync/lan_sync_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/subject_colors.dart';
import '../../../core/widgets/delete_helpers.dart';
import '../../../core/widgets/full_screen_photo_viewer.dart';
import '../../../core/widgets/glass_panel.dart';
import '../../../core/widgets/in_app_notice.dart';
import '../../curriculum/screens/curriculum_hub_screen.dart';
import '../../mistakes/screens/mistake_gallery_screen.dart';
import '../../mistakes/widgets/booklet_export_sheet.dart';
import '../../questions/screens/entry_wizard_screen.dart';
import '../../questions/screens/focus_timer_screen.dart';
import '../../schedule/screens/weekly_schedule_screen.dart';
import '../../schedule/widgets/schedule_sheets.dart';
import '../../sync/screens/pc_sync_screen.dart';
import 'main_screen.dart';
import 'streak_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _platform = MethodChannel('com.kistas.app/alarm');
  static Timer? _globalTimer;

  int _rangeIndex = 0; // 0: Bugün, 1: Hafta, 2: 30 Gün
  int _lastSetMinutes = 25;
  int _selectedScheduleWeekday = DateTime.now().weekday;

  @override
  Widget build(BuildContext context) {
    final repository = AppRepositoryScope.of(context);
    final lanSync = AppRepositoryScope.syncOf(context);
    final colors = AppColors.of(context);
    final isDesktop =
        MediaQuery.of(context).size.width >= MainScreen.desktopBreakpoint;

    return SafeArea(
      child: ValueListenableBuilder<List<QuestionEntry>>(
        valueListenable: repository.questionEntries,
        builder: (context, questionEntries, _) {
          return ValueListenableBuilder<List<MockExam>>(
            valueListenable: repository.mockExams,
            builder: (context, mockExams, _) {
              return ValueListenableBuilder<int>(
                valueListenable: repository.dailyGoal,
                builder: (context, dailyGoal, _) {
                  if (isDesktop) {
                    return _buildDesktopCanvas(
                      context,
                      repository: repository,
                      colors: colors,
                      questionEntries: questionEntries,
                      mockExams: mockExams,
                      dailyGoal: dailyGoal,
                    );
                  }
                  return _buildMobileCanvas(
                    context,
                    repository: repository,
                    lanSync: lanSync,
                    colors: colors,
                    questionEntries: questionEntries,
                    mockExams: mockExams,
                    dailyGoal: dailyGoal,
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildDesktopCanvas(
    BuildContext context, {
    required AppRepository repository,
    required AppColorsExtension colors,
    required List<QuestionEntry> questionEntries,
    required List<MockExam> mockExams,
    required int dailyGoal,
  }) {
    final now = DateTime.now();
    final todayQuestions = _filterQuestionsByRange(questionEntries, 0);
    final yesterdayQuestions = questionEntries
        .where((e) => _isSameDay(e.createdAt, now.subtract(const Duration(days: 1))))
        .toList();
    final weeklyQuestions = _filterQuestionsByRange(questionEntries, 1);

    final todaySolved = _totalQuestions(todayQuestions);
    final yesterdaySolved = _totalQuestions(yesterdayQuestions);
    final solvedDelta = todaySolved - yesterdaySolved;
    final weeklySolved = _totalQuestions(weeklyQuestions);
    final weeklyAccuracy = _overallAccuracy(weeklyQuestions);
    final streak = repository.calculateCurrentStreak();

    final sortedExams = [...mockExams]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final latestExam = sortedExams.isEmpty ? null : sortedExams.last;
    final previousExam =
        sortedExams.length >= 2 ? sortedExams[sortedExams.length - 2] : null;
    final latestDelta = (latestExam != null && previousExam != null)
        ? latestExam.totalNet - previousExam.totalNet
        : null;

    final currentMonday = StudyScheduleBlock.mondayOf(now);
    final weekKey = StudyScheduleBlock.weekKeyFor(currentMonday);
    final activity = _buildActivity(context, questionEntries, mockExams);

    return ValueListenableBuilder<List<ExamProfile>>(
      valueListenable: repository.examProfiles,
      builder: (context, profiles, _) {
        return ValueListenableBuilder<DateTime>(
          valueListenable: repository.examDate,
          builder: (context, fallbackDate, _) {
            final target = _pickUpcomingCountdown(profiles, fallbackDate);
            final daysLeft = target.date.difference(now).inDays;
            final subtitle = daysLeft > 0
                ? '${target.label} hedefine $daysLeft gün kaldı — bugün $todaySolved/$dailyGoal soru tamamlandı.'
                : 'Bugün $todaySolved/$dailyGoal soru tamamlandı.';

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 36),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Editorial Header (zero eyebrow/kicker)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _formatDesktopEditorialDate(now),
                                  style: AppTypography.editorial(
                                    color: colors.textPrimary,
                                    fontSize: 30,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                InkWell(
                                  onTap: () => _pickCountdownDate(
                                    context,
                                    repository,
                                    target.profile,
                                    target.date,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Text(
                                    subtitle,
                                    style: AppTypography.ui(
                                      color: colors.textSecondary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          OutlinedButton.icon(
                            onPressed: () =>
                                _pasteOrPickQuestionImage(context, repository),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: colors.surface,
                              foregroundColor: colors.textPrimary,
                              side: BorderSide(color: colors.border),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                            ),
                            icon: Icon(
                              Icons.content_paste_rounded,
                              size: 16,
                              color: colors.primary,
                            ),
                            label: const Text('Ctrl+V ile soru ekle'),
                          ),
                          const SizedBox(width: 8),
                          _HeaderIconButton(
                            icon: colors.isDark
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                            tooltip: colors.isDark
                                ? 'Gündüz Moduna Geç'
                                : 'Gece Moduna Geç',
                            onTap: repository.toggleLightDarkTheme,
                          ),
                          const SizedBox(width: 8),
                          ValueListenableBuilder(
                            valueListenable: repository.notifications,
                            builder: (context, notifs, _) {
                              return _HeaderIconButton(
                                icon: Icons.notifications_none_rounded,
                                tooltip: 'Bildirimler',
                                showBadge: notifs.any((n) => n.unread),
                                onTap: () => _showNotificationsSheet(
                                  context,
                                  repository,
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Divider(color: colors.border, height: 1),
                      const SizedBox(height: 16),

                      // Hairline-divided 4-column KPI strip (no card chrome)
                      IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: _EditorialKpiCell(
                                value: '$todaySolved / $dailyGoal',
                                label: 'Günlük soru hedefi',
                                accentText: solvedDelta > 0
                                    ? '+$solvedDelta dün'
                                    : (todaySolved >= dailyGoal
                                        ? 'Hedef tamam'
                                        : '${max(0, dailyGoal - todaySolved)} kaldı'),
                                accentColor: colors.primary,
                              ),
                            ),
                            VerticalDivider(
                              color: colors.border,
                              width: 28,
                              thickness: 1,
                            ),
                            Expanded(
                              child: _EditorialKpiCell(
                                value: latestExam == null
                                    ? '—'
                                    : latestExam.totalNet.toStringAsFixed(2),
                                label: 'Son deneme neti',
                                accentText: latestDelta == null
                                    ? (latestExam == null
                                        ? 'Deneme bekleniyor'
                                        : latestExam.examType)
                                    : '${latestDelta >= 0 ? '+' : ''}${latestDelta.toStringAsFixed(2)} ${latestDelta >= 0 ? 'artış' : 'fark'}',
                                accentColor: latestDelta != null && latestDelta < 0
                                    ? colors.danger
                                    : colors.primary,
                              ),
                            ),
                            VerticalDivider(
                              color: colors.border,
                              width: 28,
                              thickness: 1,
                            ),
                            Expanded(
                              child: _EditorialKpiCell(
                                value: weeklyAccuracy == null
                                    ? '—'
                                    : '%${(weeklyAccuracy * 100).toStringAsFixed(1)}',
                                label: 'Haftalık doğruluk',
                                accentText: '$weeklySolved soru',
                                accentColor: colors.primary,
                              ),
                            ),
                            VerticalDivider(
                              color: colors.border,
                              width: 28,
                              thickness: 1,
                            ),
                            Expanded(
                              child: InkWell(
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const StreakDetailScreen(),
                                  ),
                                ),
                                borderRadius: BorderRadius.circular(8),
                                child: _EditorialKpiCell(
                                  value: '$streak gün',
                                  label: 'Kesintisiz seri',
                                  accentText: streak > 0
                                      ? 'Aktif ritim'
                                      : 'Bugün başla',
                                  accentColor: colors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Divider(color: colors.border, height: 1),
                      const SizedBox(height: 22),

                      // Onboarding banner when no curriculum topics loaded yet
                      ValueListenableBuilder<List<TopicSummary>>(
                        valueListenable: repository.userTopics,
                        builder: (context, topics, _) {
                          if (topics.isNotEmpty) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 20),
                            child: _SetupCurriculumBanner(
                              onOpenHub: () => Navigator.of(
                                context,
                                rootNavigator: true,
                              ).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const CurriculumHubScreen(),
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                      // Two-column main editorial body
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Left 62%: Deneme Net Seyri + Yıldızlı Hata Defteri
                          Expanded(
                            flex: 62,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Deneme Net Seyri',
                                        style: AppTypography.editorial(
                                          color: colors.textPrimary,
                                          fontSize: 20,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.primarySoft,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        sortedExams.isEmpty
                                            ? 'Hazır'
                                            : 'Son ${min(sortedExams.length, 7)} Deneme',
                                        style: AppTypography.ui(
                                          color: colors.primary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    16,
                                    16,
                                    12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: colors.border),
                                  ),
                                  child: _NetTrendChart(
                                    exams: sortedExams,
                                    height: 188,
                                    onAddExam: () => Navigator.of(
                                      context,
                                      rootNavigator: true,
                                    ).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => const EntryWizardScreen(
                                          type: EntryType.mockExam,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 24),
                                ValueListenableBuilder<List<StarredQuestion>>(
                                  valueListenable: repository.starredQuestions,
                                  builder: (context, starredList, _) {
                                    return ValueListenableBuilder<Set<String>>(
                                      valueListenable:
                                          repository.starredMistakeKeys,
                                      builder: (context, _, _) {
                                        final vaultItems = _collectVaultPreviews(
                                          repository,
                                          questionEntries,
                                          starredList,
                                        );
                                        return Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    'Yıldızlı Hata Defteri',
                                                    style:
                                                        AppTypography.editorial(
                                                      color: colors.textPrimary,
                                                      fontSize: 20,
                                                    ),
                                                  ),
                                                ),
                                                TextButton(
                                                  onPressed: () =>
                                                      _openBookletOrGallery(
                                                    context,
                                                    repository,
                                                    vaultItems.isNotEmpty,
                                                  ),
                                                  child: const Text(
                                                    'PDF Kitapçık →',
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 10),
                                            _DesktopVaultPreviewRow(
                                              items: vaultItems,
                                              onOpenGallery: () =>
                                                  Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      const MistakeGalleryScreen(),
                                                ),
                                              ),
                                              onPasteQuestion: () =>
                                                  _pasteOrPickQuestionImage(
                                                context,
                                                repository,
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    );
                                  },
                                ),
                                if (activity.isNotEmpty) ...[
                                  const SizedBox(height: 24),
                                  _ActivitySection(
                                    activity: activity,
                                    onShowAll: () => _showActivitySheet(
                                      context,
                                      questionEntries,
                                      mockExams,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 22),

                          // Right 38%: Bugünün Akışı (real weeklySchedule)
                          Expanded(
                            flex: 38,
                            child: ValueListenableBuilder<
                                List<StudyScheduleBlock>>(
                              valueListenable: repository.weeklySchedule,
                              builder: (context, _, _) {
                                final dayBlocks = repository.scheduleForDay(
                                  _selectedScheduleWeekday,
                                  weekMonday: currentMonday,
                                );
                                final dayCounts = {
                                  for (var d = DateTime.monday;
                                      d <= DateTime.sunday;
                                      d++)
                                    d: repository
                                        .scheduleForDay(
                                          d,
                                          weekMonday: currentMonday,
                                        )
                                        .length,
                                };
                                return ValueListenableBuilder<
                                    List<StarredQuestion>>(
                                  valueListenable: repository.starredQuestions,
                                  builder: (context, _, _) {
                                    return _DesktopFlowPanel(
                                      selectedWeekday: _selectedScheduleWeekday,
                                      todayWeekday: now.weekday,
                                      dayBlocks: dayBlocks,
                                      dayCounts: dayCounts,
                                      weekKey: weekKey,
                                      starredCount:
                                          repository.totalStarredPhotoCount,
                                      onSelectWeekday: (day) => setState(
                                        () => _selectedScheduleWeekday = day,
                                      ),
                                      onToggleBlock: (id) => repository
                                          .toggleScheduleBlockCompleted(
                                        id,
                                        weekKey: weekKey,
                                        weekday: _selectedScheduleWeekday,
                                      ),
                                      onAddBlock: () async {
                                        final savedDay =
                                            await showScheduleBlockEditorSheet(
                                          context,
                                          repository,
                                          weekday: _selectedScheduleWeekday,
                                          weekMonday: currentMonday,
                                        );
                                        if (savedDay != null && mounted) {
                                          setState(
                                            () => _selectedScheduleWeekday =
                                                savedDay,
                                          );
                                        }
                                      },
                                      onEditBlock: (block) async {
                                        final savedDay =
                                            await showScheduleBlockEditorSheet(
                                          context,
                                          repository,
                                          weekday: block.weekday,
                                          weekMonday: currentMonday,
                                          existing: block,
                                        );
                                        if (savedDay != null && mounted) {
                                          setState(
                                            () => _selectedScheduleWeekday =
                                                savedDay,
                                          );
                                        }
                                      },
                                      onCopyBlock: (block) =>
                                          showCopyScheduleBlockSheet(
                                        context,
                                        repository,
                                        source: block,
                                        currentWeekMonday: currentMonday,
                                      ),
                                      onOpenVideo: (block) =>
                                          openScheduleVideoUrl(
                                        context,
                                        block.videoUrl,
                                        title: block.topic.isNotEmpty
                                            ? block.topic
                                            : block.subject,
                                        subtitle: block.subject,
                                        note: block.note,
                                      ),
                                      onOpenPdfAction: () =>
                                          _openBookletOrGallery(
                                        context,
                                        repository,
                                        repository.totalStarredPhotoCount > 0,
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMobileCanvas(
    BuildContext context, {
    required AppRepository repository,
    required LanSyncService lanSync,
    required AppColorsExtension colors,
    required List<QuestionEntry> questionEntries,
    required List<MockExam> mockExams,
    required int dailyGoal,
  }) {
    final filteredQuestions = _filterQuestionsByRange(
      questionEntries,
      _rangeIndex,
    );
    final filteredExams = _filterExamsByRange(mockExams, _rangeIndex);
    final rangeSolved = _totalQuestions(filteredQuestions);
    final rangeGoal = _rangeGoal(dailyGoal, _rangeIndex);
    final rangeLabel = _rangeIndex == 0
        ? 'Bugün'
        : _rangeIndex == 1
            ? '7 Gün'
            : '30 Gün';
    final avgNet = _averageNet(filteredExams);
    final accuracy = _overallAccuracy(filteredQuestions);
    final isEmpty = questionEntries.isEmpty && mockExams.isEmpty;
    final activity = _buildActivity(context, filteredQuestions, filteredExams);
    final unsolvedMistakes = questionEntries
        .where((e) => e.imagePaths.isNotEmpty && !e.isSolved)
        .length;
    final sortedExams = [...mockExams]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: ValueListenableBuilder<String>(
            valueListenable: repository.userName,
            builder: (context, name, _) {
              return ValueListenableBuilder(
                valueListenable: repository.notifications,
                builder: (context, notifs, _) {
                  return ValueListenableBuilder<int>(
                    valueListenable: repository.syncMeta.version,
                    builder: (context, _, _) {
                      return ValueListenableBuilder<List<ExamProfile>>(
                        valueListenable: repository.examProfiles,
                        builder: (context, profiles, _) {
                          return ValueListenableBuilder<DateTime>(
                            valueListenable: repository.examDate,
                            builder: (context, fallbackDate, _) {
                              final target = _pickUpcomingCountdown(
                                profiles,
                                fallbackDate,
                              );
                              final daysLeft = target.date
                                  .difference(DateTime.now())
                                  .inDays;
                              final isPaired =
                                  repository.syncMeta.pairedPeer != null;
                              return _MobileEditorialHeader(
                                dateLabel: _formatMobileEditorialDate(
                                  DateTime.now(),
                                ),
                                countdownLabel: target.label,
                                daysLeft: daysLeft,
                                rangeIndex: _rangeIndex,
                                hasUnreadNotifications:
                                    notifs.any((n) => n.unread),
                                isDark: colors.isDark,
                                isPeerPaired: isPaired,
                                onRangeChange: (i) =>
                                    setState(() => _rangeIndex = i),
                                onTapCountdown: () => _pickCountdownDate(
                                  context,
                                  repository,
                                  target.profile,
                                  target.date,
                                ),
                                onOpenSync: () => Navigator.of(
                                  context,
                                  rootNavigator: true,
                                ).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const PcSyncScreen(),
                                  ),
                                ),
                                onToggleTheme: repository.toggleLightDarkTheme,
                                onOpenNotifications: () =>
                                    _showNotificationsSheet(
                                  context,
                                  repository,
                                ),
                              );
                            },
                          );
                        },
                      );
                    },
                  );
                },
              );
            },
          ),
        ),

        // Onboarding banner only when no subjects/topics exist yet
        SliverToBoxAdapter(
          child: ValueListenableBuilder<List<TopicSummary>>(
            valueListenable: repository.userTopics,
            builder: (context, topics, _) {
              if (topics.isNotEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: _SetupCurriculumBanner(
                  onOpenHub: () => Navigator.of(
                    context,
                    rootNavigator: true,
                  ).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CurriculumHubScreen(),
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        // BLOCK 1: Clean Editorial Daily Progress Card (no nested cards)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
            child: ValueListenableBuilder<Map<String, int>>(
              valueListenable: repository.aiGoalTargets,
              builder: (context, aiTargets, _) {
                final streak = repository.calculateCurrentStreak();
                final latestExam =
                    sortedExams.isEmpty ? null : sortedExams.last;
                final prevExam = sortedExams.length >= 2
                    ? sortedExams[sortedExams.length - 2]
                    : null;
                final latestDelta = (latestExam != null && prevExam != null)
                    ? latestExam.totalNet - prevExam.totalNet
                    : null;

                return _DailyHeroCard(
                  streak: streak,
                  solved: rangeSolved,
                  goal: rangeGoal,
                  rangeLabel: rangeLabel,
                  accuracy: accuracy,
                  latestNet: latestExam?.totalNet ?? avgNet,
                  latestNetDelta: latestDelta,
                  isEmpty: isEmpty,
                  aiTargetCount: aiTargets.isEmpty
                      ? null
                      : aiTargets.values.fold<int>(0, (a, b) => a + b),
                  onTapStreak: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const StreakDetailScreen(),
                    ),
                  ),
                  onQuickAdd: () => _openEntry(context),
                  onOpenAiGoals: () => MainScreen.switchTab(context, 4),
                );
              },
            ),
          ),
        ),

        // BLOCK 1.5: Deneme Net Seyri (shown when user has mock exams)
        if (sortedExams.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Deneme Net Seyri',
                    style: AppTypography.editorial(
                      color: colors.textPrimary,
                      fontSize: 20,
                    ),
                  ),
                  const SizedBox(height: 10),
                  GlassPanel(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                    radius: BorderRadius.circular(16),
                    child: _NetTrendChart(
                      exams: sortedExams,
                      height: 150,
                      onAddExam: () => _openEntry(context),
                    ),
                  ),
                ],
              ),
            ),
          ),

        // BLOCK 2: Study Schedule ("Ders Programı" preserved for test + workflow parity)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
            child: ValueListenableBuilder<List<StudyScheduleBlock>>(
              valueListenable: repository.weeklySchedule,
              builder: (context, _, _) {
                final now = DateTime.now();
                final currentMonday = StudyScheduleBlock.mondayOf(now);
                final weekKey = StudyScheduleBlock.weekKeyFor(currentMonday);
                final dayBlocks = repository.scheduleForDay(
                  _selectedScheduleWeekday,
                  weekMonday: currentMonday,
                );
                final dayCounts = {
                  for (var d = DateTime.monday; d <= DateTime.sunday; d++)
                    d: repository
                        .scheduleForDay(d, weekMonday: currentMonday)
                        .length,
                };
                return _TodayScheduleCard(
                  selectedWeekday: _selectedScheduleWeekday,
                  todayWeekday: now.weekday,
                  dayBlocks: dayBlocks,
                  dayCounts: dayCounts,
                  weekKey: weekKey,
                  onSelectWeekday: (day) =>
                      setState(() => _selectedScheduleWeekday = day),
                  onToggleBlock: (id) => repository.toggleScheduleBlockCompleted(
                    id,
                    weekKey: weekKey,
                    weekday: _selectedScheduleWeekday,
                  ),
                  onAddBlock: () async {
                    final savedDay = await showScheduleBlockEditorSheet(
                      context,
                      repository,
                      weekday: _selectedScheduleWeekday,
                      weekMonday: currentMonday,
                    );
                    if (savedDay != null && mounted) {
                      setState(() => _selectedScheduleWeekday = savedDay);
                    }
                  },
                  onEditBlock: (block) async {
                    final savedDay = await showScheduleBlockEditorSheet(
                      context,
                      repository,
                      weekday: block.weekday,
                      weekMonday: currentMonday,
                      existing: block,
                    );
                    if (savedDay != null && mounted) {
                      setState(() => _selectedScheduleWeekday = savedDay);
                    }
                  },
                  onCopyBlock: (block) => showCopyScheduleBlockSheet(
                    context,
                    repository,
                    source: block,
                    currentWeekMonday: currentMonday,
                  ),
                  onOpenVideo: (url) => openScheduleVideoUrl(context, url),
                  onOpenImages: (block) => openScheduleImageGallery(
                    context,
                    block.imagePaths,
                    block.subject,
                  ),
                  onOpenFullSchedule: () => _openWeeklySchedule(
                    context,
                    initialWeekday: _selectedScheduleWeekday,
                  ),
                );
              },
            ),
          ),
        ),

        // BLOCK 3: Compact Study Tools Row (Focus Timer + Mistake Notebook)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: ValueListenableBuilder<int>(
              valueListenable: repository.focusRemaining,
              builder: (context, focusRemaining, _) {
                return ValueListenableBuilder<bool>(
                  valueListenable: repository.focusRunning,
                  builder: (context, focusRunning, _) {
                    return ValueListenableBuilder(
                      valueListenable: repository.starredQuestions,
                      builder: (context, _, _) {
                        return ValueListenableBuilder(
                          valueListenable: repository.starredMistakeKeys,
                          builder: (context, _, _) {
                            return _StudyToolsRow(
                              remainingSeconds: focusRemaining,
                              timerRunning: focusRunning,
                              unsolvedMistakes: unsolvedMistakes,
                              starredCount: repository.totalStarredPhotoCount,
                              onTapTimer: () => _showFocusTimerSheet(
                                context,
                                repository,
                              ),
                              onToggleTimer: () {
                                if (focusRunning) {
                                  _pauseFocusTimer(repository);
                                } else {
                                  _startFocusTimer(repository);
                                  _openFocusTimerScreen(repository);
                                }
                              },
                              onOpenMistakes: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const MistakeGalleryScreen(),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ),

        // BLOCK 4: Recent Activity (tap detail + delete with Undo)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _ActivitySection(
              activity: activity,
              onShowAll: () => _showActivitySheet(
                context,
                questionEntries,
                mockExams,
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 100)),
      ],
    );
  }

  Future<void> _pasteOrPickQuestionImage(
    BuildContext context,
    AppRepository repository,
  ) async {
    String? ref;
    if (PlatformMediaPicker.supportsClipboardPaste) {
      ref = await PlatformMediaPicker.pasteImageFromClipboard(
        mediaStore: repository.mediaStore,
      );
    }
    if (!context.mounted) return;
    ref ??= await PlatformMediaPicker.pickSingleImage(
      context,
      mediaStore: repository.mediaStore,
    );
    if (ref == null || !context.mounted) return;
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryWizardScreen(
          type: EntryType.question,
          initialImagePath: ref,
        ),
      ),
    );
  }

  void _openBookletOrGallery(
    BuildContext context,
    AppRepository repository,
    bool hasVaultItems,
  ) {
    if (!hasVaultItems) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const MistakeGalleryScreen()),
      );
      return;
    }
    showQuestionBookletPdfSheet(
      context,
      initialSource: BookletSourceFilter.starredOnly,
    );
  }

  void _openEntry(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => const EntryWizardScreen(type: EntryType.question),
      ),
    );
  }

  void _openWeeklySchedule(BuildContext context, {int? initialWeekday}) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => WeeklyScheduleScreen(initialWeekday: initialWeekday),
      ),
    );
  }

  Future<void> _pickCountdownDate(
    BuildContext context,
    AppRepository repository,
    ExamProfile? profile,
    DateTime currentDate,
  ) async {
    final now = DateTime.now();
    final initial = currentDate.isBefore(now) ? now : currentDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
      helpText: profile != null
          ? '${profile.name} Sınav Tarihi'
          : 'Hedef Sınav Tarihi',
    );
    if (picked == null) return;
    if (profile != null) {
      await repository.upsertExamProfile(profile.copyWith(examDate: picked));
    } else {
      await repository.setExamDate(picked);
    }
    if (context.mounted) {
      InAppNotice.show(context, 'Sınav tarihi güncellendi.');
    }
  }

  Future<void> _invokeAlarmSafe(String method) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      await _platform.invokeMethod(method);
    } on MissingPluginException {
      // Ignored on hosts without native alarm channel.
    } catch (e) {
      debugPrint('HomeScreen: Alarm channel error ($method): $e');
    }
  }

  void _startFocusTimer(AppRepository repository) {
    if (repository.focusRunning.value) return;
    repository.focusRunning.value = true;

    if (repository.focusRemaining.value > 5) {
      NotificationService.scheduleFocusEnd(repository.focusRemaining.value);
    }

    _globalTimer?.cancel();
    _globalTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (repository.focusRemaining.value <= 1) {
        timer.cancel();
        repository.focusRunning.value = false;
        repository.focusRemaining.value = 0;
        _invokeAlarmSafe('play');
        NotificationService.showFocusEndNotification();
        return;
      }
      repository.focusRemaining.value -= 1;
    });
  }

  void _pauseFocusTimer(AppRepository repository) {
    _globalTimer?.cancel();
    NotificationService.cancelFocusEnd();
    _invokeAlarmSafe('stop');
    repository.focusRunning.value = false;
  }

  void _resetFocusTimer(AppRepository repository) {
    _globalTimer?.cancel();
    NotificationService.cancelFocusEnd();
    _invokeAlarmSafe('stop');
    repository.focusRunning.value = false;
    repository.focusRemaining.value = _lastSetMinutes * 60;
  }

  void _setFocusDuration(AppRepository repository, int minutes) {
    _globalTimer?.cancel();
    NotificationService.cancelFocusEnd();
    _invokeAlarmSafe('stop');
    _lastSetMinutes = minutes;
    repository.focusRunning.value = false;
    repository.focusRemaining.value = minutes * 60;
  }

  void _openFocusTimerScreen(AppRepository repository) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => FocusTimerScreen(
          remainingSeconds: repository.focusRemaining,
          running: repository.focusRunning,
          onPause: () => _pauseFocusTimer(repository),
          onResume: () => _startFocusTimer(repository),
          onReset: () => _resetFocusTimer(repository),
        ),
      ),
    );
  }

  void _showFocusTimerSheet(BuildContext context, AppRepository repository) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = AppColors.of(sheetContext);
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final minutes =
                max(1, (repository.focusRemaining.value / 60).round());
            return SafeArea(
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Odak Zamanlayıcı',
                      style: AppTypography.editorial(
                        color: colors.textPrimary,
                        fontSize: 20,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _formatTimer(repository.focusRemaining.value),
                      style: AppTypography.mono(
                        color: colors.primary,
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: colors.primary,
                        inactiveTrackColor: colors.subtleFill,
                        thumbColor: colors.primary,
                      ),
                      child: Slider(
                        value: minutes.toDouble(),
                        min: 1,
                        max: 120,
                        divisions: 119,
                        label: '$minutes dk',
                        onChanged: (value) {
                          setSheetState(() {
                            _setFocusDuration(repository, value.round());
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [15, 25, 30, 45, 60, 90]
                          .map(
                            (preset) => ChoiceChip(
                              label: Text('$preset dk'),
                              selected: minutes == preset,
                              onSelected: (_) {
                                setSheetState(() {
                                  _setFocusDuration(repository, preset);
                                });
                              },
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            child: const Text('Kaydet'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              _startFocusTimer(repository);
                              Navigator.of(sheetContext).pop();
                              _openFocusTimerScreen(repository);
                            },
                            child: const Text('Başlat'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: repository.focusRunning.value
                                ? () => _pauseFocusTimer(repository)
                                : null,
                            child: const Text('Duraklat'),
                          ),
                        ),
                        Expanded(
                          child: TextButton(
                            onPressed: () => _resetFocusTimer(repository),
                            child: const Text('Sıfırla'),
                          ),
                        ),
                      ],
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
}

// ---------------------------------------------------------------------------
// EDITORIAL DESKTOP COMPONENTS
// ---------------------------------------------------------------------------

class _EditorialKpiCell extends StatelessWidget {
  const _EditorialKpiCell({
    required this.value,
    required this.label,
    required this.accentText,
    required this.accentColor,
  });

  final String value;
  final String label;
  final String accentText;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.mono(
              color: colors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.ui(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                accentText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.ui(
                  color: accentColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VaultPreviewItem {
  const _VaultPreviewItem({
    required this.subject,
    required this.topic,
    required this.imagePath,
    required this.allPaths,
    required this.isStarred,
  });

  final String subject;
  final String topic;
  final String imagePath;
  final List<String> allPaths;
  final bool isStarred;
}

List<_VaultPreviewItem> _collectVaultPreviews(
  AppRepository repository,
  List<QuestionEntry> entries,
  List<StarredQuestion> starredList,
) {
  final result = <_VaultPreviewItem>[];
  for (final q in starredList) {
    if (q.imagePaths.isEmpty) continue;
    result.add(
      _VaultPreviewItem(
        subject: q.subject.isEmpty ? 'Genel' : q.subject,
        topic: q.topic.isEmpty ? q.subject : q.topic,
        imagePath: q.imagePaths.first,
        allPaths: q.imagePaths,
        isStarred: true,
      ),
    );
    if (result.length >= 3) return result;
  }
  for (final entry in entries) {
    if (entry.imagePaths.isEmpty) continue;
    for (final path in entry.imagePaths) {
      if (repository.isMistakePhotoStarred(entry.id, path)) {
        result.add(
          _VaultPreviewItem(
            subject: entry.subject.isEmpty ? 'Genel' : entry.subject,
            topic: entry.topic.isEmpty ? entry.subject : entry.topic,
            imagePath: path,
            allPaths: entry.imagePaths,
            isStarred: true,
          ),
        );
        if (result.length >= 3) return result;
      }
    }
  }
  for (final entry in entries) {
    if (entry.imagePaths.isEmpty) continue;
    final alreadyIncluded = result.any((r) => r.imagePath == entry.imagePaths.first);
    if (alreadyIncluded) continue;
    result.add(
      _VaultPreviewItem(
        subject: entry.subject.isEmpty ? 'Genel' : entry.subject,
        topic: entry.topic.isEmpty ? entry.subject : entry.topic,
        imagePath: entry.imagePaths.first,
        allPaths: entry.imagePaths,
        isStarred: false,
      ),
    );
    if (result.length >= 3) return result;
  }
  return result;
}

class _DesktopVaultPreviewRow extends StatelessWidget {
  const _DesktopVaultPreviewRow({
    required this.items,
    required this.onOpenGallery,
    required this.onPasteQuestion,
  });

  final List<_VaultPreviewItem> items;
  final VoidCallback onOpenGallery;
  final VoidCallback onPasteQuestion;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (items.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colors.subtleFill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.photo_library_outlined,
                color: colors.textSecondary,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Henüz görselli soru eklenmedi',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Çözemediğin soruyu Ctrl+V ile yapıştır veya telefondan eşitle.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: onPasteQuestion,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
              label: const Text('Soru Ekle'),
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: i < items.length
                ? _VaultPreviewCard(item: items[i])
                : _VaultEmptySlotCard(onTap: onOpenGallery),
          ),
        ],
      ],
    );
  }
}

class _VaultPreviewCard extends StatelessWidget {
  const _VaultPreviewCard({required this.item});

  final _VaultPreviewItem item;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final subjectStyle = SubjectColors.of(item.subject, isDark: colors.isDark);
    final resolvedPath = MediaStoreService.resolvePathSync(item.imagePath);

    return InkWell(
      onTap: () => FullScreenPhotoViewer.openFiles(
        context,
        paths: item.allPaths,
        title: '${item.subject} • ${item.topic}',
      ),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 146,
                width: double.infinity,
                color: colors.subtleFill,
                child: Image.file(
                  File(resolvedPath),
                  fit: BoxFit.cover,
                  cacheWidth: 420,
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(
                      Icons.image_outlined,
                      color: colors.textMuted,
                      size: 28,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: subjectStyle.tint,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                item.subject,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.ui(
                  color: subjectStyle.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              item.topic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.ui(
                color: colors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VaultEmptySlotCard extends StatelessWidget {
  const _VaultEmptySlotCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 214,
        decoration: BoxDecoration(
          color: colors.subtleFill.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.add_photo_alternate_outlined,
              color: colors.textMuted,
              size: 24,
            ),
            const SizedBox(height: 6),
            Text(
              'Hata Defterini Aç',
              style: AppTypography.ui(
                color: colors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopFlowPanel extends StatelessWidget {
  const _DesktopFlowPanel({
    required this.selectedWeekday,
    required this.todayWeekday,
    required this.dayBlocks,
    required this.dayCounts,
    required this.weekKey,
    required this.starredCount,
    required this.onSelectWeekday,
    required this.onToggleBlock,
    required this.onAddBlock,
    required this.onEditBlock,
    required this.onCopyBlock,
    required this.onOpenVideo,
    required this.onOpenPdfAction,
  });

  final int selectedWeekday;
  final int todayWeekday;
  final List<StudyScheduleBlock> dayBlocks;
  final Map<int, int> dayCounts;
  final String weekKey;
  final int starredCount;
  final ValueChanged<int> onSelectWeekday;
  final ValueChanged<String> onToggleBlock;
  final VoidCallback onAddBlock;
  final ValueChanged<StudyScheduleBlock> onEditBlock;
  final ValueChanged<StudyScheduleBlock> onCopyBlock;
  final ValueChanged<StudyScheduleBlock> onOpenVideo;
  final VoidCallback onOpenPdfAction;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final completedCount = dayBlocks
        .where((b) => b.isCompletedForWeek(weekKey, weekday: selectedWeekday))
        .length;
    final firstIncompleteId = dayBlocks
        .where((b) => !b.isCompletedForWeek(weekKey, weekday: selectedWeekday))
        .map((b) => b.id)
        .cast<String?>()
        .firstOrNull;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  selectedWeekday == todayWeekday
                      ? 'Bugünün Akışı'
                      : '${scheduleFullWeekdays[selectedWeekday - 1]} Akışı',
                  style: AppTypography.editorial(
                    color: colors.textPrimary,
                    fontSize: 20,
                  ),
                ),
              ),
              Text(
                '$completedCount / ${dayBlocks.length} blok',
                style: AppTypography.mono(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Görev Ekle',
                onPressed: onAddBlock,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.add_rounded, color: colors.primary, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: List.generate(7, (index) {
              final day = index + 1;
              final selected = day == selectedWeekday;
              final count = dayCounts[day] ?? 0;
              return Expanded(
                child: GestureDetector(
                  onTap: () => onSelectWeekday(day),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: BoxDecoration(
                      color: selected ? colors.textPrimary : colors.subtleFill,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        Text(
                          scheduleShortWeekdays[index],
                          style: AppTypography.ui(
                            color: selected
                                ? colors.background
                                : colors.textSecondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (count > 0)
                          Text(
                            '$count',
                            style: AppTypography.mono(
                              color: selected
                                  ? colors.background
                                  : colors.primary,
                              fontSize: 9.5,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 14),
          if (dayBlocks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                children: [
                  Text(
                    'Bu gün için planlı çalışma bloğu yok.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: onAddBlock,
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('İlk Bloğu Ekle'),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < dayBlocks.length; i++) ...[
                  if (i > 0) Divider(color: colors.divider, height: 1),
                  _EditorialScheduleRow(
                    block: dayBlocks[i],
                    completed: dayBlocks[i].isCompletedForWeek(
                      weekKey,
                      weekday: selectedWeekday,
                    ),
                    isNextUp: dayBlocks[i].id == firstIncompleteId,
                    onToggle: () => onToggleBlock(dayBlocks[i].id),
                    onTap: () => onEditBlock(dayBlocks[i]),
                    onCopy: () => onCopyBlock(dayBlocks[i]),
                    onOpenVideo: dayBlocks[i].videoUrl.trim().isNotEmpty
                        ? () => onOpenVideo(dayBlocks[i])
                        : null,
                  ),
                ],
              ],
            ),
          const SizedBox(height: 18),
          InkWell(
            onTap: onOpenPdfAction,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: colors.subtleFill,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.picture_as_pdf_outlined,
                    size: 16,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      starredCount > 0
                          ? '$starredCount yıldızlı sorudan A4 PDF kitapçık üret'
                          : 'Hata Defteri & A4 PDF kitapçık',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.ui(
                        color: colors.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorialScheduleRow extends StatelessWidget {
  const _EditorialScheduleRow({
    required this.block,
    required this.completed,
    required this.isNextUp,
    required this.onToggle,
    required this.onTap,
    required this.onCopy,
    this.onOpenVideo,
  });

  final StudyScheduleBlock block;
  final bool completed;
  final bool isNextUp;
  final VoidCallback onToggle;
  final VoidCallback onTap;
  final VoidCallback onCopy;
  final VoidCallback? onOpenVideo;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final title = block.topic.isNotEmpty
        ? '${block.subject} · ${block.topic}'
        : block.subject;
    final details = [
      if (block.targetQuestions > 0) '${block.targetQuestions} soru',
      '${block.durationMinutes} dk',
      if (block.note.trim().isNotEmpty) block.note.trim(),
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        margin: isNextUp ? const EdgeInsets.symmetric(vertical: 4) : null,
        decoration: isNextUp
            ? BoxDecoration(
                color: colors.subtleFill,
                borderRadius: BorderRadius.circular(10),
              )
            : null,
        child: Row(
          children: [
            SizedBox(
              width: 46,
              child: Text(
                block.startTime.isNotEmpty ? block.startTime : '—',
                style: AppTypography.mono(
                  color: colors.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Container(
                width: 19,
                height: 19,
                decoration: BoxDecoration(
                  color: completed ? colors.primary : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: completed
                        ? colors.primary
                        : (isNextUp ? colors.warning : colors.textMuted),
                    width: 1.5,
                  ),
                ),
                child: completed
                    ? Icon(Icons.check_rounded, size: 12, color: colors.onPrimary)
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.ui(
                      color: completed ? colors.textMuted : colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ).copyWith(
                      decoration: completed ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.ui(
                      color: colors.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            if (onOpenVideo != null)
              IconButton(
                tooltip: 'Dersi Reklamsız İzle',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: onOpenVideo,
                icon: Icon(
                  Icons.play_circle_outline_rounded,
                  size: 18,
                  color: colors.primary,
                ),
              ),
            if (isNextUp)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.warningSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Sıradaki',
                  style: AppTypography.ui(
                    color: colors.warning,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else
              IconButton(
                tooltip: 'Görevi Kopyala',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: onCopy,
                icon: Icon(
                  Icons.copy_rounded,
                  size: 15,
                  color: colors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// REAL-DATA NET TREND CHART
// ---------------------------------------------------------------------------

class _NetTrendChart extends StatelessWidget {
  const _NetTrendChart({
    required this.exams,
    required this.height,
    required this.onAddExam,
  });

  final List<MockExam> exams;
  final double height;
  final VoidCallback onAddExam;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (exams.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.show_chart_rounded,
                size: 28,
                color: colors.textMuted,
              ),
              const SizedBox(height: 8),
              Text(
                'Henüz deneme kaydı yok',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 3),
              Text(
                'İlk denemeni eklediğinde net seyri burada otomatik çizilir.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: onAddExam,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Deneme Ekle'),
              ),
            ],
          ),
        ),
      );
    }

    final recent = exams.length > 7 ? exams.sublist(exams.length - 7) : exams;
    final values = recent.map((e) => e.totalNet).toList(growable: false);
    final labels = [
      for (var i = 0; i < recent.length; i++) 'D${i + 1}',
    ];

    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _NetTrendPainter(
          values: values,
          labels: labels,
          lineColor: colors.primary,
          fillTop: colors.primary.withValues(alpha: colors.isDark ? 0.22 : 0.14),
          fillBottom: colors.primary.withValues(alpha: 0.0),
          gridColor: colors.divider,
          labelColor: colors.textMuted,
          dotSurface: colors.surface,
        ),
      ),
    );
  }
}

class _NetTrendPainter extends CustomPainter {
  const _NetTrendPainter({
    required this.values,
    required this.labels,
    required this.lineColor,
    required this.fillTop,
    required this.fillBottom,
    required this.gridColor,
    required this.labelColor,
    required this.dotSurface,
  });

  final List<double> values;
  final List<String> labels;
  final Color lineColor;
  final Color fillTop;
  final Color fillBottom;
  final Color gridColor;
  final Color labelColor;
  final Color dotSurface;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    const leftPad = 36.0;
    const rightPad = 14.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final chartW = max(10.0, size.width - leftPad - rightPad);
    final chartH = max(10.0, size.height - topPad - bottomPad);

    var minRaw = values.reduce(min);
    var maxRaw = values.reduce(max);
    if ((maxRaw - minRaw).abs() < 4.0) {
      minRaw -= 4.0;
      maxRaw += 4.0;
    } else {
      final pad = (maxRaw - minRaw) * 0.18;
      minRaw -= pad;
      maxRaw += pad;
    }
    final minV = (minRaw / 2).floorToDouble() * 2;
    final maxV = max(minV + 6, (maxRaw / 2).ceilToDouble() * 2);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    for (var i = 0; i <= 3; i++) {
      final frac = i / 3;
      final y = topPad + chartH * (1 - frac);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
      );
      final val = (minV + (maxV - minV) * frac).round();
      final tp = TextPainter(
        text: TextSpan(
          text: '$val',
          style: AppTypography.mono(
            color: labelColor,
            fontSize: 10,
            fontWeight: FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }

    final pts = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? leftPad + chartW / 2
          : leftPad + (chartW * i / (values.length - 1));
      final norm = ((values[i] - minV) / (maxV - minV)).clamp(0.0, 1.0);
      final y = topPad + chartH * (1 - norm);
      pts.add(Offset(x, y));
    }

    if (pts.length >= 2) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 0; i < pts.length - 1; i++) {
        final midX = (pts[i].dx + pts[i + 1].dx) / 2;
        path.cubicTo(
          midX,
          pts[i].dy,
          midX,
          pts[i + 1].dy,
          pts[i + 1].dx,
          pts[i + 1].dy,
        );
      }

      final areaPath = Path.from(path)
        ..lineTo(pts.last.dx, topPad + chartH)
        ..lineTo(pts.first.dx, topPad + chartH)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fillTop, fillBottom],
        ).createShader(Rect.fromLTWH(leftPad, topPad, chartW, chartH));
      canvas.drawPath(areaPath, fillPaint);

      final strokePaint = Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, strokePaint);
    }

    for (var i = 0; i < pts.length; i++) {
      final isLast = i == pts.length - 1;
      canvas.drawCircle(
        pts[i],
        isLast ? 5.0 : 3.2,
        Paint()..color = dotSurface,
      );
      canvas.drawCircle(
        pts[i],
        isLast ? 3.5 : 2.1,
        Paint()..color = lineColor,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: AppTypography.mono(
            color: labelColor,
            fontSize: 10,
            fontWeight: isLast ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pts[i].dx - tp.width / 2, topPad + chartH + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _NetTrendPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor;
  }
}

// ---------------------------------------------------------------------------
// MOBILE EDITORIAL COMPONENTS
// ---------------------------------------------------------------------------

({String label, DateTime date, ExamProfile? profile}) _pickUpcomingCountdown(
  List<ExamProfile> profiles,
  DateTime fallbackDate,
) {
  final now = DateTime.now();
  final withDates = profiles.where((p) => p.examDate != null).toList();
  if (withDates.isEmpty) {
    return (label: 'Hedef Sınav', date: fallbackDate, profile: null);
  }
  final future = withDates.where((p) => !p.examDate!.isBefore(now)).toList()
    ..sort((a, b) => a.examDate!.compareTo(b.examDate!));
  final chosen = future.isNotEmpty ? future.first : withDates.first;
  return (label: chosen.name, date: chosen.examDate!, profile: chosen);
}

class _MobileEditorialHeader extends StatelessWidget {
  const _MobileEditorialHeader({
    required this.dateLabel,
    required this.countdownLabel,
    required this.daysLeft,
    required this.rangeIndex,
    required this.hasUnreadNotifications,
    required this.isDark,
    required this.isPeerPaired,
    required this.onRangeChange,
    required this.onTapCountdown,
    required this.onOpenSync,
    required this.onToggleTheme,
    required this.onOpenNotifications,
  });

  final String dateLabel;
  final String countdownLabel;
  final int daysLeft;
  final int rangeIndex;
  final bool hasUnreadNotifications;
  final bool isDark;
  final bool isPeerPaired;
  final ValueChanged<int> onRangeChange;
  final VoidCallback onTapCountdown;
  final VoidCallback onOpenSync;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenNotifications;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final countdownSub = daysLeft > 0
        ? '$countdownLabel · $daysLeft gün kaldı'
        : daysLeft == 0
            ? '$countdownLabel · Bugün'
            : '$countdownLabel · Tarih seç';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dateLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.editorial(
                    color: colors.textPrimary,
                    fontSize: 23,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _HeaderIconButton(
                icon: isDark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                tooltip: isDark ? 'Gündüz Moduna Geç' : 'Gece Moduna Geç',
                onTap: onToggleTheme,
              ),
              const SizedBox(width: 6),
              _HeaderIconButton(
                icon: Icons.notifications_none_rounded,
                tooltip: 'Bildirimler',
                showBadge: hasUnreadNotifications,
                onTap: onOpenNotifications,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onTapCountdown,
                  borderRadius: BorderRadius.circular(6),
                  child: Text(
                    countdownSub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.ui(
                      color: colors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: onOpenSync,
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isPeerPaired ? colors.primarySoft : colors.subtleFill,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: isPeerPaired
                          ? colors.primary.withValues(alpha: 0.25)
                          : colors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.laptop_windows_rounded,
                        size: 13,
                        color: isPeerPaired
                            ? colors.primary
                            : colors.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isPeerPaired ? 'PC Eşitli' : 'PC Sync',
                        style: AppTypography.ui(
                          color: isPeerPaired
                              ? colors.primary
                              : colors.textSecondary,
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
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: colors.subtleFill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                _RangeTab(
                  label: 'Bugün',
                  active: rangeIndex == 0,
                  onTap: () => onRangeChange(0),
                ),
                _RangeTab(
                  label: 'Hafta',
                  active: rangeIndex == 1,
                  onTap: () => onRangeChange(1),
                ),
                _RangeTab(
                  label: '30 Gün',
                  active: rangeIndex == 2,
                  onTap: () => onRangeChange(2),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.showBadge = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.border),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, color: colors.textPrimary, size: 18),
              if (showBadge)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: colors.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RangeTab extends StatelessWidget {
  const _RangeTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: active ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: active ? Border.all(color: colors.border) : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: active ? colors.primary : colors.textSecondary,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
          ),
        ),
      ),
    );
  }
}

class _SetupCurriculumBanner extends StatelessWidget {
  const _SetupCurriculumBanner({required this.onOpenHub});
  final VoidCallback onOpenHub;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return GlassPanel(
      padding: const EdgeInsets.all(14),
      borderColor: colors.border,
      color: colors.surface,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.primarySoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.auto_stories_outlined,
              color: colors.primary,
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Derslerini Seçmeye Başla',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colors.textPrimary,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Maarif TYT/AYT, KPSS, YDS veya kendi derslerini ekle.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: onOpenHub,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            child: const Text('Seç'),
          ),
        ],
      ),
    );
  }
}

class _DailyHeroCard extends StatelessWidget {
  const _DailyHeroCard({
    required this.streak,
    required this.solved,
    required this.goal,
    required this.rangeLabel,
    required this.accuracy,
    required this.latestNet,
    required this.latestNetDelta,
    required this.isEmpty,
    required this.aiTargetCount,
    required this.onTapStreak,
    required this.onQuickAdd,
    required this.onOpenAiGoals,
  });

  final int streak;
  final int solved;
  final int goal;
  final String rangeLabel;
  final double? accuracy;
  final double? latestNet;
  final double? latestNetDelta;
  final bool isEmpty;
  final int? aiTargetCount;
  final VoidCallback onTapStreak;
  final VoidCallback onQuickAdd;
  final VoidCallback onOpenAiGoals;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final progress = goal <= 0 ? 0.0 : (solved / goal).clamp(0.0, 1.0);
    final netText = latestNet == null
        ? 'Deneme yok'
        : 'Son Net: ${latestNet!.toStringAsFixed(2)}'
            '${latestNetDelta != null ? ' (${latestNetDelta! >= 0 ? '+' : ''}${latestNetDelta!.toStringAsFixed(1)})' : ''}';
    final accText = accuracy == null
        ? '$rangeLabel hedefi'
        : 'Doğruluk %${(accuracy! * 100).toStringAsFixed(1)}';

    return GlassPanel(
      padding: const EdgeInsets.all(18),
      radius: BorderRadius.circular(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '$solved',
                      style: AppTypography.mono(
                        color: colors.textPrimary,
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '/ $goal soru',
                      style: AppTypography.ui(
                        color: colors.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: onTapStreak,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.warningSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${streak}g seri',
                    style: AppTypography.mono(
                      color: colors.warning,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: colors.subtleFill,
              valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  netText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.ui(
                    color: colors.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                accText,
                style: AppTypography.ui(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          if (aiTargetCount != null && aiTargetCount! > 0) ...[
            const SizedBox(height: 12),
            Divider(color: colors.divider, height: 1),
            const SizedBox(height: 10),
            InkWell(
              onTap: onOpenAiGoals,
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, size: 15, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'AI Günlük Hedefi: $aiTargetCount soru',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colors.textPrimary,
                          ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
          ],
          if (isEmpty) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: onQuickAdd,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('İlk Soru veya Denemeni Ekle'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TodayScheduleCard extends StatelessWidget {
  const _TodayScheduleCard({
    required this.selectedWeekday,
    required this.todayWeekday,
    required this.dayBlocks,
    required this.dayCounts,
    required this.weekKey,
    required this.onSelectWeekday,
    required this.onToggleBlock,
    required this.onAddBlock,
    required this.onEditBlock,
    required this.onCopyBlock,
    required this.onOpenVideo,
    required this.onOpenImages,
    required this.onOpenFullSchedule,
  });

  final int selectedWeekday;
  final int todayWeekday;
  final List<StudyScheduleBlock> dayBlocks;
  final Map<int, int> dayCounts;
  final String weekKey;
  final ValueChanged<int> onSelectWeekday;
  final ValueChanged<String> onToggleBlock;
  final VoidCallback onAddBlock;
  final ValueChanged<StudyScheduleBlock> onEditBlock;
  final ValueChanged<StudyScheduleBlock> onCopyBlock;
  final ValueChanged<String> onOpenVideo;
  final ValueChanged<StudyScheduleBlock> onOpenImages;
  final VoidCallback onOpenFullSchedule;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final completedCount = dayBlocks
        .where((b) => b.isCompletedForWeek(weekKey, weekday: selectedWeekday))
        .length;
    final firstIncompleteId = dayBlocks
        .where((b) => !b.isCompletedForWeek(weekKey, weekday: selectedWeekday))
        .map((b) => b.id)
        .cast<String?>()
        .firstOrNull;

    return GlassPanel(
      padding: const EdgeInsets.all(16),
      radius: BorderRadius.circular(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Ders Programı',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.editorial(
                          color: colors.textPrimary,
                          fontSize: 20,
                        ),
                      ),
                    ),
                    if (dayBlocks.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        '$completedCount/${dayBlocks.length}',
                        style: AppTypography.mono(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: onAddBlock,
                style: TextButton.styleFrom(
                  backgroundColor: colors.primarySoft,
                  foregroundColor: colors.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 15),
                label: const Text(
                  'Görev',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: onOpenFullSchedule,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Tamamını Aç',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: List.generate(7, (index) {
              final day = index + 1;
              final selected = day == selectedWeekday;
              final isToday = day == todayWeekday;
              final count = dayCounts[day] ?? 0;
              return Expanded(
                child: GestureDetector(
                  onTap: () => onSelectWeekday(day),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: selected ? colors.primary : colors.subtleFill,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: selected
                            ? colors.primary
                            : isToday
                                ? colors.primary.withValues(alpha: 0.5)
                                : colors.border,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          scheduleShortWeekdays[index],
                          style: TextStyle(
                            color: selected
                                ? colors.onPrimary
                                : colors.textSecondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          count > 0 ? '$count' : '·',
                          style: AppTypography.mono(
                            color: selected
                                ? colors.onPrimary
                                : count > 0
                                    ? colors.primary
                                    : colors.textMuted,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
          if (dayBlocks.isEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '${scheduleFullWeekdays[selectedWeekday - 1]} için planlı görev yok.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: onAddBlock,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: const Text('Görev Ekle'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onOpenFullSchedule,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    icon: const Icon(
                      Icons.calendar_view_week_rounded,
                      size: 17,
                    ),
                    label: const Text('Haftalık Plan'),
                  ),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            for (var i = 0; i < min(dayBlocks.length, 5); i++) ...[
              if (i > 0) Divider(color: colors.divider, height: 1),
              _MobileScheduleItemRow(
                block: dayBlocks[i],
                completed: dayBlocks[i].isCompletedForWeek(
                  weekKey,
                  weekday: selectedWeekday,
                ),
                isNextUp: dayBlocks[i].id == firstIncompleteId,
                onToggle: () => onToggleBlock(dayBlocks[i].id),
                onEdit: () => onEditBlock(dayBlocks[i]),
                onCopy: () => onCopyBlock(dayBlocks[i]),
                onOpenVideo: dayBlocks[i].videoUrl.trim().isNotEmpty
                    ? () => onOpenVideo(dayBlocks[i].videoUrl)
                    : null,
                onOpenImages: dayBlocks[i].imagePaths.isNotEmpty
                    ? () => onOpenImages(dayBlocks[i])
                    : null,
              ),
            ],
            if (dayBlocks.length > 5)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onOpenFullSchedule,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text('+ ${dayBlocks.length - 5} görev daha gör'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _MobileScheduleItemRow extends StatelessWidget {
  const _MobileScheduleItemRow({
    required this.block,
    required this.completed,
    required this.isNextUp,
    required this.onToggle,
    required this.onEdit,
    required this.onCopy,
    this.onOpenVideo,
    this.onOpenImages,
  });

  final StudyScheduleBlock block;
  final bool completed;
  final bool isNextUp;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onCopy;
  final VoidCallback? onOpenVideo;
  final VoidCallback? onOpenImages;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final subjectStyle = SubjectColors.of(block.subject, isDark: colors.isDark);
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        margin: isNextUp ? const EdgeInsets.symmetric(vertical: 3) : null,
        decoration: isNextUp
            ? BoxDecoration(
                color: colors.subtleFill,
                borderRadius: BorderRadius.circular(10),
              )
            : null,
        child: Row(
          children: [
            if (block.startTime.isNotEmpty) ...[
              SizedBox(
                width: 44,
                child: Text(
                  block.startTime,
                  style: AppTypography.mono(
                    color: colors.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ],
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Container(
                  width: 21,
                  height: 21,
                  decoration: BoxDecoration(
                    color: completed ? colors.primary : Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: completed
                          ? colors.primary
                          : (isNextUp ? colors.warning : colors.textMuted),
                      width: 1.5,
                    ),
                  ),
                  child: completed
                      ? Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: colors.onPrimary,
                        )
                      : null,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    block.topic.isNotEmpty
                        ? '${block.subject} • ${block.topic}'
                        : block.subject,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: completed
                              ? colors.textMuted
                              : colors.textPrimary,
                          fontWeight: FontWeight.w700,
                          decoration:
                              completed ? TextDecoration.lineThrough : null,
                        ),
                  ),
                  Text(
                    '${block.durationMinutes} dk'
                    '${block.targetQuestions > 0 ? ' • ${block.targetQuestions} soru' : ''}'
                    '${block.recurrence != ScheduleRecurrence.weekly ? ' • ${block.recurrence.label}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            if (onOpenVideo != null)
              IconButton(
                tooltip: 'Videoyu Aç',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: const EdgeInsets.all(2),
                onPressed: onOpenVideo,
                icon: Icon(
                  Icons.play_circle_outline_rounded,
                  size: 18,
                  color: colors.danger,
                ),
              ),
            if (onOpenImages != null)
              IconButton(
                tooltip: 'Fotoğrafları Aç',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: const EdgeInsets.all(2),
                onPressed: onOpenImages,
                icon: Icon(
                  Icons.photo_outlined,
                  size: 17,
                  color: subjectStyle.accent,
                ),
              ),
            if (onOpenVideo != null)
              IconButton(
                tooltip: 'Dersi Reklamsız İzle',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: onOpenVideo,
                icon: Icon(
                  Icons.play_circle_outline_rounded,
                  size: 18,
                  color: colors.primary,
                ),
              ),
            if (isNextUp)
              Container(
                margin: const EdgeInsets.only(right: 2),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.warningSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Sıradaki',
                  style: AppTypography.ui(
                    color: colors.warning,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            IconButton(
              tooltip: 'Görevi Kopyala',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: const EdgeInsets.all(2),
              onPressed: onCopy,
              icon: Icon(
                Icons.copy_rounded,
                size: 16,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudyToolsRow extends StatelessWidget {
  const _StudyToolsRow({
    required this.remainingSeconds,
    required this.timerRunning,
    required this.unsolvedMistakes,
    required this.starredCount,
    required this.onTapTimer,
    required this.onToggleTimer,
    required this.onOpenMistakes,
  });

  final int remainingSeconds;
  final bool timerRunning;
  final int unsolvedMistakes;
  final int starredCount;
  final VoidCallback onTapTimer;
  final VoidCallback onToggleTimer;
  final VoidCallback onOpenMistakes;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onTapTimer,
            borderRadius: BorderRadius.circular(18),
            child: GlassPanel(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Odak Sayacı',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: colors.textSecondary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _formatTimer(remainingSeconds),
                          style: AppTypography.mono(
                            color: timerRunning
                                ? colors.primary
                                : colors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: onToggleTimer,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        timerRunning
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: colors.onPrimary,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: InkWell(
            onTap: onOpenMistakes,
            borderRadius: BorderRadius.circular(18),
            child: GlassPanel(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hata Defteri',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(color: colors.textSecondary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          unsolvedMistakes == 0
                              ? (starredCount > 0
                                  ? '$starredCount yıldızlı'
                                  : 'Tertemiz')
                              : (starredCount > 0
                                  ? '$unsolvedMistakes hata • $starredCount yıldız'
                                  : '$unsolvedMistakes bekleyen'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(
                                color: unsolvedMistakes == 0
                                    ? (starredCount > 0
                                        ? colors.warning
                                        : colors.success)
                                    : colors.danger,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: colors.dangerSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.collections_bookmark_outlined,
                      color: colors.danger,
                      size: 19,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ActivitySection extends StatelessWidget {
  const _ActivitySection({required this.activity, required this.onShowAll});
  final List<_ActivityItem> activity;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Son Aktiviteler',
              style: AppTypography.editorial(
                color: colors.textPrimary,
                fontSize: 20,
              ),
            ),
            TextButton(
              onPressed: onShowAll,
              child: const Text('Tümü'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (activity.isEmpty)
          GlassPanel(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.history_rounded, color: colors.textMuted, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Bu aralıkta henüz kayıt yok.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                  ),
                ),
              ],
            ),
          )
        else
          Column(
            children: activity.map((item) => _ActivityCard(item: item)).toList(),
          ),
      ],
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.item});
  final _ActivityItem item;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final subjectStyle = SubjectColors.of(
      item.subjectForColor,
      isDark: colors.isDark,
    );
    final card = InkWell(
      onTap: () => _showActivityDetailSheet(context, item),
      borderRadius: BorderRadius.circular(14),
      child: GlassPanel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        radius: BorderRadius.circular(14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: subjectStyle.tint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(item.icon, color: subjectStyle.accent, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  item.timeLabel,
                  style: AppTypography.mono(
                    color: colors.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: subjectStyle.tint,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    item.badge,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: subjectStyle.accent,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final deleteKey = item.questionEntry?.id ?? item.mockExam?.id;
    if (deleteKey == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: card,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey('activity_$deleteKey'),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
            color: colors.danger,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
              SizedBox(width: 6),
              Text(
                'Sil',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        confirmDismiss: (_) async {
          if (item.questionEntry != null) {
            return deleteQuestionEntryWithUndo(context, item.questionEntry!);
          }
          if (item.mockExam != null) {
            return deleteMockExamWithUndo(context, item.mockExam!);
          }
          return false;
        },
        child: card,
      ),
    );
  }
}

void _showActivityDetailSheet(BuildContext context, _ActivityItem item) {
  final colors = AppColors.of(context);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      final q = item.questionEntry;
      final e = item.mockExam;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                item.title,
                style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '${item.subtitle} • ${item.timeLabel}',
                style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
              ),
              const SizedBox(height: 16),
              if (q != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _MiniPill(label: 'Doğru ${q.correct}', color: colors.success),
                    _MiniPill(label: 'Yanlış ${q.wrong}', color: colors.danger),
                    _MiniPill(label: 'Boş ${q.blank}', color: colors.warning),
                    _MiniPill(label: '${q.minutes} dk', color: colors.primary),
                  ],
                ),
              if (e != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _MiniPill(
                      label: '${e.totalNet.toStringAsFixed(1)} net',
                      color: colors.primary,
                    ),
                    _MiniPill(label: 'Doğru ${e.correct}', color: colors.success),
                    _MiniPill(label: 'Yanlış ${e.wrong}', color: colors.danger),
                    _MiniPill(label: 'Boş ${e.blank}', color: colors.warning),
                    _MiniPill(
                      label: '${e.minutes} dk',
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    bool deleted = false;
                    if (q != null) {
                      deleted = await deleteQuestionEntryWithUndo(context, q);
                    } else if (e != null) {
                      deleted = await deleteMockExamWithUndo(context, e);
                    }
                    if (deleted && sheetContext.mounted) {
                      Navigator.of(sheetContext).pop();
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.danger,
                    side: BorderSide(color: colors.danger.withValues(alpha: 0.45)),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 19),
                  label: const Text('Kaydı Sil'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _ActivityItem {
  _ActivityItem({
    required this.title,
    required this.subtitle,
    required this.timeLabel,
    required this.badge,
    required this.icon,
    required this.subjectForColor,
    required this.timestamp,
    this.questionEntry,
    this.mockExam,
  });

  final String title;
  final String subtitle;
  final String timeLabel;
  final String badge;
  final IconData icon;
  final String subjectForColor;
  final DateTime timestamp;
  final QuestionEntry? questionEntry;
  final MockExam? mockExam;
}

List<QuestionEntry> _filterQuestionsByRange(
  List<QuestionEntry> entries,
  int rangeIndex,
) {
  final now = DateTime.now();
  if (rangeIndex == 0) {
    return entries.where((e) => _isSameDay(e.createdAt, now)).toList();
  }
  final days = rangeIndex == 1 ? 7 : 30;
  final cutoff = DateTime(now.year, now.month, now.day)
      .subtract(Duration(days: days - 1));
  return entries.where((e) => !e.createdAt.isBefore(cutoff)).toList();
}

List<MockExam> _filterExamsByRange(List<MockExam> exams, int rangeIndex) {
  final now = DateTime.now();
  if (rangeIndex == 0) {
    return exams.where((e) => _isSameDay(e.createdAt, now)).toList();
  }
  final days = rangeIndex == 1 ? 7 : 30;
  final cutoff = DateTime(now.year, now.month, now.day)
      .subtract(Duration(days: days - 1));
  return exams.where((e) => !e.createdAt.isBefore(cutoff)).toList();
}

int _rangeGoal(int dailyGoal, int rangeIndex) {
  if (rangeIndex == 0) return dailyGoal;
  if (rangeIndex == 1) return dailyGoal * 7;
  return dailyGoal * 30;
}

List<_ActivityItem> _buildAllActivityItems(
  BuildContext context,
  List<QuestionEntry> questionEntries,
  List<MockExam> mockExams,
) {
  final items = <_ActivityItem>[];
  for (final entry in questionEntries) {
    items.add(
      _ActivityItem(
        title: entry.bookName.isNotEmpty
            ? entry.bookName
            : (entry.topic.isEmpty ? 'Soru Kaydı' : entry.topic),
        subtitle: '${entry.subject} • ${entry.total} soru',
        timeLabel: _formatTime(entry.createdAt),
        badge: '${entry.correct} doğru',
        icon: Icons.edit_note_rounded,
        subjectForColor: entry.subject,
        timestamp: entry.createdAt,
        questionEntry: entry,
      ),
    );
  }
  for (final exam in mockExams) {
    items.add(
      _ActivityItem(
        title: exam.title.isEmpty ? 'Deneme' : exam.title,
        subtitle: '${exam.scopeSummary} • ${exam.examType}',
        timeLabel: _formatTime(exam.createdAt),
        badge: '${exam.totalNet.toStringAsFixed(1)} net',
        icon: Icons.assignment_turned_in_outlined,
        subjectForColor:
            exam.focusSubject.isNotEmpty ? exam.focusSubject : exam.examType,
        timestamp: exam.createdAt,
        mockExam: exam,
      ),
    );
  }
  items.sort((a, b) => b.timestamp.compareTo(a.timestamp));
  return items;
}

List<_ActivityItem> _buildActivity(
  BuildContext context,
  List<QuestionEntry> questionEntries,
  List<MockExam> mockExams,
) {
  return _buildAllActivityItems(context, questionEntries, mockExams)
      .take(3)
      .toList();
}

void _showActivitySheet(
  BuildContext context,
  List<QuestionEntry> _,
  List<MockExam> __,
) {
  final repository = AppRepositoryScope.of(context);
  var filterIndex = 0;

  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (sheetContext, setModalState) {
          return DraggableScrollableSheet(
            initialChildSize: 0.75,
            minChildSize: 0.4,
            maxChildSize: 0.95,
            builder: (context, controller) {
              return ValueListenableBuilder<List<QuestionEntry>>(
                valueListenable: repository.questionEntries,
                builder: (context, liveQuestions, _) {
                  return ValueListenableBuilder<List<MockExam>>(
                    valueListenable: repository.mockExams,
                    builder: (context, liveExams, _) {
                      final allItems = _buildAllActivityItems(
                        context,
                        filterIndex == 2 ? const [] : liveQuestions,
                        filterIndex == 1 ? const [] : liveExams,
                      );
                      final colors = AppColors.of(context);

                      return Container(
                        decoration: BoxDecoration(
                          color: colors.background,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(20),
                          ),
                          border: Border.all(color: colors.border),
                        ),
                        child: Column(
                          children: [
                            const SizedBox(height: 8),
                            Container(
                              width: 44,
                              height: 4,
                              decoration: BoxDecoration(
                                color: colors.border,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Tüm Aktiviteler (${allItems.length})',
                              style: AppTypography.editorial(
                                color: colors.textPrimary,
                                fontSize: 20,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Silmek için sola kaydır veya kayda dokun',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: colors.textMuted),
                            ),
                            const SizedBox(height: 10),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              child: Row(
                                children: [
                                  ChoiceChip(
                                    label: const Text('Tümü'),
                                    selected: filterIndex == 0,
                                    onSelected: (_) =>
                                        setModalState(() => filterIndex = 0),
                                  ),
                                  const SizedBox(width: 8),
                                  ChoiceChip(
                                    label: Text('Sorular (${liveQuestions.length})'),
                                    selected: filterIndex == 1,
                                    onSelected: (_) =>
                                        setModalState(() => filterIndex = 1),
                                  ),
                                  const SizedBox(width: 8),
                                  ChoiceChip(
                                    label: Text('Denemeler (${liveExams.length})'),
                                    selected: filterIndex == 2,
                                    onSelected: (_) =>
                                        setModalState(() => filterIndex = 2),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: allItems.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Bu kategoride kayıt yok.',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: colors.textSecondary,
                                            ),
                                      ),
                                    )
                                  : ListView.builder(
                                      controller: controller,
                                      padding: const EdgeInsets.all(16),
                                      itemCount: allItems.length,
                                      itemBuilder: (_, index) =>
                                          _ActivityCard(item: allItems[index]),
                                    ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              );
            },
          );
        },
      );
    },
  );
}

void _showNotificationsSheet(BuildContext context, AppRepository repository) {
  final colors = AppColors.of(context);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) {
      return ValueListenableBuilder(
        valueListenable: repository.notifications,
        builder: (context, notifications, _) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SvgPicture.asset(
                        'assets/images/KISTAS.svg',
                        height: 22,
                        colorFilter: ColorFilter.mode(
                          colors.primary,
                          BlendMode.srcIn,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Bildirimler',
                          style: AppTypography.editorial(
                            color: colors.textPrimary,
                            fontSize: 20,
                          ),
                        ),
                      ),
                      if (notifications.isNotEmpty) ...[
                        TextButton(
                          onPressed: () =>
                              repository.markAllNotificationsRead(),
                          child: const Text('Tümünü Oku'),
                        ),
                        TextButton(
                          onPressed: () => repository.clearNotifications(),
                          child: const Text('Temizle'),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (notifications.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          'Henüz bildirim yok.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 340),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: notifications.length,
                        separatorBuilder: (_, _) =>
                            Divider(color: colors.divider, height: 1),
                        itemBuilder: (_, index) {
                          final n = notifications[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              n.title,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(
                                    color: n.unread
                                        ? colors.textPrimary
                                        : colors.textSecondary,
                                  ),
                            ),
                            subtitle: Text(
                              n.body,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            trailing: n.unread
                                ? Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: colors.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                            onTap: () => repository.markNotificationRead(n.id),
                          );
                        },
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

// ---------------------------------------------------------------------------
// DATE & METRIC HELPERS
// ---------------------------------------------------------------------------

const List<String> _trMonths = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];

const List<String> _trWeekdays = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

String _formatDesktopEditorialDate(DateTime date) {
  final dayName = _trWeekdays[(date.weekday - 1).clamp(0, 6)];
  final monthName = _trMonths[(date.month - 1).clamp(0, 11)];
  return '$dayName, ${date.day} $monthName';
}

String _formatMobileEditorialDate(DateTime date) {
  final dayName = _trWeekdays[(date.weekday - 1).clamp(0, 6)];
  final monthName = _trMonths[(date.month - 1).clamp(0, 11)];
  return '${date.day} $monthName, $dayName';
}

String _formatTime(DateTime date) {
  final now = DateTime.now();
  if (_isSameDay(date, now)) {
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
  return '${date.day}.${date.month.toString().padLeft(2, '0')}';
}

String _formatTimer(int totalSeconds) {
  final safe = max(0, totalSeconds);
  final mins = (safe ~/ 60).toString().padLeft(2, '0');
  final secs = (safe % 60).toString().padLeft(2, '0');
  return '$mins:$secs';
}

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

int _totalQuestions(List<QuestionEntry> entries) =>
    entries.fold<int>(0, (sum, e) => sum + e.total);

double? _averageNet(List<MockExam> exams) {
  if (exams.isEmpty) return null;
  final total = exams.fold<double>(0, (sum, e) => sum + e.totalNet);
  return total / exams.length;
}

double? _overallAccuracy(List<QuestionEntry> entries) {
  var total = 0;
  var correct = 0;
  for (final e in entries) {
    total += e.total;
    correct += e.effectiveCorrect;
  }
  if (total == 0) return null;
  return (correct / total).clamp(0.0, 1.0);
}
