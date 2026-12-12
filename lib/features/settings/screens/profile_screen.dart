import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/models/exam_profile.dart';
import '../../../core/models/mock_exam.dart';
import '../../../core/models/question_entry.dart';
import '../../../core/repositories/app_repository.dart';
import '../../../core/services/gemini_client.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/sync/lan_sync_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ai_loading_dialog.dart';
import '../../../core/widgets/delete_helpers.dart';
import '../../../core/widgets/glass_panel.dart';
import '../../../core/widgets/in_app_notice.dart';
import '../../curriculum/screens/curriculum_hub_screen.dart';
import '../../schedule/screens/weekly_schedule_screen.dart';
import '../../sync/screens/pc_sync_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _apiKeyController;
  late final TextEditingController _userNameController;

  @override
  void initState() {
    super.initState();
    _apiKeyController = TextEditingController();
    _userNameController = TextEditingController();
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _userNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = AppRepositoryScope.of(context);

    if (_apiKeyController.text.isEmpty && repository.geminiApiKey.value.isNotEmpty) {
      _apiKeyController.text = repository.geminiApiKey.value;
    }
    if (_userNameController.text.isEmpty && repository.userName.value.isNotEmpty) {
      _userNameController.text = repository.userName.value;
    }

    final isDesktop = MediaQuery.of(context).size.width >= 900;

    final syncCard = ValueListenableBuilder<int>(
      valueListenable: repository.syncMeta.version,
      builder: (context, _, _) {
        final lanSync = AppRepositoryScope.syncOf(context);
        return ValueListenableBuilder<LanSyncStatus>(
          valueListenable: lanSync.status,
          builder: (context, syncStatus, _) {
            final peer = repository.syncMeta.pairedPeer;
            final statusSubtitle = peer != null
                ? '${peer.deviceName} bağlı • Yerel Wi-Fi'
                : (syncStatus.isServerRunning
                    ? 'Yerel sunucu açık • QR veya PIN ile eşleştir'
                    : 'Aynı Wi-Fi\'da sıfır bulut iki yönlü eşitleme');
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: InkWell(
                onTap: () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PcSyncScreen(),
                  ),
                ),
                borderRadius: BorderRadius.circular(18),
                child: GlassPanel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.of(context).primarySoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.qr_code_2_rounded,
                          color: AppColors.of(context).primary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PC ↔ Telefon Senkron',
                              style: TextStyle(
                                color: AppColors.of(context).textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              statusSubtitle,
                              style: TextStyle(
                                color: AppColors.of(context).textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.of(context).textMuted,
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

    final personalGoalsSection = ValueListenableBuilder<int>(
      valueListenable: repository.dailyGoal,
      builder: (context, goal, _) {
        return _buildCollapsibleSection(
          context,
          title: 'Kişisel Hedefler',
          subtitle: 'Günlük $goal soru',
          icon: Icons.person_outline,
          initiallyExpanded: isDesktop,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _userNameController,
                    decoration: const InputDecoration(
                      labelText: 'Görünen İsim (Opsiyonel)',
                      hintText: 'Örn: Ahmet',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () async {
                    await repository.setUserName(_userNameController.text);
                    if (context.mounted) {
                      _showSnack(context, 'İsim kaydedildi.');
                    }
                  },
                  child: const Text('Kaydet'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _buildActivityHeatmap(context, repository),
            const SizedBox(height: 24),
            _GoalRow(
              value: goal,
              onDecrease: () => repository.setDailyGoal(goal - 5),
              onIncrease: () => repository.setDailyGoal(goal + 5),
            ),
            Divider(color: AppColors.of(context).divider, height: 24),
            ValueListenableBuilder<DateTime>(
              valueListenable: repository.examDate,
              builder: (context, examDate, _) {
                return _ExamDateRow(
                  value: examDate,
                  onTap: () => _selectExamDate(context, repository, examDate),
                );
              },
            ),
          ],
        );
      },
    );

    final curriculumSection = ValueListenableBuilder<List<ExamProfile>>(
      valueListenable: repository.examProfiles,
      builder: (context, profiles, _) {
        return _buildCollapsibleSection(
          context,
          title: 'Dersler, Sınav Profilleri & Program',
          subtitle: profiles.isEmpty
              ? 'Hazır paket ekle veya net kuralı seç'
              : '${profiles.length} profil aktif',
          icon: Icons.school_outlined,
          children: [
            _ProfileAction(
              title: 'Ders & Müfredat Merkezi',
              subtitle: 'KPSS, TYT, AYT, YDS, özel ders & AI oluşturucu',
              icon: Icons.auto_stories_outlined,
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute(
                  builder: (_) => const CurriculumHubScreen(),
                ),
              ),
            ),
            Divider(color: AppColors.of(context).divider, height: 16),
            _ProfileAction(
              title: 'Haftalık Ders Programı',
              subtitle: 'Sürükle-bırak haftalık çalışma takvimi',
              icon: Icons.calendar_month_outlined,
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute(
                  builder: (_) => const WeeklyScheduleScreen(),
                ),
              ),
            ),
            if (profiles.isNotEmpty) ...[
              Divider(color: AppColors.of(context).divider, height: 20),
              Text(
                'Sınav Profilleri & Net Kuralları',
                style: TextStyle(
                  color: AppColors.of(context).textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              ...profiles.map((profile) => _ExamProfileRow(
                    profile: profile,
                    onEdit: () => _editExamProfile(
                      context,
                      repository,
                      profile,
                    ),
                  )),
            ],
          ],
        );
      },
    );

    final aiSection = ValueListenableBuilder<String>(
      valueListenable: repository.geminiApiKey,
      builder: (context, apiKey, _) {
        return _buildCollapsibleSection(
          context,
          title: 'AI Asistanı (Gemini)',
          subtitle: apiKey.isEmpty ? 'API anahtarı eklenmedi' : 'Bağlı',
          icon: Icons.auto_awesome_outlined,
          children: [
            _AiConfigurationSection(
              controller: _apiKeyController,
              repository: repository,
            ),
            Divider(color: AppColors.of(context).divider, height: 32),
            _AiUsageTracker(repository: repository),
            Divider(color: AppColors.of(context).divider, height: 32),
            _AiGoalSection(repository: repository),
          ],
        );
      },
    );

    final notificationsSection = ValueListenableBuilder<bool>(
      valueListenable: repository.reminderEnabled,
      builder: (context, dailyOn, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: repository.weeklyPlanEnabled,
          builder: (context, weeklyOn, __) {
            final status = dailyOn && weeklyOn
                ? 'Günlük ve haftalık açık'
                : dailyOn
                    ? 'Günlük hatırlatıcı açık'
                    : weeklyOn
                        ? 'Haftalık plan açık'
                        : 'Kapalı';
            return _buildCollapsibleSection(
              context,
              title: 'Bildirimler',
              subtitle: status,
              icon: Icons.notifications_none_outlined,
              children: [
                _ReminderSection(repository: repository),
                Divider(color: AppColors.of(context).divider, height: 28),
                _WeeklyPlanSection(repository: repository),
              ],
            );
          },
        );
      },
    );

    final themeSection = ValueListenableBuilder<String>(
      valueListenable: repository.themeKey,
      builder: (context, themeKey, _) {
        final palette = AppColors.resolvePalette(themeKey);
        return _buildCollapsibleSection(
          context,
          title: 'Görünüm & Tema',
          subtitle:
              '${palette.name} • ${palette.isDark ? 'Gece Modu' : 'Gündüz Modu'}',
          icon: Icons.palette_outlined,
          initiallyExpanded: isDesktop,
          children: [
            _ThemeGrid(
              currentTheme: themeKey,
              onThemeSelected: repository.setTheme,
            ),
          ],
        );
      },
    );

    final dataSection = _buildCollapsibleSection(
      context,
      title: 'Veri Yönetimi',
      subtitle: 'Yedekle, geri yükle veya sıfırla',
      icon: Icons.storage_outlined,
      children: [
        _ProfileAction(
          title: 'Tam Yedek Oluştur (.kistas)',
          subtitle: 'Kayıtlar ve soru fotoğrafları tek arşivde',
          icon: Icons.archive_outlined,
          onTap: () => _exportFullKistasBackup(context, repository),
        ),
        Divider(color: AppColors.of(context).divider, height: 16),
        _ProfileAction(
          title: 'JSON Yedek Oluştur',
          subtitle: 'Yalnızca metin verilerini dışa aktar',
          icon: Icons.cloud_upload_outlined,
          onTap: () => _exportBackup(context, repository),
        ),
        Divider(color: AppColors.of(context).divider, height: 16),
        _ProfileAction(
          title: 'Yedek Yükle (.kistas / .json)',
          subtitle: 'Arşivden veya eski JSON dosyasından geri yükle',
          icon: Icons.cloud_download_outlined,
          onTap: () => _importBackup(context, repository),
        ),
        Divider(color: AppColors.of(context).divider, height: 16),
        _ProfileAction(
          title: 'Verileri Sıfırla',
          subtitle: 'Tüm kayıtları kalıcı olarak sil',
          icon: Icons.delete_forever_outlined,
          iconColor: AppColors.of(context).danger,
          onTap: () => _confirmReset(context, repository),
        ),
      ],
    );

    if (isDesktop) {
      final colors = AppColors.of(context);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Profil ve Ayarlar',
                          style: AppTypography.editorial(
                            color: colors.textPrimary,
                            fontSize: 28,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Yerel senkronizasyon, hedefler, tema ve yedekleme tercihleri.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FutureBuilder<PackageInfo>(
                    future: PackageInfo.fromPlatform(),
                    builder: (context, snapshot) {
                      final version = snapshot.data?.version ?? '1.0.0';
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: colors.border),
                        ),
                        child: Text(
                          'Kıstas v$version',
                          style: AppTypography.mono(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Divider(color: colors.border, height: 1),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 52,
                    child: Column(
                      children: [
                        syncCard,
                        personalGoalsSection,
                        curriculumSection,
                      ],
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    flex: 48,
                    child: Column(
                      children: [
                        themeSection,
                        aiSection,
                        notificationsSection,
                        dataSection,
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 140),
        children: [
          _buildBranding(context),
          const SizedBox(height: 16),
          syncCard,
          personalGoalsSection,
          curriculumSection,
          aiSection,
          notificationsSection,
          themeSection,
          dataSection,
        ],
      ),
    );
  }

  Widget _buildBranding(BuildContext context) {
    final colors = AppColors.of(context);
    return Center(
      child: Column(
        children: [
          SvgPicture.asset(
            'assets/images/KISTAS.svg',
            width: 140,
            fit: BoxFit.contain,
            colorFilter: ColorFilter.mode(
              colors.isDark ? colors.textPrimary : colors.primary,
              BlendMode.srcIn,
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -35),
            child: FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (context, snapshot) {
                final version = snapshot.data?.version ?? '...';
                final buildNumber = snapshot.data?.buildNumber ?? '';
                final displayVersion = buildNumber.isNotEmpty
                    ? 'v$version+$buildNumber'
                    : 'v$version';

                return Text(
                  displayVersion,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.textMuted,
                        letterSpacing: 2,
                      ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollapsibleSection(
    BuildContext context, {
    required String title,
    String? subtitle,
    required IconData icon,
    required List<Widget> children,
    bool initiallyExpanded = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: GlassPanel(
        padding: EdgeInsets.zero,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            leading: Icon(icon, color: AppColors.of(context).primaryLight, size: 22),
            title: Text(
              title,
              style: TextStyle(
                color: AppColors.of(context).textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
            subtitle: subtitle == null
                ? null
                : Text(
                    subtitle,
                    style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 12),
                  ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedAlignment: Alignment.topLeft,
            children: children,
          ),
        ),
      ),
    );
  }

  Future<void> _editExamProfile(
    BuildContext context,
    AppRepository repository,
    ExamProfile profile,
  ) async {
    var penalty = profile.wrongPenalty;
    var selectedDate = profile.examDate;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${profile.name} Ayarları',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: AppColors.of(context).textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Net Hesap Kuralı',
                      style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('4 Yanlış 1 Doğru'),
                          selected: (penalty - 0.25).abs() < 0.01,
                          onSelected: (_) => setModalState(() => penalty = 0.25),
                        ),
                        ChoiceChip(
                          label: const Text('3 Yanlış 1 Doğru'),
                          selected: (penalty - (1 / 3)).abs() < 0.02,
                          onSelected: (_) =>
                              setModalState(() => penalty = 1 / 3),
                        ),
                        ChoiceChip(
                          label: const Text('Cezasız'),
                          selected: penalty <= 0.001,
                          onSelected: (_) => setModalState(() => penalty = 0.0),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Sınav Tarihi',
                                style: TextStyle(
                                  color: AppColors.of(context).textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                selectedDate == null
                                    ? 'Belirlenmedi'
                                    : '${selectedDate!.day}.${selectedDate!.month}.${selectedDate!.year}',
                                style: TextStyle(
                                  color: AppColors.of(context).textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (selectedDate != null)
                          TextButton(
                            onPressed: () =>
                                setModalState(() => selectedDate = null),
                            child: const Text('Temizle'),
                          ),
                        OutlinedButton(
                          onPressed: () async {
                            final now = DateTime.now();
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: selectedDate ?? now.add(const Duration(days: 60)),
                              firstDate: DateTime(now.year - 1),
                              lastDate: DateTime(now.year + 5),
                            );
                            if (picked != null) {
                              setModalState(() => selectedDate = picked);
                            }
                          },
                          child: const Text('Tarih Seç'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final confirmed = await confirmDeleteDialog(
                              sheetContext,
                              title: 'Sınav Profilini Sil',
                              message:
                                  '"${profile.name}" profili ve net kuralı ayarları silinecek (ekli ders ve kayıtların korunur). Emin misin?',
                            );
                            if (!confirmed) return;
                            await repository.deleteExamProfile(profile.name);
                            if (sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            }
                            if (context.mounted) {
                              _showSnack(context, '${profile.name} profili silindi.');
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: const BorderSide(color: Colors.redAccent),
                          ),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('Sil'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () async {
                              await repository.upsertExamProfile(
                                profile.copyWith(
                                  wrongPenalty: penalty,
                                  examDate: selectedDate,
                                  clearExamDate: selectedDate == null,
                                ),
                              );
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop();
                                _showSnack(context, '${profile.name} ayarları kaydedildi.');
                              }
                            },
                            child: const Text('Kaydet'),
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

  Future<void> _selectExamDate(
    BuildContext context,
    AppRepository repository,
    DateTime currentDate,
  ) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: currentDate,
      firstDate: DateTime.now(),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      await repository.setExamDate(picked);
    }
  }

}

  Widget _buildActivityHeatmap(BuildContext context, AppRepository repository) {
    return ValueListenableBuilder<List<QuestionEntry>>(
      valueListenable: repository.questionEntries,
      builder: (context, entries, _) {
        return ValueListenableBuilder<List<MockExam>>(
          valueListenable: repository.mockExams,
          builder: (context, exams, __) {
            final activityMap = _calculateDailyActivity(entries, exams);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Aktivite Haritası',
                  style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 12),
                RepaintBoundary(child: _HeatmapGrid(activityMap: activityMap)),
              ],
            );
          },
        );
      },
    );
  }

class _HeatmapGrid extends StatelessWidget {
  const _HeatmapGrid({required this.activityMap});
  final Map<DateTime, int> activityMap;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    // 5 months lookback (approx 20 weeks)
    const weeks = 20; 
    
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(weeks, (weekIndex) {
          // Calculate start of the week (Monday) based on lookback
          final weekStart = now.subtract(Duration(days: (weeks - 1 - weekIndex) * 7 + now.weekday - 1));
          
          return Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Column(
              children: List.generate(7, (dayIndex) {
                final date = weekStart.add(Duration(days: dayIndex));
                // Normalize date to remove time
                final normalizedDate = DateTime(date.year, date.month, date.day);
                // Don't show future days
                if (normalizedDate.isAfter(DateTime(now.year, now.month, now.day))) {
                   return const SizedBox(width: 12, height: 12);
                }
                
                final count = activityMap[normalizedDate] ?? 0;
                
                return Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: _getHeatmapColor(context, count),
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              }),
            ),
          );
        }),
      ),
    );
  }

  Color _getHeatmapColor(BuildContext context, int count) {
    if (count == 0) return AppColors.of(context).subtleFill;
    if (count <= 20) return AppColors.of(context).primary.withOpacity(0.3);
    if (count <= 50) return AppColors.of(context).primary.withOpacity(0.5);
    if (count <= 100) return AppColors.of(context).primary.withOpacity(0.7);
    return AppColors.of(context).primary;
  }
}

Map<DateTime, int> _calculateDailyActivity(List<QuestionEntry> entries, List<MockExam> exams) {
  final map = <DateTime, int>{};
  
  for (final e in entries) {
    final date = DateTime(e.createdAt.year, e.createdAt.month, e.createdAt.day);
    map[date] = (map[date] ?? 0) + e.total;
  }
  
  for (final e in exams) {
    final date = DateTime(e.createdAt.year, e.createdAt.month, e.createdAt.day);
    // Weigh exams heavily (e.g. 1 exam = 50 points of activity) or just by question count if available
    // Here we count it as 100 "activity points" for visualization
    map[date] = (map[date] ?? 0) + 100;
  }
  
  return map;
}


class _AiConfigurationSection extends StatelessWidget {
  const _AiConfigurationSection({required this.controller, required this.repository});

  final TextEditingController controller;
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'API Yapılandırması',
          style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          obscureText: true,
          decoration: const InputDecoration(hintText: 'Gemini API Anahtarı'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final apiKey = controller.text.trim();
                  if (apiKey.isEmpty) {
                    _showSnack(context, 'API anahtarı boş olamaz.');
                    return;
                  }
                  await repository.setGeminiApiKey(apiKey);
                  if (!context.mounted) return;
                  await _fetchAndSelectModel(context, repository, apiKey);
                },
                child: const Text('Kaydet'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton(
                onPressed: () => _fetchAndSelectModel(context, repository, controller.text),
                child: const Text('Model Seç'),
              ),
            ),
          ],
        ),
        ValueListenableBuilder<String>(
          valueListenable: repository.geminiModel,
          builder: (context, model, _) {
            if (model.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _ModelInfoCard(model: model),
            );
          },
        ),
      ],
    );
  }
}

class _AiUsageTracker extends StatelessWidget {
  const _AiUsageTracker({required this.repository});
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'AI Kullanım Takibi',
          style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Text(
          'Bugün yapılan AI istekleri.',
          style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 11),
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<int>(
          valueListenable: repository.aiRequestCountToday,
          builder: (context, count, _) {
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.of(context).primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.of(context).primary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.analytics, color: AppColors.of(context).primary, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bugünkü Kullanım',
                          style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 10),
                        ),
                        Text(
                          '$count İstek',
                          style: TextStyle(
                            color: AppColors.of(context).textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Limit: 1500',
                      style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 9),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _AiGoalSection extends StatelessWidget {
  const _AiGoalSection({required this.repository});
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'AI Hedef Asistanı',
          style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
        ),
        const SizedBox(height: 6),
        Text(
          'Çalışma verilerine göre hedef önerir.',
          style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 11),
        ),
        const SizedBox(height: 12),
        _AiGoalDisplay(repository: repository),
        const SizedBox(height: 14),
        _AiCadenceSelector(repository: repository),
        const SizedBox(height: 12),
        _AiNotificationToggle(repository: repository),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () => _requestAiGoals(context, repository),
            icon: const Icon(Icons.auto_awesome),
            label: const Text('AI Hedef Öner'),
          ),
        ),
      ],
    );
  }
}

class _AiGoalDisplay extends StatelessWidget {
  const _AiGoalDisplay({required this.repository});
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, int>>(
      valueListenable: repository.aiGoalTargets,
      builder: (context, targets, _) {
        return ValueListenableBuilder<DateTime?>(
          valueListenable: repository.aiGoalUpdatedAt,
          builder: (context, updatedAt, __) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _AiGoalTile(label: 'Günlük', value: targets['daily'], suffix: 'soru'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _AiGoalTile(label: 'Haftalık', value: targets['weekly'], suffix: 'soru'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _AiGoalTile(label: 'Aylık', value: targets['monthly'], suffix: 'soru'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  updatedAt == null
                      ? 'Henüz hedef oluşturulmadı.'
                      : 'Son güncelleme: ${_formatDateTime(updatedAt)}',
                  style: TextStyle(color: AppColors.of(context).textMuted, fontSize: 10),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _AiGoalTile extends StatelessWidget {
  const _AiGoalTile({required this.label, required this.value, required this.suffix});
  final String label;
  final int? value;
  final String suffix;
  @override
  Widget build(BuildContext context) {
    final display = value == null ? '—' : value.toString();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.of(context).subtleFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: AppColors.of(context).textMuted, fontSize: 9)),
          const SizedBox(height: 4),
          Text(
            '$display $suffix',
            style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _AiCadenceSelector extends StatelessWidget {
  const _AiCadenceSelector({required this.repository});
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: repository.aiGoalCadence,
      builder: (context, cadence, _) {
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _AiCadenceChip(
              label: 'Günlük',
              isSelected: cadence == 'daily',
              onTap: () => repository.setAiGoalCadence('daily'),
            ),
            _AiCadenceChip(
              label: 'Haftalık',
              isSelected: cadence == 'weekly',
              onTap: () => repository.setAiGoalCadence('weekly'),
            ),
            _AiCadenceChip(
              label: 'Aylık',
              isSelected: cadence == 'monthly',
              onTap: () => repository.setAiGoalCadence('monthly'),
            ),
          ],
        );
      },
    );
  }
}

class _AiCadenceChip extends StatelessWidget {
  const _AiCadenceChip({required this.label, required this.isSelected, required this.onTap});
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.of(context).primary.withValues(alpha: 0.2)
              : AppColors.of(context).subtleFill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isSelected ? AppColors.of(context).primary : AppColors.of(context).subtleFill,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected
                ? AppColors.of(context).primary
                : AppColors.of(context).textSecondary,
            fontWeight: FontWeight.w700,
            fontSize: 11,
          ),
        ),
      ),
    );
  }
}

class _AiNotificationToggle extends StatelessWidget {
  const _AiNotificationToggle({required this.repository});
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: repository.aiNotificationsEnabled,
      builder: (context, enabled, _) {
        return Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.of(context).primary.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.notifications, color: AppColors.of(context).primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AI Bildirimleri',
                    style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  Text(
                    'Öneriler bildirim kutusuna düşsün.',
                    style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 11),
                  ),
                ],
              ),
            ),
            Switch.adaptive(
              value: enabled,
              onChanged: repository.setAiNotificationsEnabled,
              activeColor: AppColors.of(context).primary,
            ),
          ],
        );
      },
    );
  }
}

class _ReminderSection extends StatelessWidget {
  const _ReminderSection({required this.repository});
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: repository.reminderEnabled,
      builder: (context, enabled, _) {
        return ValueListenableBuilder<String>(
          valueListenable: repository.reminderTime,
          builder: (context, time, __) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hedef Hatırlatıcısı',
                  style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.of(context).primary.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.alarm, color: AppColors.of(context).primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Günlük hedef uyarısı',
                            style: TextStyle(
                              color: AppColors.of(context).textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            enabled ? 'Saat $time' : 'Şu an kapalı',
                            style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: enabled,
                      onChanged: (value) async {
                        await repository.setReminderEnabled(value);
                        if (value) {
                          await NotificationService.scheduleDailyReminder(
                            repository.reminderTime.value,
                          );
                        } else {
                          await NotificationService.cancelReminder();
                        }
                      },
                      activeColor: AppColors.of(context).primary,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: enabled ? () => _pickReminderTime(context, repository) : null,
                    icon: const Icon(Icons.schedule, size: 18),
                    label: const Text('Saat Seç', style: TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(height: 16),
                _WeeklyPlanSection(repository: repository),
              ],
            );
          },
        );
      },
    );
  }
}

class _WeeklyPlanSection extends StatelessWidget {
  const _WeeklyPlanSection({required this.repository});
  final AppRepository repository;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: repository.weeklyPlanEnabled,
      builder: (context, enabled, _) {
        return ValueListenableBuilder<String>(
          valueListenable: repository.weeklyPlanTime,
          builder: (context, time, __) {
            return ValueListenableBuilder<int>(
              valueListenable: repository.weeklyPlanWeekday,
              builder: (context, weekday, ___) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Haftalık Plan Bildirimi',
                      style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.of(context).primary.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.event_note, color: AppColors.of(context).primary),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Haftalık plan hatırlat',
                                style: TextStyle(
                                  color: AppColors.of(context).textPrimary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                enabled ? '${_weekdayLabel(weekday)} • $time' : 'Şu an kapalı',
                                style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          value: enabled,
                          onChanged: (value) async {
                            await repository.setWeeklyPlanEnabled(value);
                            if (value) {
                              await NotificationService.scheduleWeeklyPlanWithBody(
                                time: repository.weeklyPlanTime.value,
                                weekday: repository.weeklyPlanWeekday.value,
                                body: _weeklyPlanBody(repository),
                              );
                            } else {
                              await NotificationService.cancelWeeklyPlan();
                            }
                          },
                          activeColor: AppColors.of(context).primary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: enabled ? () => _pickWeeklyPlanDay(context, repository) : null,
                            icon: const Icon(Icons.calendar_today, size: 16),
                            label: const Text('Gün', style: TextStyle(fontSize: 12)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: enabled ? () => _pickWeeklyPlanTime(context, repository) : null,
                            icon: const Icon(Icons.schedule, size: 16),
                            label: const Text('Saat', style: TextStyle(fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _GoalButton extends StatelessWidget {
  const _GoalButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: AppColors.of(context).subtleFill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: AppColors.of(context).textSecondary, size: 20),
      ),
    );
  }
}

class _ModelInfoCard extends StatelessWidget {
  const _ModelInfoCard({required this.model});
  final String model;
  @override
  Widget build(BuildContext context) {
    final info = _getModelInfo(model);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.of(context).surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.of(context).primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.smart_toy, color: AppColors.of(context).primary, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  model,
                  style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(info.description, style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 11)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ücretsiz Limitler',
                  style: TextStyle(color: AppColors.of(context).textMuted, fontSize: 9, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                _LimitRow(label: 'Dakikalık İstek', value: info.rpm),
                _LimitRow(label: 'Günlük İstek', value: info.rpd),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LimitRow extends StatelessWidget {
  const _LimitRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 10)),
          Text(
            value,
            style: TextStyle(
              color: AppColors.of(context).primaryLight,
              fontWeight: FontWeight.w700,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeGrid extends StatelessWidget {
  const _ThemeGrid({required this.currentTheme, required this.onThemeSelected});
  final String currentTheme;
  final Function(String) onThemeSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final resolved = AppColors.resolveKey(currentTheme);
    const lightKeys = ['paper', 'sage', 'lavender'];
    const darkKeys = ['night', 'forest_dark', 'ocean_dark'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Gündüz Modları (Önerilen)',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 10),
        Row(
          children: lightKeys.map((key) {
            final p = AppColors.resolvePalette(key);
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: key == lightKeys.last ? 0 : 8),
                child: _ThemeOption(
                  palette: p,
                  isSelected: resolved == key,
                  onTap: () => onThemeSelected(key),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        Text(
          'Gece Modları',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 10),
        Row(
          children: darkKeys.map((key) {
            final p = AppColors.resolvePalette(key);
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: key == darkKeys.last ? 0 : 8),
                child: _ThemeOption(
                  palette: p,
                  isSelected: resolved == key,
                  onTap: () => onThemeSelected(key),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.palette,
    required this.isSelected,
    required this.onTap,
  });

  final AppPalette palette;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? colors.primary : palette.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: palette.primary,
                shape: BoxShape.circle,
                border: Border.all(color: palette.surface, width: 2.5),
              ),
              child: isSelected
                  ? Icon(Icons.check_rounded, color: palette.onPrimary, size: 17)
                  : null,
            ),
            const SizedBox(height: 8),
            Text(
              palette.name,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileAction extends StatelessWidget {
  const _ProfileAction({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.iconColor,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;
  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: (iconColor ?? AppColors.of(context).primary).withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: iconColor ?? AppColors.of(context).primary),
      ),
      title: Text(
        title,
        style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 11),
      ),
      trailing: Icon(Icons.chevron_right, color: AppColors.of(context).textSecondary, size: 20),
    );
  }
}

class _ExamDateRow extends StatelessWidget {
  const _ExamDateRow({required this.value, required this.onTap});
  final DateTime value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.of(context).primary.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(Icons.event, color: AppColors.of(context).primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sınav Tarihi',
                style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
              ),
              Text(
                '${value.day}.${value.month}.${value.year}',
                style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        OutlinedButton(
          onPressed: onTap,
          child: const Text('Düzenle', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}

class _GoalRow extends StatelessWidget {
  const _GoalRow({required this.value, required this.onDecrease, required this.onIncrease});
  final int value;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.of(context).primary.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(Icons.flag, color: AppColors.of(context).primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Günlük Hedef',
                style: TextStyle(color: AppColors.of(context).textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
              ),
              Text('$value soru', style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 12)),
            ],
          ),
        ),
        Row(
          children: [
            _GoalButton(icon: Icons.remove, onTap: onDecrease),
            const SizedBox(width: 8),
            _GoalButton(icon: Icons.add, onTap: onIncrease),
          ],
        ),
      ],
    );
  }
}

// Global functions & Helpers
String _weekdayLabel(int weekday) {
  switch (weekday) {
    case DateTime.monday: return 'Pazartesi';
    case DateTime.tuesday: return 'Salı';
    case DateTime.wednesday: return 'Çarşamba';
    case DateTime.thursday: return 'Perşembe';
    case DateTime.friday: return 'Cuma';
    case DateTime.saturday: return 'Cumartesi';
    case DateTime.sunday: return 'Pazar';
    default: return 'Pazartesi';
  }
}

String _weeklyPlanBody(AppRepository repository) =>
    repository.buildWeeklyScheduleSummary();

String _formatDateTime(DateTime dateTime) =>
    '${dateTime.day}.${dateTime.month} ${dateTime.hour}:${dateTime.minute.toString().padLeft(2, '0')}';

void _showSnack(BuildContext context, String message) => InAppNotice.show(context, message);

Future<void> Function() _showLoadingDialog(BuildContext context, String title) {
  bool isOpen = false;
  
  AiLoadingDialog.show(context, status: title).then((_) {
    isOpen = false;
  });
  isOpen = true;

  return () async {
    await Future.delayed(const Duration(milliseconds: 500));
    if (isOpen && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      isOpen = false;
    }
  };
}

Future<void> _fetchAndSelectModel(
  BuildContext context,
  AppRepository repository,
  String apiKey,
) async {
  if (apiKey.isEmpty) {
    _showSnack(context, 'Önce API anahtarını girin.');
    return;
  }

  // 1. Show Loading
  final closeLoading = _showLoadingDialog(context, 'Modeller listeleniyor...');
  
  // Wait a bit to ensure dialog is actually pushed to stack
  await Future.delayed(const Duration(milliseconds: 600));

  List<String> models = [];
  try {
    final client = GeminiClient();
    models = await client.listModels(apiKey);
  } catch (e) {
    await closeLoading();
    _showSnack(context, 'Hata: API anahtarını kontrol et.');
    return;
  }

  // 2. Explicitly close loading
  await closeLoading();
  // Ensure stack is settled
  await Future.delayed(const Duration(milliseconds: 200));

  if (!context.mounted) return;

  if (models.isEmpty) {
    _showSnack(context, 'Uygun model bulunamadı.');
    return;
  }

  // 3. Show selection dialog
  final selected = await showDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      final currentModel = repository.geminiModel.value;
      return AlertDialog(
        title: const Text('Model Seç'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: models.length,
            itemBuilder: (context, index) {
              final model = models[index];
              final isActive = model == currentModel;
              return ListTile(
                title: Text(
                  model,
                  style: TextStyle(
                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                    color: isActive ? AppColors.of(context).primaryLight : AppColors.of(context).textPrimary,
                    fontSize: 14,
                  ),
                ),
                trailing: isActive
                    ? Icon(Icons.check, color: AppColors.of(context).primaryLight)
                    : null,
                onTap: () => Navigator.of(dialogContext).pop(model),
              );
            },
          ),
        ),
      );
    },
  );

  // 4. Update repository
  if (selected != null && context.mounted) {
    await repository.setGeminiModel(selected);
    _showSnack(context, 'Model seçildi: $selected');
  }
}

Future<void> _requestAiGoals(BuildContext context, AppRepository repository) async {
  final apiKey = repository.geminiApiKey.value;
  if (apiKey.isEmpty) {
    _showSnack(context, 'Gemini anahtarını profilden ekle.');
    return;
  }
  final closeLoading = _showLoadingDialog(context, 'AI hedef hazırlanıyor...');
  try {
    final client = GeminiClient();
    final model =
        repository.geminiModel.value.isEmpty ? 'gemini-1.5-flash-latest' : repository.geminiModel.value;
    final streak = repository.calculateCurrentStreak();
    final activeTags = repository.availableTags.join(', ');
    final activeSubjects = repository.subjectsForTag(null).join(', ');
    final prompt = '''
Kullanıcının çalışma verilerine göre JSON formatında gerçekçi günlük, haftalık ve aylık soru hedefi öner.
Sınav/kategoriler: ${activeTags.isEmpty ? 'Genel' : activeTags}
Dersler: ${activeSubjects.isEmpty ? 'Belirtilmemiş' : activeSubjects}
Mevcut günlük hedef: ${repository.dailyGoal.value}
Aktif seri: $streak gün
Sadece ham JSON döndür: {"daily": 60, "weekly": 400, "monthly": 1600, "note": "kısa motivasyon"}
''';
    final result = await client.generateText(apiKey: apiKey, prompt: prompt, model: model);
    await repository.incrementAiRequestCount();
    closeLoading();
    if (context.mounted) {
      final parsed = _parseAiGoalResult(result);
      if (parsed != null) await _showAiGoalDialog(context, repository, parsed);
    }
  } catch (e) {
    closeLoading();
    _showSnack(context, 'AI hedef önerisi alınamadı.');
  }
}

_AiGoalResult? _parseAiGoalResult(String raw) {
  final match = RegExp(r'\{[\s\S]*\}').firstMatch(raw);
  if (match == null) return null;
  try {
    final decoded = jsonDecode(match.group(0)!);
    return _AiGoalResult(
      daily: (decoded['daily'] as num?)?.round() ?? 50,
      weekly: (decoded['weekly'] as num?)?.round() ?? 350,
      monthly: (decoded['monthly'] as num?)?.round() ?? 1500,
      note: decoded['note']?.toString() ?? 'Başarılar!',
    );
  } catch (_) {
    return null;
  }
}

Future<void> _showAiGoalDialog(
  BuildContext context,
  AppRepository repository,
  _AiGoalResult goals,
) async {
  await showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('AI Hedef Önerisi'),
      content: Text(
        'Günlük: ${goals.daily}\nHaftalık: ${goals.weekly}\nAylık: ${goals.monthly}\n\n${goals.note}',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
        ElevatedButton(
          onPressed: () async {
            await repository.setDailyGoal(goals.daily);
            await repository.setAiGoalTargets({
              'daily': goals.daily,
              'weekly': goals.weekly,
              'monthly': goals.monthly,
            });
            await repository.setAiGoalUpdatedAt(DateTime.now());
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Uygula'),
        ),
      ],
    ),
  );
}

class _ExamProfileRow extends StatelessWidget {
  const _ExamProfileRow({required this.profile, required this.onEdit});
  final ExamProfile profile;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final dateLabel = profile.examDate == null
        ? 'Tarih yok'
        : '${profile.examDate!.day}.${profile.examDate!.month}.${profile.examDate!.year}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onEdit,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.of(context).subtleFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.of(context).border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.name,
                      style: TextStyle(
                        color: AppColors.of(context).textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${profile.penaltyLabel} • $dateLabel',
                      style: TextStyle(color: AppColors.of(context).textSecondary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Icon(Icons.tune, color: AppColors.of(context).textSecondary, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _exportFullKistasBackup(
  BuildContext context,
  AppRepository repository,
) async {
  try {
    final bytes = await repository.exportKistasArchiveBytes();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final fileName = 'kistas_yedek_$stamp.kistas';
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Kıstas Tam Yedeğini Kaydet',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['kistas'],
      );
      if (savePath == null) return;
      final normalizedPath =
          savePath.toLowerCase().endsWith('.kistas') ? savePath : '$savePath.kistas';
      await File(normalizedPath).writeAsBytes(bytes, flush: true);
      if (context.mounted) {
        _showSnack(context, 'Tam yedek kaydedildi: $normalizedPath');
      }
      return;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(file.path)], text: 'Kıstas Tam Yedeği (.kistas)');
  } catch (e) {
    if (context.mounted) _showSnack(context, 'Yedek oluşturulamadı: $e');
  }
}

Future<void> _exportBackup(BuildContext context, AppRepository repository) async {
  final data = repository.exportData();
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    final savePath = await FilePicker.platform.saveFile(
      dialogTitle: 'JSON Yedeğini Kaydet',
      fileName: 'kistas_backup.json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (savePath == null) return;
    await File(savePath).writeAsString(data, flush: true);
    if (context.mounted) _showSnack(context, 'JSON yedek kaydedildi.');
    return;
  }
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/kistas_backup.json');
  await file.writeAsString(data);
  await Share.shareXFiles([XFile(file.path)], text: 'Kıstas Yedeği');
}

Future<void> _importBackup(BuildContext context, AppRepository repository) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['kistas', 'json'],
  );
  if (result == null) return;
  try {
    final file = File(result.files.single.path!);
    final bytes = await file.readAsBytes();
    await repository.importKistasArchiveBytes(bytes);
    if (context.mounted) _showSnack(context, 'Yedek yüklendi.');
  } catch (e) {
    if (context.mounted) _showSnack(context, 'Hata: Geçersiz yedek dosyası ($e).');
  }
}

Future<void> _confirmReset(BuildContext context, AppRepository repository) async {
  final reset = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Verileri Sıfırla'),
      content: const Text('Tüm veriler silinecek. Emin misin?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, true),
          style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
          child: const Text('Sil')
        ),
      ],
    ),
  );
  if (reset == true && context.mounted) {
    await repository.clearAll();
    _showSnack(context, 'Veriler sıfırlandı.');
  }
}

Future<void> _pickReminderTime(BuildContext context, AppRepository repository) async {
  final picked =
      await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 20, minute: 0));
  if (picked != null) {
    final time =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    await repository.setReminderTime(time);
    if (repository.reminderEnabled.value) await NotificationService.scheduleDailyReminder(time);
  }
}

Future<void> _pickWeeklyPlanDay(BuildContext context, AppRepository repository) async {
  final selected = await showModalBottomSheet<int>(
    context: context,
    builder: (context) => ListView(
      shrinkWrap: true,
      children: [1, 2, 3, 4, 5, 6, 7]
          .map((d) => ListTile(
                title: Text(_weekdayLabel(d)),
                onTap: () => Navigator.pop(context, d),
              ))
          .toList(),
    ),
  );
  if (selected != null) await repository.setWeeklyPlanWeekday(selected);
}

Future<void> _pickWeeklyPlanTime(BuildContext context, AppRepository repository) async {
  final picked =
      await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
  if (picked != null) {
    await repository.setWeeklyPlanTime(
      '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
    );
  }
}

class _AiGoalResult {
  final int daily;
  final int weekly;
  final int monthly;
  final String note;
  _AiGoalResult({
    required this.daily,
    required this.weekly,
    required this.monthly,
    required this.note,
  });
}

class _ModelDetails {
  final String description;
  final String rpm;
  final String rpd;
  _ModelDetails(this.description, this.rpm, this.rpd);
}

_ModelDetails _getModelInfo(String model) {
  if (model.contains('1.5-flash')) return _ModelDetails('Hızlı ve dengeli model.', '15 RPM', '1500 RPD');
  if (model.contains('1.5-pro')) return _ModelDetails('En zeki ve kapsamlı model.', '2 RPM', '50 RPD');
  return _ModelDetails('Standart Gemini modeli.', '—', '—');
}
