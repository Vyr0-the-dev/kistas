import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/models/app_notification.dart';
import '../../../core/models/mock_exam.dart';
import '../../../core/models/question_entry.dart';
import '../../../core/repositories/app_repository.dart';
import '../../../core/services/gemini_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/ai_loading_dialog.dart';
import '../../../core/widgets/ai_response_dialog.dart';
import '../../../core/widgets/delete_helpers.dart';
import '../../../core/widgets/glass_panel.dart';
import '../../questions/screens/entry_wizard_screen.dart';
import '../../questions/screens/topic_detail_screen.dart';

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  AnalysisMode _mode = AnalysisMode.exams;
  int _activeTab = 0; // 0: Özet, 1: Kayıtlar, 2: AI Koç
  _RangeFilter _rangeFilter = _RangeFilter.days7;
  DateTimeRange? _customRange;
  String _selectedTag = 'Tümü';
  String _selectedSubject = 'Tümü';
  String _selectedExamScope = 'Tümü';
  final GlobalKey _weeklyReportKey = GlobalKey();

  bool get _hasActiveFilters =>
      _rangeFilter != _RangeFilter.days7 ||
      _selectedTag != 'Tümü' ||
      _selectedSubject != 'Tümü' ||
      _selectedExamScope != 'Tümü';

  @override
  Widget build(BuildContext context) {
    final repository = AppRepositoryScope.of(context);
    return SafeArea(
      child: ValueListenableBuilder<List<QuestionEntry>>(
        valueListenable: repository.questionEntries,
        builder: (context, allQuestionEntries, _) {
          return ValueListenableBuilder<List<MockExam>>(
            valueListenable: repository.mockExams,
            builder: (context, allMockExams, __) {
              final hasQuestions = allQuestionEntries.isNotEmpty;
              final hasExams = allMockExams.isNotEmpty;

              if (!hasQuestions && !hasExams) {
                return _EmptyState(
                  onAddExam: () => _openEntry(context, EntryType.mockExam),
                  onAddQuestion: () =>
                      _openEntry(context, EntryType.question),
                );
              }

              final tags = <String>{
                ...repository.availableTags,
                ...allQuestionEntries.map((e) => e.examType).where((e) => e.isNotEmpty),
                ...allMockExams.map((e) => e.examType).where((e) => e.isNotEmpty),
              }.toList()
                ..sort();
              final activeTag =
                  (_selectedTag != 'Tümü' && tags.contains(_selectedTag))
                      ? _selectedTag
                      : 'Tümü';

              final tagQuestions = activeTag == 'Tümü'
                  ? allQuestionEntries
                  : allQuestionEntries
                      .where((e) => e.examType == activeTag)
                      .toList();
              final tagExamsRaw = activeTag == 'Tümü'
                  ? allMockExams
                  : allMockExams
                      .where((e) => e.examType == activeTag)
                      .toList();

              final examScopes = tagExamsRaw
                  .map((e) => e.examScope)
                  .where((s) => s.isNotEmpty)
                  .toSet()
                  .toList()
                ..sort();
              final activeExamScope = (_selectedExamScope != 'Tümü' &&
                      examScopes.contains(_selectedExamScope))
                  ? _selectedExamScope
                  : 'Tümü';
              final tagExams = activeExamScope == 'Tümü'
                  ? tagExamsRaw
                  : tagExamsRaw
                      .where((e) => e.examScope == activeExamScope)
                      .toList();

              final subjects = <String>{
                ...tagQuestions.map((e) => e.subject).where((e) => e.isNotEmpty),
                ...repository.subjectsForTag(activeTag == 'Tümü' ? null : activeTag),
              }.toList()
                ..sort();
              final activeSubject = (_selectedSubject != 'Tümü' &&
                      subjects.contains(_selectedSubject))
                  ? _selectedSubject
                  : 'Tümü';

              final scopedQuestions = activeSubject == 'Tümü'
                  ? tagQuestions
                  : tagQuestions
                      .where((e) => e.subject == activeSubject)
                      .toList();

              final dateRange = _getDateRange(_rangeFilter, _customRange);
              final questionFiltered = _filterQuestions(
                scopedQuestions,
                dateRange.start,
                dateRange.end,
              );
              final examsFiltered = _filterExams(
                tagExams,
                dateRange.start,
                dateRange.end,
              );

              final activeMode = _mode;
              final hasActiveData = activeMode == AnalysisMode.exams
                  ? examsFiltered.isNotEmpty
                  : questionFiltered.isNotEmpty;
              final metrics = activeMode == AnalysisMode.exams
                  ? _ExamMetrics.from(
                      examsFiltered,
                      dateRange.start,
                      dateRange.end,
                    )
                  : _QuestionMetrics.from(
                      questionFiltered,
                      dateRange.start,
                      dateRange.end,
                    );
              final weakTopics = repository.weakestTopics(
                tag: activeTag == 'Tümü' ? null : activeTag,
                subject: activeSubject == 'Tümü' ? null : activeSubject,
              );

              final weeklySummary = activeMode == AnalysisMode.exams
                  ? _buildWeeklyExamSummary(tagExams)
                  : _buildWeeklyQuestionSummary(scopedQuestions);

              final weeklyTargets = activeMode == AnalysisMode.exams
                  ? _buildWeeklyExamTargets(tagExams)
                  : _buildWeeklyQuestionTargets(
                      scopedQuestions,
                      repository.dailyGoal.value,
                    );

              final colors = AppColors.of(context);
              return CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: _Header(
                      hasActiveFilters: _hasActiveFilters,
                      onOpenFilters: () => _openFilterSheet(
                        context,
                        tags: tags,
                        examScopes: examScopes,
                        subjects: subjects,
                      ),
                      onShare: () => _shareWeeklyReportImage(
                        context,
                        _weeklyReportKey,
                        weeklySummary,
                      ),
                    ),
                  ),
                  if (MediaQuery.of(context).size.width >= 820)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                        child: Row(
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: _ModeSelector(
                                mode: activeMode,
                                examsEnabled: true,
                                questionsEnabled: true,
                                onChanged: (mode) =>
                                    setState(() => _mode = mode),
                              ),
                            ),
                            const Spacer(),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 360),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: colors.subtleFill,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: colors.border),
                                ),
                                child: Row(
                                  children: [
                                    _SubTabChip(
                                      label: 'Özet',
                                      active: _activeTab == 0,
                                      onTap: () =>
                                          setState(() => _activeTab = 0),
                                    ),
                                    _SubTabChip(
                                      label:
                                          'Kayıtlar (${activeMode == AnalysisMode.exams ? examsFiltered.length : questionFiltered.length})',
                                      active: _activeTab == 1,
                                      onTap: () =>
                                          setState(() => _activeTab = 1),
                                    ),
                                    _SubTabChip(
                                      label: 'AI Koç',
                                      active: _activeTab == 2,
                                      onTap: () =>
                                          setState(() => _activeTab = 2),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                        child: _ModeSelector(
                          mode: activeMode,
                          examsEnabled: true,
                          questionsEnabled: true,
                          onChanged: (mode) => setState(() => _mode = mode),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: colors.subtleFill,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: colors.border),
                          ),
                          child: Row(
                            children: [
                              _SubTabChip(
                                label: 'Özet',
                                active: _activeTab == 0,
                                onTap: () => setState(() => _activeTab = 0),
                              ),
                              _SubTabChip(
                                label:
                                    'Kayıtlar (${activeMode == AnalysisMode.exams ? examsFiltered.length : questionFiltered.length})',
                                active: _activeTab == 1,
                                onTap: () => setState(() => _activeTab = 1),
                              ),
                              _SubTabChip(
                                label: 'AI Koç',
                                active: _activeTab == 2,
                                onTap: () => setState(() => _activeTab = 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_hasActiveFilters)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (_rangeFilter != _RangeFilter.days7)
                              InputChip(
                                label: Text(_rangeFilterLabel(_rangeFilter)),
                                visualDensity: VisualDensity.compact,
                                onDeleted: () => setState(() {
                                  _rangeFilter = _RangeFilter.days7;
                                  _customRange = null;
                                }),
                              ),
                            if (activeTag != 'Tümü')
                              InputChip(
                                label: Text(activeTag),
                                visualDensity: VisualDensity.compact,
                                onDeleted: () => setState(() {
                                  _selectedTag = 'Tümü';
                                  _selectedSubject = 'Tümü';
                                }),
                              ),
                            if (activeMode == AnalysisMode.exams &&
                                activeExamScope != 'Tümü')
                              InputChip(
                                label: Text(activeExamScope),
                                visualDensity: VisualDensity.compact,
                                onDeleted: () => setState(
                                    () => _selectedExamScope = 'Tümü'),
                              ),
                            if (activeMode == AnalysisMode.questions &&
                                activeSubject != 'Tümü')
                              InputChip(
                                label: Text(activeSubject),
                                visualDensity: VisualDensity.compact,
                                onDeleted: () =>
                                    setState(() => _selectedSubject = 'Tümü'),
                              ),
                          ],
                        ),
                      ),
                    ),

                  // TAB 0: ÖZET (Trend, 2 KPI, Compare/Branch or Weak Topics, Weekly Targets)
                  if (_activeTab == 0) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: hasActiveData
                            ? _TrendCard(metrics: metrics)
                            : _ModeEmptyState(
                                mode: activeMode,
                                onAddExam: () =>
                                    _openEntry(context, EntryType.mockExam),
                                onAddQuestion: () =>
                                    _openEntry(context, EntryType.question),
                              ),
                      ),
                    ),
                    if (hasActiveData)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: _MetricCard(
                                  title: metrics.leftTitle,
                                  value: metrics.leftValue,
                                  subtitle: metrics.leftSubtitle,
                                  accent: metrics.leftAccent(context),
                                  footer: _MiniSparkline(
                                    values: metrics.trend,
                                    color: metrics.leftAccent(context),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _MetricCard(
                                  title: metrics.rightTitle,
                                  value: metrics.rightValue,
                                  subtitle: metrics.rightSubtitle,
                                  accent: metrics.rightAccent(context),
                                  footer: _MiniBars(
                                    values: metrics.trend,
                                    color: metrics.rightAccent(context),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (hasActiveData && activeMode == AnalysisMode.exams)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          child: _ExamCompareCard(
                            exams: _recentExams(examsFiltered, limit: 10),
                          ),
                        ),
                      ),
                    if (hasActiveData && activeMode == AnalysisMode.exams)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          child: _ExamBranchCard(
                            stats: _buildExamBranchStats(examsFiltered),
                          ),
                        ),
                      ),
                    if (activeMode == AnalysisMode.questions)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          child: _WeakTopicsCard(
                            topics: weakTopics,
                            onAiSummary: () => _requestAiSummary(
                              context,
                              repository,
                              activeMode,
                              metrics,
                            ),
                            onStudy: (topic) {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => TopicDetailScreen(
                                    topic: topic.topic,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                        child: _WeeklyTargetCard(items: weeklyTargets),
                      ),
                    ),
                  ],

                  // TAB 1: KAYITLAR (Clean list of Mock Exams or Question Entries with Delete & Undo)
                  if (_activeTab == 1) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: !hasActiveData
                            ? _ModeEmptyState(
                                mode: activeMode,
                                onAddExam: () =>
                                    _openEntry(context, EntryType.mockExam),
                                onAddQuestion: () =>
                                    _openEntry(context, EntryType.question),
                              )
                            : activeMode == AnalysisMode.exams
                                ? _ExamHistoryCard(
                                    exams: examsFiltered,
                                    initiallyExpanded: true,
                                  )
                                : _QuestionHistoryCard(
                                    entries: questionFiltered,
                                    initiallyExpanded: true,
                                  ),
                      ),
                    ),
                  ],

                  // TAB 2: AI KOÇ (Weekly Report, AI Strategist / Question Hunter, Error Insights)
                  if (_activeTab == 2) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: RepaintBoundary(
                          key: _weeklyReportKey,
                          child: _WeeklyReportCard(
                            summary: weeklySummary,
                            onShare: () => _shareWeeklyReportImage(
                              context,
                              _weeklyReportKey,
                              weeklySummary,
                            ),
                            onNewsletter: () => _requestAiNewsletter(
                              context,
                              repository,
                              weeklySummary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (hasActiveData && activeMode == AnalysisMode.questions)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          child: _AiQuestionHunterCard(
                            onPredict: () => _requestAiExamPrediction(
                              context,
                              repository,
                              weakTopics,
                            ),
                          ),
                        ),
                      ),
                    if (hasActiveData && activeMode == AnalysisMode.questions)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          child: _QuestionInsightCard(
                            tags: _buildWrongTagCounts(questionFiltered),
                            onAnalyze: () => _requestAiQuestionAnalysis(
                              context,
                              repository,
                              metrics as _QuestionMetrics,
                              weakTopics,
                            ),
                          ),
                        ),
                      ),
                    if (hasActiveData && activeMode == AnalysisMode.exams)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                          child: _AiExamStrategistCard(
                            onAnalyze: () => _requestAiStrategy(
                              context,
                              repository,
                              examsFiltered,
                            ),
                          ),
                        ),
                      ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 120)),
                ],
              );
            },
          );
        },
      ),
    );
  }

  void _openFilterSheet(
    BuildContext context, {
    required List<String> tags,
    required List<String> examScopes,
    required List<String> subjects,
  }) {
    final colors = AppColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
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
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Analiz Filtreleri',
                            style: Theme.of(sheetContext)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                        if (_hasActiveFilters)
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _rangeFilter = _RangeFilter.days7;
                                _customRange = null;
                                _selectedTag = 'Tümü';
                                _selectedSubject = 'Tümü';
                                _selectedExamScope = 'Tümü';
                              });
                              setModalState(() {});
                            },
                            child: const Text('Sıfırla'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Tarih Aralığı',
                      style: Theme.of(sheetContext)
                          .textTheme
                          .labelMedium
                          ?.copyWith(color: colors.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    _RangeSelector(
                      selected: _rangeFilter,
                      onSelect: (value) async {
                        if (value == _RangeFilter.custom) {
                          final range = await showDateRangePicker(
                            context: sheetContext,
                            firstDate: DateTime(DateTime.now().year - 1),
                            lastDate: DateTime(DateTime.now().year + 1),
                          );
                          if (range == null) return;
                          setState(() {
                            _customRange = range;
                            _rangeFilter = _RangeFilter.custom;
                          });
                          setModalState(() {});
                          return;
                        }
                        setState(() {
                          _customRange = null;
                          _rangeFilter = value;
                        });
                        setModalState(() {});
                      },
                    ),
                    if (tags.length > 1) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Sınav / Kategori',
                        style: Theme.of(sheetContext)
                            .textTheme
                            .labelMedium
                            ?.copyWith(color: colors.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Tümü', ...tags].map((tag) {
                          return ChoiceChip(
                            label: Text(tag),
                            selected: _selectedTag == tag,
                            onSelected: (_) {
                              setState(() {
                                _selectedTag = tag;
                                _selectedSubject = 'Tümü';
                              });
                              setModalState(() {});
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    if (_mode == AnalysisMode.exams &&
                        examScopes.length > 1) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Deneme Türü',
                        style: Theme.of(sheetContext)
                            .textTheme
                            .labelMedium
                            ?.copyWith(color: colors.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Tümü', ...examScopes].map((scope) {
                          return ChoiceChip(
                            label: Text(scope),
                            selected: _selectedExamScope == scope,
                            onSelected: (_) {
                              setState(() => _selectedExamScope = scope);
                              setModalState(() {});
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    if (_mode == AnalysisMode.questions &&
                        subjects.length > 1) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Ders',
                        style: Theme.of(sheetContext)
                            .textTheme
                            .labelMedium
                            ?.copyWith(color: colors.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Tümü', ...subjects].map((subj) {
                          return ChoiceChip(
                            label: Text(subj),
                            selected: _selectedSubject == subj,
                            onSelected: (_) {
                              setState(() => _selectedSubject = subj);
                              setModalState(() {});
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Uygula'),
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

  void _openEntry(BuildContext context, EntryType type) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => EntryWizardScreen(type: type),
      ),
    );
  }
}

String _rangeFilterLabel(_RangeFilter filter) {
  switch (filter) {
    case _RangeFilter.days7:
      return 'Son 7 Gün';
    case _RangeFilter.days30:
      return 'Son 30 Gün';
    case _RangeFilter.days90:
      return 'Son 90 Gün';
    case _RangeFilter.custom:
      return 'Özel Aralık';
  }
}

class _SubTabChip extends StatelessWidget {
  const _SubTabChip({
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
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: active ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: active && !colors.isDark
                ? [
                    BoxShadow(
                      color: colors.cardShadow,
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : const [],
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: active ? colors.primary : colors.textSecondary,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                ),
          ),
        ),
      ),
    );
  }
}

Future<void> _requestAiSummary(
  BuildContext context,
  AppRepository repository,
  AnalysisMode mode,
  _AnalysisMetrics metrics,
) async {
  final apiKey = repository.geminiApiKey.value;
  if (apiKey.isEmpty) {
    _showSnack(context, 'Gemini anahtarını profilden ekle.');
    return;
  }

  debugPrint('AnalizScreen: _requestAiSummary. Repo Model Değeri: "${repository.geminiModel.value}"');

  final prompt = '''
Sınav çalışması için mentor gibi özet ve aksiyon önerisi yaz.
Veriler:
Analiz Türü: ${metrics.title}
Değer: ${metrics.value} ${metrics.unit}
Değişim: %${(metrics.delta * 100).toStringAsFixed(1)}
${metrics.leftTitle}: ${metrics.leftValue}
${metrics.rightTitle}: ${metrics.rightValue}
Trend: ${metrics.trend.take(10).join(', ')}...

Kullanıcı için 3 maddelik kısa, net ve motive edici bir aksiyon planı oluştur.
''';

  final closeLoading = _showLoadingDialog(context, 'AI özet hazırlanıyor...');
  try {
    final client = GeminiClient();
    final model = repository.geminiModel.value.isEmpty
        ? 'gemini-1.5-flash-latest'
        : repository.geminiModel.value;
    
    debugPrint('AnalizScreen: Kullanılacak Model: $model');

    final result = await client.generateText(
      apiKey: apiKey,
      prompt: prompt,
      model: model,
    );
    await repository.incrementAiRequestCount();
    
    closeLoading();

    if (!context.mounted) {
      return;
    }
    // Navigator.of(context).pop();
    if (repository.aiNotificationsEnabled.value) {
      await repository.addNotification(
        AppNotification(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          title: 'AI Analiz Özeti',
          body: result.length > 140 ? '${result.substring(0, 140)}…' : result,
          createdAt: DateTime.now(),
        ),
      );
    }
    if (!context.mounted) {
      return;
    }
    await _showResultDialog(context, 'AI Özet', result);
  } catch (e) {
    debugPrint('AnalizScreen: Hata: $e');
    
    closeLoading();

    if (!context.mounted) {
      return;
    }
    // Navigator.of(context).pop();
    
    String message = 'AI özet alınamadı.';
    if (e.toString().contains('429')) {
      message = 'API kotası aşıldı. Lütfen biraz bekleyin veya model değiştirin.';
    } else if (e.toString().contains('404')) {
      message = 'Seçilen model bu API anahtarı ile kullanılamıyor.';
    } else if (e.toString().contains('503')) {
      message = 'AI servisi yoğun. Lütfen daha sonra deneyin.';
    }
    
    _showSnack(context, message);
  }
}

Future<void> _requestAiQuestionAnalysis(
  BuildContext context,
  AppRepository repository,
  _QuestionMetrics metrics,
List<TopicProgress> weakTopics,
) async {
  final apiKey = repository.geminiApiKey.value;
  if (apiKey.isEmpty) {
    _showSnack(context, 'Gemini anahtarını profilden ekle.');
    return;
  }
  
  debugPrint('AnalizScreen: _requestAiQuestionAnalysis. Repo Model Değeri: "${repository.geminiModel.value}"');

  final weakLabel = weakTopics.isEmpty
      ? 'Henüz zayıf konu yok.'
      : weakTopics.map((e) => e.topic.title).take(3).join(', ');

  final avgMinutes = metrics.avgMinutesPerQuestion == 0
      ? '-'
      : _formatAverageMinutes(metrics.avgMinutesPerQuestion);

  final prompt = '''
Sınav soru analizi yap. Hatalı eğilimleri ve hız/performans darboğazını çıkar.
Veriler:
Toplam: ${metrics.totalQuestions}, Doğru: ${metrics.correct}, Yanlış: ${metrics.wrong}
Ortalama Süre: $avgMinutes
Zayıf Konular: $weakLabel
''';

  final closeLoading = _showLoadingDialog(context, 'AI soru analizi hazırlanıyor...');
  try {
    final client = GeminiClient();
    final model = repository.geminiModel.value.isEmpty
        ? 'gemini-1.5-flash-latest'
        : repository.geminiModel.value;
    
    debugPrint('AnalizScreen: Kullanılacak Model: $model');

    final result = await client.generateText(
      apiKey: apiKey,
      prompt: prompt,
      model: model,
    );
    await repository.incrementAiRequestCount();
    
    closeLoading();

    if (!context.mounted) {
      return;
    }
    // Navigator.of(context).pop();
    if (repository.aiNotificationsEnabled.value) {
      await repository.addNotification(
        AppNotification(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          title: 'AI Soru Analizi',
          body: result.length > 140 ? '${result.substring(0, 140)}…' : result,
          createdAt: DateTime.now(),
        ),
      );
    }
    if (!context.mounted) {
      return;
    }
    await _showResultDialog(context, 'AI Soru Analizi', result);
  } catch (e) {
    debugPrint('AnalizScreen: Hata: $e');
    
    closeLoading();

    if (!context.mounted) {
      return;
    }
    // Navigator.of(context).pop();
    
    String message = 'AI soru analizi alınamadı.';
    if (e.toString().contains('429')) {
      message = 'API kotası aşıldı. Lütfen biraz bekleyin veya model değiştirin.';
    } else if (e.toString().contains('404')) {
      message = 'Seçilen model bu API anahtarı ile kullanılamıyor.';
    } else if (e.toString().contains('503')) {
      message = 'AI servisi yoğun. Lütfen daha sonra deneyin.';
    }
    
    _showSnack(context, message);
  }
}

Future<void> _requestAiExamPrediction(
  BuildContext context,
  AppRepository repository,
  List<TopicProgress> weakTopics,
) async {
  final apiKey = repository.geminiApiKey.value;
  if (apiKey.isEmpty) {
    _showSnack(context, 'Gemini anahtarını profilden ekle.');
    return;
  }

    final prompt = '''
Sen bir Sınav Soru Avcısı ve mentörsün. Kullanıcının şu anki zayıf olduğu konular şunlar:
${weakTopics.map((t) => '- ${t.topic.title} (${t.topic.subject}) -> Başarı: %${(t.accuracy * 100).round()}').join('\n')}

Görev:
1. Bu konuların hangi sınava (KPSS, YKS, DGS vb.) ait olduğunu içerikten tespit et.
2. İlgili sınavın son 10 yıllık çıkmış soru dağılımlarını ve konu ağırlıklarını baz al.
3. Hangi konuya ne kadar yüklenilmesi gerektiğini sayısal öncelik (1-10) vererek anlat.
''';

  final closeLoading = _showLoadingDialog(context, 'Soru avcısı analiz yapıyor...');
  try {
    final client = GeminiClient();
    final model = repository.geminiModel.value.isEmpty
        ? 'gemini-1.5-flash-latest'
        : repository.geminiModel.value;

    final result = await client.generateText(
      apiKey: apiKey,
      prompt: prompt,
      model: model,
    );
    await repository.incrementAiRequestCount();
    
    closeLoading();

    if (!context.mounted) return;
    await _showResultDialog(context, 'AI Soru Avcısı Tahminleri', result);
  } catch (_) {
    closeLoading();
    if (!context.mounted) return;
    _showSnack(context, 'Analiz alınamadı.');
  }
}

class _AiQuestionHunterCard extends StatelessWidget {
  const _AiQuestionHunterCard({required this.onPredict});
  final VoidCallback onPredict;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.radar, color: Colors.orangeAccent),
              ),
              const SizedBox(width: 12),
              Text(
                'AI Soru Avcısı',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.of(context).textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Zayıf olduğun konuları ve ilgili sınav/ders ağırlıklarını analiz ederek çalışman gereken kritik noktaları öne çıkarır.',
            style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onPredict,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orangeAccent.withOpacity(0.8),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.psychology),
              label: const Text('Analizi Başlat'),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _requestAiNewsletter(
  BuildContext context,
  AppRepository repository,
  String rawSummary,
) async {
  final apiKey = repository.geminiApiKey.value;
  if (apiKey.isEmpty) {
    _showSnack(context, 'Gemini anahtarını profilden ekle.');
    return;
  }

  final prompt = '''
Sen sınav adayı için bir mentörsün. Aşağıdaki haftalık çalışma özetini al ve profesyonel, motive edici bir "Haftalık Performans Bülteni" hazırla.
Veriler:
$rawSummary

Bülten yapısı:
1) Geçen Haftanın Panoraması (Şık bir başlık ile)
2) Güçlü ve Zayıf Yanlar Analizi
3) Gelecek Hafta İçin 3 Kritik Tavsiye
4) Kapanış Motivasyon Cümlesi

Bülteni Markdown formatında, paylaşılmaya uygun şık bir şekilde yaz.
''';

  final closeLoading = _showLoadingDialog(context, 'Bülten hazırlanıyor...');
  try {
    final client = GeminiClient();
    final model = repository.geminiModel.value.isEmpty
        ? 'gemini-1.5-flash-latest'
        : repository.geminiModel.value;

    final result = await client.generateText(
      apiKey: apiKey,
      prompt: prompt,
      model: model,
    );
    await repository.incrementAiRequestCount();
    
    closeLoading();

    if (!context.mounted) return;
    
    await _showResultDialog(context, 'Haftalık AI Bülteni', result);
    
    // Suggest sharing
    final confirmShare = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bülteni Paylaş'),
        content: const Text('Bu bülteni arkadaşlarınla veya kendine not olarak paylaşmak ister misin?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Hayır')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Evet, Paylaş')),
        ],
      ),
    );

      if (confirmShare == true && result.isNotEmpty) {
        await Share.share(result, subject: 'Haftalık Performans Bültenim');
      }

  } catch (e) {
    closeLoading();
    if (!context.mounted) return;
    _showSnack(context, 'Bülten oluşturulamadı.');
  }
}

Future<void> Function() _showLoadingDialog(BuildContext context, String title) {
  bool isOpen = true;
  AiLoadingDialog.show(context, status: title).then((_) => isOpen = false);
  return () async {
    if (isOpen && context.mounted) {
      Navigator.of(context).pop();
    }
  };
}

Future<void> _showResultDialog(
  BuildContext context,
  String title,
  String content,
) {
  return AiResponseDialog.show(context, title, content);
}

void _showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

String _buildWeeklyQuestionSummary(List<QuestionEntry> questions) {
  final now = DateTime.now();
  final last7Questions = questions
      .where((entry) => now.difference(entry.createdAt).inDays < 7)
      .toList();
  final totalQuestions = last7Questions.fold<int>(
    0,
    (sum, entry) => sum + entry.total,
  );
  final totalMinutes = last7Questions.fold<int>(
    0,
    (sum, entry) => sum + entry.minutes,
  );
  
  // Ortalama doğruluk
  final totalCorrect = last7Questions.fold<int>(0, (sum, e) => sum + e.correct);
  final accuracy = totalQuestions == 0 ? 0.0 : totalCorrect / totalQuestions;

  return [
    'Haftalık Soru Özeti',
    '- Toplam soru: $totalQuestions',
    '- Toplam süre: $totalMinutes dk',
    '- Doğruluk: %${(accuracy * 100).toStringAsFixed(1)}',
  ].join('\n');
}

String _buildWeeklyExamSummary(List<MockExam> exams) {
  final now = DateTime.now();
  final last7Exams = exams
      .where((exam) => now.difference(exam.createdAt).inDays < 7)
      .toList();
  final examCount = last7Exams.length;
  final avgNet = last7Exams.isEmpty
      ? 0
      : last7Exams.fold<double>(0, (sum, exam) => sum + exam.totalNet) /
          last7Exams.length;
  final totalMinutes = last7Exams.fold<int>(0, (sum, e) => sum + e.minutes);

  return [
    'Haftalık Deneme Özeti',
    '- Deneme sayısı: $examCount',
    '- Ortalama net: ${avgNet.toStringAsFixed(1)}',
    '- Toplam süre: $totalMinutes dk',
  ].join('\n');
}

List<_WeeklyTargetItem> _buildWeeklyQuestionTargets(
  List<QuestionEntry> questions,
  int dailyGoal,
) {
  if (questions.isEmpty) {
    return [];
  }
  final now = DateTime.now();
  final items = <_WeeklyTargetItem>[];
  for (var i = 3; i >= 0; i--) {
    final weekStart = _startOfWeek(now.subtract(Duration(days: 7 * i)));
    final weekEnd = weekStart.add(const Duration(days: 7));
    final total = questions
        .where((entry) =>
            !entry.createdAt.isBefore(weekStart) &&
            entry.createdAt.isBefore(weekEnd))
        .fold<int>(0, (sum, entry) => sum + entry.total);
    items.add(
      _WeeklyTargetItem(
        label: _formatShortDayMonth(weekStart),
        actual: total,
        target: dailyGoal * 7,
      ),
    );
  }
  return items;
}

List<_WeeklyTargetItem> _buildWeeklyExamTargets(List<MockExam> exams) {
  const weeklyTarget = 2;

  if (exams.isEmpty) {
    return [];
  }
  final now = DateTime.now();
  final items = <_WeeklyTargetItem>[];
  for (var i = 3; i >= 0; i--) {
    final weekStart = _startOfWeek(now.subtract(Duration(days: 7 * i)));
    final weekEnd = weekStart.add(const Duration(days: 7));
    final count = exams
        .where((exam) =>
            !exam.createdAt.isBefore(weekStart) &&
            exam.createdAt.isBefore(weekEnd))
        .length;
    items.add(
      _WeeklyTargetItem(
        label: _formatShortDayMonth(weekStart),
        actual: count,
        target: weeklyTarget,
      ),
    );
  }
  return items;
}

String _formatShortDayMonth(DateTime date) {
  const months = [
    'Oca',
    'Şub',
    'Mar',
    'Nis',
    'May',
    'Haz',
    'Tem',
    'Ağu',
    'Eyl',
    'Eki',
    'Kas',
    'Ara',
  ];
  return '${date.day} ${months[date.month - 1]}';
}

DateTime _startOfWeek(DateTime date) {
  final weekday = date.weekday == DateTime.sunday ? 7 : date.weekday;
  final diff = weekday - DateTime.monday;
  final normalized = DateTime(date.year, date.month, date.day);
  return normalized.subtract(Duration(days: diff));
}

enum _RangeFilter { days7, days30, days90, custom }

List<QuestionEntry> _filterQuestions(
List<QuestionEntry> entries,
  DateTime start,
  DateTime end,
) {
  if (entries.isEmpty) {
    return entries;
  }
  return entries
      .where((entry) =>
          !entry.createdAt.isBefore(start) && entry.createdAt.isBefore(end))
      .toList();
}

List<MockExam> _filterExams(
List<MockExam> exams,
  DateTime start,
  DateTime end,
) {
  if (exams.isEmpty) {
    return exams;
  }
  return exams
      .where((exam) =>
          !exam.createdAt.isBefore(start) && exam.createdAt.isBefore(end))
      .toList();
}

DateTimeRange _getDateRange(_RangeFilter filter, DateTimeRange? customRange) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTime start;
  DateTime end = today.add(const Duration(days: 1));

  switch (filter) {
    case _RangeFilter.days7:
      start = today.subtract(Duration(days: today.weekday - 1));
      end = start.add(const Duration(days: 7));
      break;
    case _RangeFilter.days30:
      start = today.subtract(const Duration(days: 29));
      break;
    case _RangeFilter.days90:
      start = today.subtract(const Duration(days: 89));
      break;
    case _RangeFilter.custom:
      if (customRange != null) {
        start = DateTime(
          customRange.start.year,
          customRange.start.month,
          customRange.start.day,
        );
        end = DateTime(
          customRange.end.year,
          customRange.end.month,
          customRange.end.day,
        ).add(const Duration(days: 1));
      } else {
        start = today.subtract(Duration(days: today.weekday - 1));
      }
      break;
  }
  return DateTimeRange(start: start, end: end);
}

Future<void> _shareWeeklyReportImage(
  BuildContext context,
  GlobalKey key,
  String summary,
) async {
  final boundary =
      key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) {
    await Share.share(summary, subject: 'Kıstas - Haftalık Rapor');
    return;
  }
  if (boundary.debugNeedsPaint) {
    await Future.delayed(const Duration(milliseconds: 60));
  }
  final image = await boundary.toImage(pixelRatio: 3);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  if (byteData == null) {
    await Share.share(summary, subject: 'Kıstas - Haftalık Rapor');
    return;
  }
  final bytes = byteData.buffer.asUint8List();
  final dir = await getTemporaryDirectory();
  final file = File(
    '${dir.path}/weekly_report_${DateTime.now().millisecondsSinceEpoch}.png',
  );
  await file.writeAsBytes(bytes);
  if (!context.mounted) {
    return;
  }
  await Share.shareXFiles(
    [XFile(file.path)],
    text: 'Kıstas haftalık rapor',
  );
}

enum AnalysisMode { exams, questions }

class _Header extends StatelessWidget {
  const _Header({
    required this.hasActiveFilters,
    required this.onOpenFilters,
    required this.onShare,
  });

  final bool hasActiveFilters;
  final VoidCallback onOpenFilters;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(canPop ? 8 : 20, 14, 16, 4),
      child: Row(
        children: [
          if (canPop) ...[
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            'Analiz',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
          ),
          const Spacer(),
          Tooltip(
            message: 'Filtrele',
            child: InkWell(
              onTap: onOpenFilters,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(Icons.tune_rounded,
                        color: colors.textPrimary, size: 20),
                    if (hasActiveFilters)
                      Positioned(
                        right: 7,
                        top: 7,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: 'Raporu Paylaş',
            child: InkWell(
              onTap: onShare,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: Icon(Icons.ios_share_rounded,
                    color: colors.textPrimary, size: 19),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({
    required this.mode,
    required this.examsEnabled,
    required this.questionsEnabled,
    required this.onChanged,
  });

  final AnalysisMode mode;
  final bool examsEnabled;
  final bool questionsEnabled;
  final ValueChanged<AnalysisMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(6),
      radius: BorderRadius.circular(18),
      child: Row(
        children: [
          _ModeChip(
            label: 'Deneme',
            active: mode == AnalysisMode.exams,
            enabled: examsEnabled,
            onTap: examsEnabled ? () => onChanged(AnalysisMode.exams) : null,
          ),
          _ModeChip(
            label: 'Soru',
            active: mode == AnalysisMode.questions,
            enabled: questionsEnabled,
            onTap: questionsEnabled
                ? () => onChanged(AnalysisMode.questions)
                : null,
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.active,
    required this.enabled,
    this.onTap,
  });

  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.of(context).primary : AppColors.of(context).textSecondary;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? AppColors.of(context).primary.withOpacity(0.25) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: enabled ? color : AppColors.of(context).textMuted,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
      ),
    );
  }
}

class _RangeSelector extends StatelessWidget {
  const _RangeSelector({required this.selected, required this.onSelect});

  final _RangeFilter selected;
  final ValueChanged<_RangeFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(6),
      radius: BorderRadius.circular(20),
      child: Row(
        children: [
          _RangeChip(
            label: 'Hafta',
            active: selected == _RangeFilter.days7,
            onTap: () => onSelect(_RangeFilter.days7),
          ),
          _RangeChip(
            label: '30 Gün',
            active: selected == _RangeFilter.days30,
            onTap: () => onSelect(_RangeFilter.days30),
          ),
          _RangeChip(
            label: '90 Gün',
            active: selected == _RangeFilter.days90,
            onTap: () => onSelect(_RangeFilter.days90),
          ),
          _RangeChip(
            label: 'Özel',
            active: selected == _RangeFilter.custom,
            onTap: () => onSelect(_RangeFilter.custom),
          ),
        ],
      ),
    );
  }
}

class _RangeChip extends StatelessWidget {
  const _RangeChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? AppColors.of(context).primary : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: active ? Theme.of(context).colorScheme.onPrimary : AppColors.of(context).textSecondary,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ),
    );
  }
}

class _ModeEmptyState extends StatelessWidget {
  const _ModeEmptyState({
    required this.mode,
    required this.onAddExam,
    required this.onAddQuestion,
  });

  final AnalysisMode mode;
  final VoidCallback onAddExam;
  final VoidCallback onAddQuestion;

  @override
  Widget build(BuildContext context) {
    final isExam = mode == AnalysisMode.exams;
    final title = isExam ? 'Deneme verisi yok' : 'Soru verisi yok';
    final message = isExam
        ? 'Bu aralıkta deneme kaydı bulunamadı. Yeni deneme ekleyebilirsin.'
        : 'Bu aralıkta soru kaydı bulunamadı. Yeni soru kaydı ekleyebilirsin.';
    final actionLabel = isExam ? 'Deneme Ekle' : 'Soru Ekle';
    final onTap = isExam ? onAddExam : onAddQuestion;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.of(context).surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.of(context).textPrimary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          SizedBox(height: 8),
          Text(
            message,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.of(context).textSecondary,
                ),
          ),
          SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onTap,
              child: Text(actionLabel),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.metrics});

  final _AnalysisMetrics metrics;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      metrics.title,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.of(context).textSecondary,
                          ),
                    ),
                    SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          metrics.value,
                          style: Theme.of(context)
                              .textTheme
                              .displaySmall
                              ?.copyWith(
                                color: AppColors.of(context).textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        SizedBox(width: 6),
                        Text(
                          metrics.unit,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: AppColors.of(context).textSecondary,
                              ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              _DeltaChip(delta: metrics.delta),
            ],
          ),
          SizedBox(height: 16),
          SizedBox(
            height: 140,
            child: _TrendChart(values: metrics.trend, accent: metrics.accent(context)),
          ),
          SizedBox(height: 8),
          _TrendAxis(labels: metrics.axisLabels),
        ],
      ),
    );
  }
}

class _DeltaChip extends StatelessWidget {
  const _DeltaChip({required this.delta});

  final double delta;

  @override
  Widget build(BuildContext context) {
    final positive = delta >= 0;
    final color = positive ? AppColors.of(context).success : AppColors.of(context).danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(
            positive ? Icons.trending_up : Icons.trending_down,
            size: 14,
            color: color,
          ),
          SizedBox(width: 4),
          Text(
            '%${(delta * 100).abs().toStringAsFixed(1)}',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _TrendChart extends StatelessWidget {
  const _TrendChart({required this.values, required this.accent});

  final List<double> values;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return Center(
        child: Text(
          'Grafik için veri yok',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.of(context).textSecondary,
              ),
        ),
      );
    }
    final colors = AppColors.of(context);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _TrendPainter(
          values,
          accent,
          gridColor: colors.divider,
          pointFill: colors.surface,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(
    this.values,
    this.accent, {
    required this.gridColor,
    required this.pointFill,
  });

  final List<double> values;
  final Color accent;
  final Color gridColor;
  final Color pointFill;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) {
      return;
    }
    final minValue = values.reduce(min);
    final maxValue = values.reduce(max);
    final range = maxValue - minValue == 0 ? 1 : maxValue - minValue;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 1; i <= 3; i++) {
      final y = size.height * (i / 4);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final linePath = Path();
    final fillPath = Path();

    final divisor = values.length > 1 ? (values.length - 1) : 1;
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width / 2
          : size.width * (i / divisor);
      final normalized = (values[i] - minValue) / range;
      final y = size.height - (normalized * size.height);
      if (i == 0) {
        linePath.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        linePath.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          accent.withValues(alpha: 0.25),
          accent.withValues(alpha: 0.02),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.fill;

    final linePaint = Paint()
      ..color = accent
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(linePath, linePaint);

    final lastX = size.width;
    final lastNormalized = (values.last - minValue) / range;
    final lastY = size.height - (lastNormalized * size.height);
    final pointPaint = Paint()..color = pointFill;
    final outlinePaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawCircle(Offset(lastX, lastY), 4, pointPaint);
    canvas.drawCircle(Offset(lastX, lastY), 6, outlinePaint);
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.accent != accent ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.pointFill != pointFill;
  }
}

class _TrendAxis extends StatelessWidget {
  const _TrendAxis({required this.labels});

  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: labels
          .map(
            (label) => Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.of(context).textMuted,
                    letterSpacing: 1,
                  ),
            ),
          )
          .toList(),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.accent,
    this.footer,
  });

  final String title;
  final String value;
  final String subtitle;
  final Color accent;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      radius: BorderRadius.circular(22),
      padding: EdgeInsets.zero,
      child: Stack(
        children: [
          // Background chart/sparkline (positioned)
          if (footer != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 60,
              child: Opacity(
                opacity: 0.15,
                child: footer!,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 4,
                      height: 16,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      title,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.of(context).textSecondary,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.of(context).textMuted,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniSparkline extends StatelessWidget {
  const _MiniSparkline({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (values.length < 2) {
      return SizedBox.shrink();
    }
    return CustomPaint(
      painter: _SparklinePainter(values: values, color: color),
      child: SizedBox.expand(),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
void paint(Canvas canvas, Size size) {
    final minValue = values.reduce(min);
    final maxValue = values.reduce(max);
    final range = max(1.0, maxValue - minValue);
    final path = Path();
    final divisor = values.length - 1;
    for (var i = 0; i < values.length; i++) {
      final x = size.width * (i / divisor);
      final normalized = (values[i] - minValue) / range;
      final y = size.height - (normalized * size.height);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.color != color;
  }
}

class _MiniBars extends StatelessWidget {
  const _MiniBars({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) {
      return SizedBox.shrink();
    }
    final maxValue = values.reduce(max);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: values.take(7).map((value) {
        final ratio = maxValue == 0 ? 0.0 : value / maxValue;
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Container(
              height: 6 + (ratio * 26),
              decoration: BoxDecoration(
                color: color.withOpacity(value == values.last ? 0.9 : 0.3),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _WeakTopicsCard extends StatelessWidget {
  const _WeakTopicsCard({
    required this.topics,
    required this.onAiSummary,
    required this.onStudy,
  });

  final List<TopicProgress> topics;
  final VoidCallback onAiSummary;
  final ValueChanged<TopicProgress> onStudy;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Dikkat Gerektiren Konular',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.of(context).textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              TextButton(
                onPressed: onAiSummary,
                child: Text(
                  'AI Özet',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.of(context).primaryLight,
                      ),
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          if (topics.isEmpty)
            Text(
              'Henüz zayıf konu tespiti yapılmadı.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
            )
          else
            Column(
              children: topics
                  .map((topic) => _WeakTopicRow(
                        topic: topic,
                        onStudy: () => onStudy(topic),
                      ))
                  .toList(),
            ),
        ],
      ),
    );
  }
}

class _WeakTopicRow extends StatelessWidget {
  const _WeakTopicRow({required this.topic, required this.onStudy});

  final TopicProgress topic;
  final VoidCallback onStudy;

  @override
  Widget build(BuildContext context) {
    final accuracyPercent = (topic.accuracy * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  topic.topic.title,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.of(context).textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  '${topic.topic.subject} • ${topic.totalQuestions} çözülen',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.of(context).textSecondary,
                      ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '%$accuracyPercent',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.of(context).warning,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              Text(
                'Doğruluk',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.of(context).textMuted,
                    ),
              ),
            ],
          ),
          SizedBox(width: 12),
          OutlinedButton(
            onPressed: onStudy,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: AppColors.of(context).border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text('Çalış'),
          ),
        ],
      ),
    );
  }
}

class _QuestionInsightCard extends StatelessWidget {
  const _QuestionInsightCard({
    required this.tags,
    required this.onAnalyze,
  });

  final Map<String, int> tags;
  final VoidCallback onAnalyze;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AI Soru Analizi',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.of(context).textPrimary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          SizedBox(height: 8),
          Text(
            'Yanlış eğilimlerini ve hız darboğazını yorumlar.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.of(context).textSecondary,
                ),
          ),
          SizedBox(height: 10),
          if (tags.isEmpty)
            Text(
              'Yanlış türü etiketlenmedi.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textMuted,
                  ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tags.entries
                  .map(
                    (entry) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.of(context).primary.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.of(context).primary),
                      ),
                      child: Text(
                        '${entry.key} • ${entry.value}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.of(context).textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onAnalyze,
              icon: Icon(Icons.psychology_alt),
              label: Text('Analiz Al'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExamCompareCard extends StatelessWidget {
  const _ExamCompareCard({required this.exams});

  final List<MockExam> exams;

  @override
  Widget build(BuildContext context) {
    final points = exams.map((exam) => exam.totalNet).toList();
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Deneme Kıyas Grafiği',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.of(context).textPrimary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          SizedBox(height: 8),
          if (exams.isEmpty)
            Text(
              'Henüz deneme eklenmedi.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
            )
          else ...[
            RepaintBoundary(
              child: SizedBox(
                height: 140,
                child: CustomPaint(
                  painter: _LineChartPainter(
                    values: points,
                    primaryColor: AppColors.of(context).primary,
                    primaryLightColor: AppColors.of(context).primaryLight,
                    gridColor: AppColors.of(context).divider,
                    dotFill: AppColors.of(context).surface,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Column(
              children: exams.reversed
                  .map(
                    (exam) => _BarRow(
                      label: exam.title,
                      valueLabel:
                          '${exam.dateLabel} • ${exam.totalNet.toStringAsFixed(1)} net • ${exam.minutes} dk',
                      ratio: (exam.totalNet / 120).clamp(0.0, 1.0),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({
    required this.values,
    required this.primaryColor,
    required this.primaryLightColor,
    required this.gridColor,
    required this.dotFill,
  });

  final List<double> values;
  final Color primaryColor;
  final Color primaryLightColor;
  final Color gridColor;
  final Color dotFill;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final maxValue = values.reduce(max);
    final minValue = values.reduce(min);
    final range = max(5.0, maxValue - minValue);
    final chartMin = minValue - (range * 0.1);
    final chartMax = maxValue + (range * 0.1);
    final chartRange = chartMax - chartMin;

    // Draw horizontal grid lines
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = size.height * (i / 4);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final path = Path();
    final fillPath = Path();
    final double stepX = values.length > 1 ? size.width / (values.length - 1) : size.width / 2;

    for (var i = 0; i < values.length; i++) {
      final x = values.length > 1 ? i * stepX : size.width / 2;
      final y = size.height - ((values[i] - chartMin) / chartRange * size.height);

      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }

    if (values.length > 1) {
      fillPath.lineTo(size.width, size.height);
      fillPath.close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            primaryColor.withValues(alpha: 0.2),
            primaryColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
      canvas.drawPath(fillPath, fillPaint);

      final linePaint = Paint()
        ..color = primaryColor
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, linePaint);
    }

    // Draw dots for each point
    final dotPaint = Paint()..color = dotFill;
    final dotOutlinePaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    for (var i = 0; i < values.length; i++) {
      final x = values.length > 1 ? i * stepX : size.width / 2;
      final y = size.height - ((values[i] - chartMin) / chartRange * size.height);
      canvas.drawCircle(Offset(x, y), 4, dotPaint);
      canvas.drawCircle(Offset(x, y), 6, dotOutlinePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.primaryLightColor != primaryLightColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.dotFill != dotFill;
  }
}

class _WeeklyTargetItem {
  const _WeeklyTargetItem({
    required this.label,
    required this.actual,
    required this.target,
  });

  final String label;
  final int actual;
  final int target;
}

class _WeeklyTargetCard extends StatelessWidget {
  const _WeeklyTargetCard({required this.items});

  final List<_WeeklyTargetItem> items;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Haftalık Hedef Grafiği',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.of(context).textPrimary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          SizedBox(height: 10),
          if (items.isEmpty)
            Text(
              'Hedef grafiği için yeterli veri yok.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
            )
          else
            Column(
              children: items
                  .map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.label,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: AppColors.of(context).textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                              Text(
                                '${item.actual}/${item.target}',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(color: AppColors.of(context).textSecondary),
                              ),
                            ],
                          ),
                          SizedBox(height: 6),
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: 1,
                                  minHeight: 6,
                                  backgroundColor: AppColors.of(context).subtleFill,
                                  valueColor:
                                      AlwaysStoppedAnimation<Color>(
                                          AppColors.of(context).subtleFill),
                                ),
                              ),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: item.target == 0
                                      ? 0
                                      : (item.actual / item.target)
                                          .clamp(0.0, 1.0),
                                  minHeight: 6,
                                  backgroundColor: Colors.transparent,
                                  valueColor:
                                      AlwaysStoppedAnimation<Color>(
                                          AppColors.of(context).primary),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }
}

class _WeeklyReportCard extends StatelessWidget {
  const _WeeklyReportCard({
    required this.summary,
    required this.onShare,
    required this.onNewsletter,
  });

  final String summary;
  final VoidCallback onShare;
  final VoidCallback onNewsletter;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Haftalık Rapor',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.of(context).textPrimary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          SizedBox(height: 8),
          Text(
            summary,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.of(context).textSecondary,
                  height: 1.4,
                ),
          ),
          SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onShare,
                  icon: Icon(Icons.share, size: 18),
                  label: Text('Paylaş'),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: onNewsletter,
                  icon: Icon(Icons.auto_awesome, size: 18),
                  label: Text('AI Bülten Al'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ExamBranchStat {
  const _ExamBranchStat({
    required this.subject,
    required this.avgNet,
    required this.avgMinutes,
  });

  final String subject;
  final double avgNet;
  final double avgMinutes;
}

class _ExamBranchCard extends StatelessWidget {
  const _ExamBranchCard({required this.stats});

  final List<_ExamBranchStat> stats;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Deneme Branş Analizi',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.of(context).textPrimary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          SizedBox(height: 12),
          if (stats.isEmpty)
            Text(
              'Branş netleri girilmedi. Deneme eklerken branş netlerini doldurabilirsin.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.of(context).textSecondary,
                  ),
            )
          else
            Column(
              children: stats
                  .map(
                    (item) => _BarRow(
                      label: item.subject,
                      valueLabel:
                          '${item.avgNet.toStringAsFixed(1)} net • ${item.avgMinutes.toStringAsFixed(0)} dk',
                      ratio: (item.avgNet / 20).clamp(0.0, 1.0),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.valueLabel,
    required this.ratio,
  });

  final String label;
  final String valueLabel;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.of(context).textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              Text(
                valueLabel,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.of(context).textSecondary,
                    ),
              ),
            ],
          ),
          SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: AppColors.of(context).subtleFill,
              valueColor:
                  AlwaysStoppedAnimation<Color>(AppColors.of(context).primary),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAddExam, required this.onAddQuestion});

  final VoidCallback onAddExam;
  final VoidCallback onAddQuestion;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                color: AppColors.of(context).subtleFill,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: AppColors.of(context).border),
              ),
              child: Center(
                child: Icon(Icons.bar_chart, color: AppColors.of(context).textMuted, size: 50),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Henüz Veri Yok',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: AppColors.of(context).textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 12),
            Text(
              'Önce 3 deneme veya soru kaydı ekle — trendleri çıkarmak için buradan takip et.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.of(context).textSecondary,
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 32),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onAddQuestion,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: const Text('Soru Ekle'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: onAddExam,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: const Text('Deneme Ekle'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

abstract class _AnalysisMetrics {
  String get title;
  String get value;
  String get unit;
  double get delta;
List<double> get trend;
List<String> get axisLabels;
  Color accent(BuildContext context);
  String get leftTitle;
  String get leftValue;
  String get leftSubtitle;
  Color leftAccent(BuildContext context);
  String get rightTitle;
  String get rightValue;
  String get rightSubtitle;
  Color rightAccent(BuildContext context);
}

class _ExamMetrics implements _AnalysisMetrics {
  _ExamMetrics({
    required this.averageNet,
    required this.averageMinutes,
    required this.trend,
    required this.delta,
    required this.axisLabels,
    required this.lastNet,
  });

  final double averageNet;
  final double averageMinutes;
  final double lastNet;
  @override
  final List<double> trend;
  @override
  final double delta;
  @override
  final List<String> axisLabels;

  static _ExamMetrics from(
    List<MockExam> exams,
    DateTime start,
    DateTime end,
  ) {
    final sorted = [...exams]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final lastNet = sorted.isEmpty ? 0.0 : sorted.last.totalNet;
    
    final averageNet = exams.isEmpty
        ? 0.0
        : exams.fold<double>(0, (sum, e) => sum + e.totalNet) / exams.length;
    final averageMinutes = exams.isEmpty
        ? 0.0
        : exams.fold<int>(0, (sum, e) => sum + e.minutes).toDouble() /
            exams.length;

    final daysDifference = end.difference(start).inDays;
    final trend = <double>[];
    
    // Build daily trend: use average net of exams on that day, or carry over last known net
    double lastKnownNet = 0.0;
    // Find initial lastKnownNet from exams before 'start' if any
    final examsBefore = sorted.where((e) => e.createdAt.isBefore(start)).toList();
    if (examsBefore.isNotEmpty) {
      lastKnownNet = examsBefore.last.totalNet;
    }

    for (var i = 0; i < daysDifference; i++) {
      final day = start.add(Duration(days: i));
      final dayExams = sorted.where((e) => _isSameDay(e.createdAt, day)).toList();
      
      if (dayExams.isNotEmpty) {
        lastKnownNet = dayExams.fold<double>(0, (sum, e) => sum + e.totalNet) / dayExams.length;
      }
      trend.add(lastKnownNet);
    }

    List<String> labels;
    if (daysDifference <= 8) {
      labels = List.generate(daysDifference, (i) {
        final d = start.add(Duration(days: i));
        return _getWeekdayLabel(d.weekday);
      });
    } else {
      labels = [
        '${start.day}.${start.month}',
        '${start.add(Duration(days: daysDifference ~/ 2)).day}.${start.add(Duration(days: daysDifference ~/ 2)).month}',
        '${end.subtract(const Duration(days: 1)).day}.${end.subtract(const Duration(days: 1)).month}',
      ];
    }

    return _ExamMetrics(
      averageNet: averageNet,
      averageMinutes: averageMinutes,
      trend: trend,
      delta: _calculateDelta(trend),
      axisLabels: labels,
      lastNet: lastNet,
    );
  }

  @override
  String get title => 'Genel Net Gidişatı';

  @override
  String get value => lastNet.toStringAsFixed(1);

  @override
  String get unit => 'Net';

  @override
  Color accent(BuildContext context) => AppColors.of(context).primaryLight;

  @override
  String get leftTitle => 'Ortalama Net';

  @override
  String get leftValue => averageNet == 0 ? '—' : averageNet.toStringAsFixed(1);

  @override
  String get leftSubtitle => 'Seçili aralık';

  @override
  Color leftAccent(BuildContext context) => AppColors.of(context).primaryLight;

  @override
  String get rightTitle => 'Ortalama Süre';

  @override
  String get rightValue => averageMinutes == 0 ? '—' : '${averageMinutes.toStringAsFixed(0)} dk';

  @override
  String get rightSubtitle => 'Deneme başına';

  @override
  Color rightAccent(BuildContext context) => AppColors.of(context).warning;
}

class _QuestionMetrics implements _AnalysisMetrics {
  _QuestionMetrics({
    required this.accuracy,
    required this.avgMinutesPerQuestion,
    required this.trend,
    required this.delta,
    required this.totalQuestions,
    required this.correct, // Add correct
    required this.wrong,   // Add wrong
    required this.axisLabels,
  });

  final double accuracy;
  final double avgMinutesPerQuestion;
  final int totalQuestions;
  final int correct; // Add correct
  final int wrong;   // Add wrong
  @override
  final List<double> trend;
  @override
  final double delta;
  @override
  final List<String> axisLabels;

  static _QuestionMetrics from(
List<QuestionEntry> entries,
    DateTime start,
    DateTime end,
  ) {
    final totalCorrect = entries.fold<int>(0, (sum, e) => sum + e.correct);
    final totalWrong = entries.fold<int>(0, (sum, e) => sum + e.wrong); // Calculate wrong
    final totalQuestions = entries.fold<int>(0, (sum, e) => sum + e.total);
    final totalMinutes = entries.fold<int>(0, (sum, e) => sum + e.minutes);
    final accuracy = totalQuestions == 0
        ? 0.0
        : totalCorrect.toDouble() / totalQuestions;
    final avgMinutes = totalQuestions == 0
        ? 0.0
        : totalMinutes.toDouble() / totalQuestions;
    final trend = _buildQuestionTrend(entries, start, end);

    final daysDifference = end.difference(start).inDays;
List<String> labels;
    
    if (daysDifference <= 8) {
       labels = List.generate(daysDifference, (i) {
        final d = start.add(Duration(days: i));
        return _getWeekdayLabel(d.weekday);
      });
    } else {
       // Show Start - Mid - End
       labels = [
         '${start.day}.${start.month}',
         '${start.add(Duration(days: daysDifference ~/ 2)).day}.${start.add(Duration(days: daysDifference ~/ 2)).month}',
         '${end.subtract(const Duration(days: 1)).day}.${end.subtract(const Duration(days: 1)).month}',
       ];
    }

    return _QuestionMetrics(
      accuracy: accuracy,
      avgMinutesPerQuestion: avgMinutes,
      trend: trend,
      delta: _calculateDelta(trend),
      totalQuestions: totalQuestions,
      correct: totalCorrect, // Pass correct
      wrong: totalWrong,     // Pass wrong
      axisLabels: labels,
    );
  }

  @override
  String get title => 'Soru Gidişatı';

  @override
  String get value => trend.isEmpty ? '0' : trend.last.toStringAsFixed(0);

  @override
  String get unit => 'Soru';

  @override
  Color accent(BuildContext context) => AppColors.of(context).primaryLight;

  @override
  String get leftTitle => 'Doğruluk Oranı';

  @override
  String get leftValue => accuracy == 0 ? '—' : '%${(accuracy * 100).round()}';

  @override
  String get leftSubtitle => 'Genel başarı';

  @override
  Color leftAccent(BuildContext context) => AppColors.of(context).success;

  @override
  String get rightTitle => 'Soru Temposu';

  @override
  String get rightValue => totalQuestions == 0 ? '—' : totalQuestions.toString();

  @override
  String get rightSubtitle => 'Toplam çözülen';

  @override
  Color rightAccent(BuildContext context) => AppColors.of(context).primaryLight;
}

List<double> _buildQuestionTrend(
List<QuestionEntry> entries,
  DateTime start,
  DateTime end,
) {
  final daysDifference = end.difference(start).inDays;
  final totals = <double>[];
  for (var i = 0; i < daysDifference; i++) {
    final day = start.add(Duration(days: i));
    final total = entries
        .where((e) => _isSameDay(e.createdAt, day))
        .fold<int>(0, (sum, e) => sum + e.total);
    totals.add(total.toDouble());
  }
  return totals;
}

bool _isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

String _getWeekdayLabel(int weekday) {
  switch (weekday) {
    case DateTime.monday:
      return 'Pzt';
    case DateTime.tuesday:
      return 'Sal';
    case DateTime.wednesday:
      return 'Çar';
    case DateTime.thursday:
      return 'Per';
    case DateTime.friday:
      return 'Cum';
    case DateTime.saturday:
      return 'Cmt';
    case DateTime.sunday:
      return 'Paz';
    default:
      return '';
  }
}

double _calculateDelta(List<double> values) {
  if (values.length < 2) {
    return 0;
  }
  final start = values.first == 0 ? 1 : values.first;
  return (values.last - start) / start;
}

String _formatAverageMinutes(double minutes) {
  if (minutes < 1) {
    final seconds = (minutes * 60).round();
    return '$seconds sn';
  }
  return '${minutes.toStringAsFixed(2)} dk';
}



Map<String, int> _buildWrongTagCounts(List<QuestionEntry> entries) {
  final counts = <String, int>{};
  for (final entry in entries) {
    for (final tag in entry.errorTags) {
      counts.update(tag, (value) => value + 1, ifAbsent: () => 1);
    }
  }
  final sorted = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return {
    for (final entry in sorted.take(4)) entry.key: entry.value,
  };
}

Future<void> _requestAiStrategy(
  BuildContext context,
  AppRepository repository,
  List<MockExam> exams,
) async {
  final apiKey = repository.geminiApiKey.value;
  if (apiKey.isEmpty) {
    _showSnack(context, 'Gemini anahtarını profilden ekle.');
    return;
  }

  // Gather stats for AI
  if (exams.isEmpty) {
    _showSnack(context, 'Analiz için en az 1 deneme kaydı gerekli.');
    return;
  }
  final lastExams = exams.take(5).toList();
  String statsText = lastExams.map((e) {
    return "- ${e.title}: ${e.totalNet} net, ${e.minutes} dk. Branşlar: ${e.subjectNets}";
  }).join('\n');

  final prompt = '''
Sen bir Sınav Stratejistisin. Kullanıcının son deneme verileri şunlar:
$statsText

Görev:
1) ZAMAN YÖNETİMİ: Mevcut süre kullanımına göre hangi branşa kaç dakika ayırmalı? (Örn: "Türkçe'yi 45'ten 40'a çekmelisin").
2) ÇÖZÜM SIRALAMASI: Net ve hız performansına göre en ideal branş sıralaması ne olmalı?
3) KRİTİK UYARI: En çok net kaybettiği veya süre harcadığı branş için 1 stratejik öneri.

Markdown formatında, net, otoriter ama destekleyici bir dille yaz.
''';

  final closeLoading = _showLoadingDialog(context, 'Strateji oluşturuluyor...');
  try {
    final client = GeminiClient();
    final model = repository.geminiModel.value.isEmpty
        ? 'gemini-1.5-flash-latest'
        : repository.geminiModel.value;

    final result = await client.generateText(
      apiKey: apiKey,
      prompt: prompt,
      model: model,
    );
    await repository.incrementAiRequestCount();
    
    closeLoading();

    if (!context.mounted) return;
    await _showResultDialog(context, 'AI Sınav Stratejisi', result);
  } catch (_) {
    closeLoading();
    if (!context.mounted) return;
    _showSnack(context, 'Strateji alınamadı.');
  }
}

class _AiExamStrategistCard extends StatelessWidget {
  const _AiExamStrategistCard({required this.onAnalyze});
  final VoidCallback onAnalyze;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.blueAccent.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.psychology, color: Colors.blueAccent),
              ),
              const SizedBox(width: 12),
              Text(
                'AI Sınav Stratejisti',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppColors.of(context).textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Denemelerindeki branş bazlı süre ve net dağılımını analiz ederek sınav anı için sana özel taktikler üretir.',
            style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onAnalyze,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blueAccent.withOpacity(0.8),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Strateji Oluştur'),
            ),
          ),
        ],
      ),
    );
  }
}

List<_ExamBranchStat> _buildExamBranchStats(List<MockExam> exams) {
  final netTotals = <String, double>{};
  final minuteTotals = <String, int>{};
  final counts = <String, int>{};
  for (final exam in exams) {
    exam.subjectNets.forEach((subject, net) {
      netTotals.update(subject, (value) => value + net, ifAbsent: () => net);
      counts.update(subject, (value) => value + 1, ifAbsent: () => 1);
    });
    exam.subjectMinutes.forEach((subject, minutes) {
      minuteTotals.update(subject, (value) => value + minutes,
          ifAbsent: () => minutes);
    });
  }
  if (netTotals.isEmpty) {
    return [];
  }
  final stats = <_ExamBranchStat>[];
  for (final subject in netTotals.keys) {
    final count = counts[subject] ?? 1;
    final avgNet = netTotals[subject]! / count;
    final avgMinutes =
        (minuteTotals[subject] ?? 0) / max(count, 1);
    stats.add(
      _ExamBranchStat(
        subject: subject,
        avgNet: avgNet,
        avgMinutes: avgMinutes.toDouble(),
      ),
    );
  }
  stats.sort((a, b) => b.avgNet.compareTo(a.avgNet));
  return stats;
}

List<MockExam> _recentExams(List<MockExam> exams, {int limit = 5}) {
  final sorted = [...exams]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  if (sorted.length <= limit) return sorted;
  return sorted.sublist(sorted.length - limit);
}

String _formatRecordDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return '$day.$month.${date.year}';
}

class _ExamHistoryCard extends StatefulWidget {
  const _ExamHistoryCard({
    required this.exams,
    this.initiallyExpanded = false,
  });
  final List<MockExam> exams;
  final bool initiallyExpanded;

  @override
  State<_ExamHistoryCard> createState() => _ExamHistoryCardState();
}

class _ExamHistoryCardState extends State<_ExamHistoryCard> {
  late bool _showAll;

  @override
  void initState() {
    super.initState();
    _showAll = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.exams]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final visible = _showAll ? sorted : sorted.take(5).toList();
    final colors = AppColors.of(context);

    return GlassPanel(
      padding: const EdgeInsets.all(16),
      radius: BorderRadius.circular(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.assignment_outlined, color: colors.success, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Kayıtlı Denemeler (${sorted.length})',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              if (sorted.length > 5 && !widget.initiallyExpanded)
                TextButton(
                  onPressed: () => setState(() => _showAll = !_showAll),
                  child: Text(_showAll ? 'Daha Az' : 'Tümü'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ...visible.map(
            (exam) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              decoration: BoxDecoration(
                color: colors.subtleFill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          exam.title.isEmpty ? 'Deneme' : exam.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${exam.scopeSummary} • ${exam.examType} • ${_formatRecordDate(exam.createdAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${exam.totalNet.toStringAsFixed(1)} net',
                        style: TextStyle(
                          color: colors.success,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        '${exam.correct}D ${exam.wrong}Y ${exam.blank}B',
                        style: TextStyle(
                          color: colors.textMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    tooltip: 'Denemeyi Sil',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: colors.danger,
                      size: 19,
                    ),
                    onPressed: () => deleteMockExamWithUndo(context, exam),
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

class _QuestionHistoryCard extends StatefulWidget {
  const _QuestionHistoryCard({
    required this.entries,
    this.initiallyExpanded = false,
  });
  final List<QuestionEntry> entries;
  final bool initiallyExpanded;

  @override
  State<_QuestionHistoryCard> createState() => _QuestionHistoryCardState();
}

class _QuestionHistoryCardState extends State<_QuestionHistoryCard> {
  late bool _showAll;

  @override
  void initState() {
    super.initState();
    _showAll = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.entries]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final visible = _showAll ? sorted : sorted.take(5).toList();
    final colors = AppColors.of(context);

    return GlassPanel(
      padding: const EdgeInsets.all(16),
      radius: BorderRadius.circular(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.quiz_outlined, color: colors.primary, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Soru Kayıtları (${sorted.length})',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              if (sorted.length > 5 && !widget.initiallyExpanded)
                TextButton(
                  onPressed: () => setState(() => _showAll = !_showAll),
                  child: Text(_showAll ? 'Daha Az' : 'Tümü'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ...visible.map((entry) {
            final title = entry.bookName.isNotEmpty
                ? entry.bookName
                : (entry.topic.isEmpty ? 'Soru Kaydı' : entry.topic);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              decoration: BoxDecoration(
                color: colors.subtleFill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${entry.subject}'
                          '${entry.topic.isNotEmpty && entry.topic != title ? ' • ${entry.topic}' : ''}'
                          ' • ${_formatRecordDate(entry.createdAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${entry.total} soru',
                        style: TextStyle(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        '${entry.correct}D ${entry.wrong}Y ${entry.blank}B',
                        style: TextStyle(
                          color: colors.textMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    tooltip: 'Soru Kaydını Sil',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: colors.danger,
                      size: 19,
                    ),
                    onPressed: () =>
                        deleteQuestionEntryWithUndo(context, entry),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
