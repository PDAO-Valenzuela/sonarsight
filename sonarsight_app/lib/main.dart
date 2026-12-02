import 'dart:async';

import 'package:camera_android/camera_android.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'config/app_env.dart';
import 'database/database_helper.dart';
import 'navigation/app_route_observer.dart';
import 'screens/name_entry_screen.dart';
import 'screens/permissions_onboarding_screen.dart';
import 'screens/start_menu_screen.dart';
import 'services/accessible_announce.dart';
import 'services/tts_message_helper.dart';
import 'services/tts_service.dart';
import 'theme/app_theme.dart';
import 'utils/app_strings.dart';
import 'utils/app_ui_prefs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Camera + accessibility UI are portrait-only.
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);
  await _applyImmersiveChrome();
  // Re-hide bars after the user swipes them back (immersiveSticky can drop).
  SystemChrome.setSystemUIChangeCallback((visible) async {
    if (visible) await _applyImmersiveChrome();
  });
  // Never bundle a private .env into the APK — see loadAppEnvironment.
  await loadAppEnvironment();
  AppStrings.activeLanguage = await DatabaseHelper.instance.getAppLanguage();
  AppColors.setDarkMode(await DatabaseHelper.instance.getDarkModeEnabled());
  final talkBackOn = WidgetsBinding
      .instance.platformDispatcher.accessibilityFeatures.accessibleNavigation;
  await DatabaseHelper.instance.migrateQuickNavDefaultOff(talkBackOn: talkBackOn);
  AppUiPrefs.setQuickNavAlways(await DatabaseHelper.instance.getQuickNavAlways());
  AppUiPrefs.setAutoScan(await DatabaseHelper.instance.getAutoScanEnabled());
  AppUiPrefs.setHideScanTips(await DatabaseHelper.instance.getHideScanTips());
  // TalkBack users only — never auto-enable for sighted users.
  await AppUiPrefs.syncQuickNavWithTalkBack(
    persist: (enabled) => DatabaseHelper.instance.setQuickNavAlways(enabled),
  );
  if (kDebugMode) {
    await DatabaseHelper.instance.seedDemoTransactionsOnce();
  }
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    AndroidCamera.registerWith();
  }
  runApp(const SonarSightApp());
}

Future<void> _applyImmersiveChrome() async {
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  SystemChrome.setSystemUIOverlayStyle(AppColors.statusBarLightIcons);
}

class SonarSightApp extends StatefulWidget {
  const SonarSightApp({super.key});

  @override
  State<SonarSightApp> createState() => _SonarSightAppState();
}

class _SonarSightAppState extends State<SonarSightApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_applyImmersiveChrome());
    }
  }

  @override
  void didChangeAccessibilityFeatures() {
    unawaited(
      AppUiPrefs.syncQuickNavWithTalkBack(
        persist: (enabled) => DatabaseHelper.instance.setQuickNavAlways(enabled),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppStrings.languageListenable,
      builder: (context, lang, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: AppColors.darkModeListenable,
          builder: (context, isDark, _) {
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppColors.statusBarLightIcons,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                title: 'SonarSight',
                navigatorObservers: [appRouteObserver],
                // Content is Taglish. Without this the app resolved to en-US, so the
                // screen reader read our Tagalog labels with an English voice while its
                // own chrome ("button, double tap to activate") used the Filipino voice.
                locale: lang == 'en' ? const Locale('en') : const Locale('fil'),
                supportedLocales: const [Locale('fil'), Locale('en')],
                localizationsDelegates: const [
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                builder: (context, child) {
                  return Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (_) {
                      TtsOpeningGuard.noteUserInteraction();
                      if (isScreenReaderEnabled()) return;
                      if (TtsOpeningGuard.shouldProtectSpeech()) return;
                      unawaited(TtsService.instance.stop());
                    },
                    child: child ?? const SizedBox.shrink(),
                  );
                },
                theme: AppTheme.light(),
                darkTheme: AppTheme.dark(),
                themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
                home: const _AppEntryGate(),
              ),
            );
          },
        );
      },
    );
  }
}

class _AppEntryGate extends StatelessWidget {
  const _AppEntryGate();

  Future<Widget> _resolveStartScreen() async {
    try {
      final onboardingDone = await DatabaseHelper.instance.getOnboardingCompleted();
      if (!onboardingDone) {
        return const PermissionsOnboardingScreen();
      }

      final user = await DatabaseHelper.instance.getFirstUser();
      final name = user?.name.trim() ?? '';

      if (name.isEmpty) {
        return const NameEntryScreen();
      }

      return StartMenuScreen(initialName: name.isNotEmpty ? name : null);
    } catch (_) {
      // Fall back to name entry if local DB is unavailable.
    }
    return const NameEntryScreen();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Widget>(
      future: _resolveStartScreen(),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Semantics(
            label: AppStrings.get('loading_app'),
            liveRegion: true,
            child: Scaffold(
              backgroundColor: AppColors.pageBackground,
              body: const Center(child: CircularProgressIndicator()),
            ),
          );
        }
        return snapshot.data ?? const NameEntryScreen();
      },
    );
  }
}
