import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/repositories/app_repository.dart';
import '../../../core/services/platform_media_picker.dart';
import '../../../core/services/qr_scanner_service.dart';
import '../../../core/sync/lan_sync_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ambient_background.dart';
import '../../../core/widgets/app_bottom_nav.dart';
import '../../../core/widgets/desktop_page_frame.dart';
import '../../../core/widgets/in_app_notice.dart';
import '../../analysis/screens/analysis_screen.dart';
import '../../mistakes/screens/mistake_gallery_screen.dart';
import '../../questions/screens/entry_wizard_screen.dart';
import '../../questions/screens/quick_add_screen.dart';
import '../../questions/screens/topic_summaries_screen.dart';
import '../../schedule/screens/weekly_schedule_screen.dart';
import '../../settings/screens/profile_screen.dart';
import '../../sync/screens/pc_sync_screen.dart';
import 'home_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  static const double desktopBreakpoint = 900;

  static void switchTab(BuildContext context, int index) {
    final state = context.findAncestorStateOfType<_MainScreenState>();
    state?._onTabSelect(index);
  }

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  // 0: Home, 1: Topics, 2: QuickAdd, 3: Analysis, 4: Profile,
  // 5: Schedule (desktop rail), 6: Mistakes (desktop rail)
  int _currentIndex = 0;

  final _navigatorKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(QrScannerService.initDeepLinks());
    QrScannerService.pendingPairingUri.addListener(_handleIncomingPairingUri);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleIncomingPairingUri();
    });
  }

  @override
  void dispose() {
    QrScannerService.pendingPairingUri
        .removeListener(_handleIncomingPairingUri);
    super.dispose();
  }

  void _handleIncomingPairingUri() {
    if (!mounted) return;
    final uri = QrScannerService.takePendingPairingUri();
    if (uri == null || uri.isEmpty) return;
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => PcSyncScreen(initialPairingUri: uri),
      ),
    );
  }

  Future<bool> _onWillPop() async {
    final NavigatorState? currentState =
        _navigatorKeys[_currentIndex].currentState;
    if (currentState != null && await currentState.maybePop()) {
      return false;
    }
    if (_currentIndex != 0) {
      _onTabSelect(0);
      return false;
    }
    return true;
  }

  void _onTabSelect(int index) {
    final safeIndex = index.clamp(0, _navigatorKeys.length - 1);
    if (_currentIndex == safeIndex) {
      _navigatorKeys[safeIndex].currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() => _currentIndex = safeIndex);
  }

  Future<void> _pasteQuestionFromClipboard() async {
    if (!PlatformMediaPicker.supportsClipboardPaste) return;
    final repo = AppRepositoryScope.of(context);
    final ref = await PlatformMediaPicker.pasteImageFromClipboard(
      mediaStore: repo.mediaStore,
    );
    if (!mounted) return;
    if (ref == null) {
      InAppNotice.show(
        context,
        'Panoda görsel bulunamadı. Önce Win+Shift+S ile ekran görüntüsü al.',
      );
      return;
    }
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryWizardScreen(
          type: EntryType.question,
          initialImagePath: ref,
        ),
      ),
    );
  }

  Widget _buildTab(int index, Widget child) {
    return Navigator(
      key: _navigatorKeys[index],
      onGenerateRoute: (settings) => MaterialPageRoute(
        builder: (_) => child,
        settings: settings,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= MainScreen.desktopBreakpoint;

    final effectiveIndex = (!isDesktop && _currentIndex > 4) ? 0 : _currentIndex;

    final stack = IndexedStack(
      index: effectiveIndex,
      children: [
        _buildTab(0, const HomeScreen()),
        _buildTab(
          1,
          const DesktopPageFrame(
            maxWidth: 1120,
            child: TopicSummariesScreen(),
          ),
        ),
        _buildTab(
          2,
          const DesktopPageFrame(
            maxWidth: 820,
            child: QuickAddScreen(),
          ),
        ),
        _buildTab(
          3,
          const DesktopPageFrame(
            maxWidth: 1120,
            child: AnalysisScreen(),
          ),
        ),
        _buildTab(
          4,
          const DesktopPageFrame(
            maxWidth: 1080,
            child: ProfileScreen(),
          ),
        ),
        _buildTab(
          5,
          const DesktopPageFrame(
            maxWidth: 1120,
            child: WeeklyScheduleScreen(),
          ),
        ),
        _buildTab(
          6,
          const DesktopPageFrame(
            maxWidth: 1120,
            child: MistakeGalleryScreen(),
          ),
        ),
      ],
    );

    Widget body = isDesktop
        ? Row(
            children: [
              _DesktopNavigationSidebar(
                activeIndex: effectiveIndex,
                onSelect: _onTabSelect,
                onQuickAdd: () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const EntryWizardScreen(
                      type: EntryType.question,
                    ),
                  ),
                ),
                onOpenSync: () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PcSyncScreen(),
                  ),
                ),
              ),
              Expanded(
                child: AmbientBackground(child: stack),
              ),
            ],
          )
        : AmbientBackground(child: stack);

    if (PlatformMediaPicker.supportsClipboardPaste) {
      body = CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.keyV, control: true):
              _pasteQuestionFromClipboard,
        },
        child: Focus(autofocus: false, child: body),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final bool shouldPop = await _onWillPop();
        if (shouldPop && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: colors.background,
        body: body,
        bottomNavigationBar: isDesktop
            ? null
            : AppBottomNav(
                activeIndex: effectiveIndex,
                onSelect: _onTabSelect,
              ),
      ),
    );
  }
}

class _DesktopNavigationSidebar extends StatelessWidget {
  const _DesktopNavigationSidebar({
    required this.activeIndex,
    required this.onSelect,
    required this.onQuickAdd,
    required this.onOpenSync,
  });

  final int activeIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onQuickAdd;
  final VoidCallback onOpenSync;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final repo = AppRepositoryScope.of(context);
    final sync = AppRepositoryScope.syncOf(context);

    return Container(
      width: 228,
      decoration: BoxDecoration(
        color: colors.backgroundAlt,
        border: Border(right: BorderSide(color: colors.border, width: 1)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.straighten_rounded,
                      color: colors.onPrimary,
                      size: 17,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Kıstas',
                    style: AppTypography.editorial(
                      color: colors.textPrimary,
                      fontSize: 21,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 40,
                child: ElevatedButton.icon(
                  onPressed: onQuickAdd,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.textPrimary,
                    foregroundColor: colors.background,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(
                    'Hızlı Kayıt',
                    style: AppTypography.ui(
                      color: colors.background,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _SidebarNavItem(
                label: 'Çalışma Masası',
                icon: Icons.grid_view_rounded,
                active: activeIndex == 0,
                onTap: () => onSelect(0),
              ),
              _SidebarNavItem(
                label: 'Konular & Müfredat',
                icon: Icons.menu_book_outlined,
                active: activeIndex == 1,
                onTap: () => onSelect(1),
              ),
              _SidebarNavItem(
                label: 'Haftalık Plan',
                icon: Icons.view_week_outlined,
                active: activeIndex == 5,
                onTap: () => onSelect(5),
              ),
              ValueListenableBuilder(
                valueListenable: repo.starredQuestions,
                builder: (context, _, _) {
                  return ValueListenableBuilder(
                    valueListenable: repo.questionEntries,
                    builder: (context, entries, _) {
                      final mistakeBadge = repo.totalStarredPhotoCount > 0
                          ? repo.totalStarredPhotoCount
                          : entries
                              .where((e) => e.imagePaths.isNotEmpty && !e.isSolved)
                              .length;
                      return _SidebarNavItem(
                        label: 'Hata Defteri',
                        icon: Icons.photo_library_outlined,
                        active: activeIndex == 6,
                        badgeCount: mistakeBadge,
                        onTap: () => onSelect(6),
                      );
                    },
                  );
                },
              ),
              _SidebarNavItem(
                label: 'Deneme Analizi',
                icon: Icons.show_chart_rounded,
                active: activeIndex == 3,
                onTap: () => onSelect(3),
              ),
              _SidebarNavItem(
                label: 'Ayarlar & Paketler',
                icon: Icons.tune_rounded,
                active: activeIndex == 4,
                onTap: () => onSelect(4),
              ),
              const Spacer(),
              _SidebarSyncCard(
                repo: repo,
                sync: sync,
                onOpenSync: onOpenSync,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: active ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: active ? Border.all(color: colors.border, width: 1) : null,
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 17,
                color: active ? colors.primary : colors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.ui(
                    color: active ? colors.textPrimary : colors.textSecondary,
                    fontSize: 13.5,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (badgeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.dangerSoft,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: AppTypography.mono(
                      color: colors.danger,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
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

class _SidebarSyncCard extends StatelessWidget {
  const _SidebarSyncCard({
    required this.repo,
    required this.sync,
    required this.onOpenSync,
  });

  final AppRepository repo;
  final LanSyncService sync;
  final VoidCallback onOpenSync;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: repo.syncMeta.version,
      builder: (context, _, _) {
        return ValueListenableBuilder<LanSyncStatus>(
          valueListenable: sync.status,
          builder: (context, status, _) {
            final peer = repo.syncMeta.pairedPeer;
            final isPaired = peer != null;
            final dotColor = status.isSyncing
                ? colors.warning
                : (isPaired || status.isServerRunning)
                    ? colors.primary
                    : colors.textMuted;

            final title = isPaired ? peer.deviceName : 'Yerel Wi-Fi Sync';
            final subtitle = status.isSyncing
                ? 'Eşitleniyor...'
                : isPaired
                    ? _syncSubtitle(peer.lastSyncAtMs)
                    : (status.isServerRunning
                        ? 'PIN eşleştirmeye hazır'
                        : 'Bağlanmak için dokun');

            return InkWell(
              onTap: onOpenSync,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.ui(
                              color: colors.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (isPaired)
                          InkWell(
                            onTap: status.isSyncing
                                ? null
                                : () async {
                                    try {
                                      final res = await sync.syncWithPeer();
                                      if (context.mounted) {
                                        InAppNotice.show(
                                          context,
                                          '${res.peerName} ile eşitlendi.',
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        InAppNotice.show(
                                          context,
                                          'Eşitleme başarısız: $e',
                                        );
                                      }
                                    }
                                  },
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Icon(
                                Icons.sync_rounded,
                                size: 15,
                                color: colors.primary,
                              ),
                            ),
                          )
                        else
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: colors.textMuted,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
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
            );
          },
        );
      },
    );
  }

  static String _syncSubtitle(int? lastSyncAtMs) {
    if (lastSyncAtMs == null) return 'Ev Wi-Fi · Eşleştirildi';
    final diff = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(lastSyncAtMs));
    if (diff.inMinutes < 1) return 'Ev Wi-Fi · Az önce eşitlendi';
    if (diff.inMinutes < 60) {
      return 'Ev Wi-Fi · ${diff.inMinutes} dk önce eşitlendi';
    }
    if (diff.inHours < 24) {
      return 'Ev Wi-Fi · ${diff.inHours} sa önce eşitlendi';
    }
    return 'Ev Wi-Fi · ${diff.inDays} gün önce';
  }
}
