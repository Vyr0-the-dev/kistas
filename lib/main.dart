import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/data/database_service.dart';
import 'core/repositories/app_repository.dart';
import 'core/services/notification_service.dart';
import 'core/sync/lan_sync_service.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'features/dashboard/screens/main_screen.dart';
import 'features/splash/screens/splash_screen.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = DatabaseService();
  await db.init();
  final repository = await AppRepository.init(db);
  final lanSync = LanSyncService(repository: repository);

  await NotificationService.init();
  await NotificationService.scheduleMistakeReminder();

  if (repository.reminderEnabled.value) {
    await NotificationService.scheduleDailyReminder(
      repository.reminderTime.value,
    );
  }
  if (repository.weeklyPlanEnabled.value) {
    await NotificationService.scheduleWeeklyPlanWithBody(
      time: repository.weeklyPlanTime.value,
      weekday: repository.weeklyPlanWeekday.value,
      body: _buildWeeklyPlanBody(repository),
    );
  }

  if (repository.syncMeta.serverEnabled) {
    try {
      await lanSync.startServer();
    } catch (e) {
      debugPrint('main: LAN sync server start deferred: $e');
    }
  } else {
    unawaited(lanSync.refreshLocalIps());
  }
  unawaited(lanSync.tryAutoSyncOnLaunch());

  runApp(KistasApp(repository: repository, lanSync: lanSync));
}

String _buildWeeklyPlanBody(AppRepository repository) {
  return repository.buildWeeklyScheduleSummary();
}

class KistasApp extends StatelessWidget {
  const KistasApp({
    super.key,
    required this.repository,
    this.lanSync,
  });

  final AppRepository repository;
  final LanSyncService? lanSync;

  @override
  Widget build(BuildContext context) {
    return AppRepositoryScope(
      repository: repository,
      lanSync: lanSync,
      child: ValueListenableBuilder<String>(
        valueListenable: repository.themeKey,
        builder: (context, themeKey, _) {
          final palette = AppColors.resolvePalette(themeKey);
          final overlayStyle = palette.isDark
              ? SystemUiOverlayStyle.light.copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: palette.surface,
                  systemNavigationBarIconBrightness: Brightness.light,
                )
              : SystemUiOverlayStyle.dark.copyWith(
                  statusBarColor: Colors.transparent,
                  systemNavigationBarColor: palette.surface,
                  systemNavigationBarIconBrightness: Brightness.dark,
                );
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: MaterialApp(
              navigatorKey: navigatorKey,
              debugShowCheckedModeBanner: false,
              title: 'Kıstas',
              theme: buildAppTheme(themeKey),
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: const [
                Locale('tr', 'TR'),
              ],
              locale: const Locale('tr', 'TR'),
              home: (!kIsWeb &&
                      Platform.isWindows &&
                      !Platform.environment.containsKey('FLUTTER_TEST'))
                  ? const MainScreen()
                  : const SplashScreen(),
            ),
          );
        },
      ),
    );
  }
}
