import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:tashil_real_estate/core/auth/role_session.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/core/theme/app_theme.dart';
import 'package:tashil_real_estate/core/theme/theme_palette_controller.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/app_preferences.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/theme/font_theme_controller.dart';
import 'package:tashil_real_estate/app_firebase_options.dart';
import 'package:tashil_real_estate/core/services/app_check_service.dart';
import 'package:tashil_real_estate/core/services/remote_config_service.dart';
import 'package:tashil_real_estate/core/services/fcm_notification_service.dart';
import 'package:tashil_real_estate/core/services/performance_monitoring_service.dart';
import 'package:tashil_real_estate/core/services/crash_reporting_service.dart';

/// Global M3 ScrollBehavior for Tashil Real Estate.
/// Enables smooth dragging with mouse, touch, and stylus across all platforms and web,
/// while excluding trackpad from drag-emulation to prevent gesture conflicts with native wheel events.
class TashilAppScrollBehavior extends MaterialScrollBehavior {
  const TashilAppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      };
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Suppress known upstream Flutter Web engine assertion for trackpad wheel events:
  // "Assertion failed: ... !identical(kind, PointerDeviceKind.trackpad)"
  final originalOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    final exceptionStr = details.exception.toString();
    if (exceptionStr.contains('PointerDeviceKind.trackpad') ||
        (details.library == 'gestures library' && exceptionStr.contains('identical(kind, PointerDeviceKind.trackpad)'))) {
      // Benign Flutter Web engine trackpad event discrepancy; ignore and suppress console noise.
      return;
    }
    CrashReportingService().recordFlutterError(details);
    if (originalOnError != null) {
      originalOnError(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    if (error.toString().contains('PointerDeviceKind.trackpad')) {
      return true; // handled
    }
    CrashReportingService().recordError(error, stack, fatal: true);
    return false;
  };

  await Firebase.initializeApp(
    options: AppFirebaseOptions.currentPlatform,
  );
  RoleSession.instance.bindToFirebaseAuth();

  // Initialize Enterprise Firebase Services
  CrashReportingService().initialize();
  await AppCheckService().initialize();
  await RemoteConfigService().initialize();
  await PerformanceMonitoringService().initialize();

  // TAQ-256: re-apply the saved language and country before the first frame.
  await AppPreferences.restore();

  runApp(const TashilRealEstateApp());

  // Listeners only. The permission prompt waits for a tap (Settings > Notifications).
  unawaited(FcmNotificationService().initialize());
}


class TashilRealEstateApp extends StatelessWidget {
  const TashilRealEstateApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleController.currentLocale,
      builder: (context, currentLocale, child) {
        return ValueListenableBuilder<M3ThemePalette>(
          valueListenable: ThemePaletteController.instance.currentPalette,
          builder: (context, activePalette, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: ThemePaletteController.instance.isDarkMode,
              builder: (context, isDark, _) {
                return ValueListenableBuilder<AppFontTheme>(
                  valueListenable: FontThemeController.instance.currentFont,
                  builder: (context, activeFont, _) {
                    return MaterialApp.router(
                      title: 'Tashil Real Estate',
                      // TAQ-261: the task title follows the app language.
                      onGenerateTitle: (context) => AppLocalizations.of(context).tr('appName'),
                      debugShowCheckedModeBanner: false,
                      theme: AppTheme.getTheme(
                        locale: currentLocale,
                        seedColor: activePalette.color,
                        brightness: Brightness.light,
                        fontTheme: activeFont,
                      ),
                      darkTheme: AppTheme.getTheme(
                        locale: currentLocale,
                        seedColor: activePalette.color,
                        brightness: Brightness.dark,
                        fontTheme: activeFont,
                      ),
                      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
                      scrollBehavior: const TashilAppScrollBehavior(),
                      routerConfig: appRouter,
                      locale: currentLocale,
                      supportedLocales: const [
                        Locale('ar'),
                        Locale('en'),
                        Locale('hi'),
                      ],
                      localizationsDelegates: const [
                        AppLocalizations.delegate,
                        GlobalMaterialLocalizations.delegate,
                        GlobalWidgetsLocalizations.delegate,
                        GlobalCupertinoLocalizations.delegate,
                      ],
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
}

