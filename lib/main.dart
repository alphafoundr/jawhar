import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jawhar/config/api_config.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/navigation_provider.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:hifz_core/hifz_core.dart' show Riwaya;
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/providers/hifz_profile_provider.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/providers/session_provider.dart';
import 'package:jawhar/providers/daily_session_provider.dart';
import 'package:jawhar/providers/flashcard_provider.dart';
import 'package:jawhar/services/mutashabihat_import_service.dart';
import 'package:jawhar/providers/werd_provider.dart';
import 'package:jawhar/providers/locale_provider.dart';
import 'package:jawhar/providers/update_provider.dart';
import 'package:jawhar/providers/bookmark_provider.dart';
import 'package:jawhar/providers/analytics_provider.dart';
import 'package:jawhar/services/analytics_service.dart';
import 'package:jawhar/services/notification_service.dart';
import 'package:jawhar/providers/context_provider.dart';
import 'package:jawhar/services/asbab_nuzul_service.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/providers/notification_provider.dart';
import 'package:jawhar/providers/social_provider.dart';
import 'package:jawhar/services/push_notification_service.dart';
import 'package:jawhar/services/sharing_service.dart';
import 'package:jawhar/services/ai_plan_service.dart';
import 'package:jawhar/services/ai_calibration_service.dart';
import 'package:jawhar/services/break_recovery_service.dart';
import 'package:jawhar/services/contextual_tips_service.dart';
import 'package:jawhar/services/motivational_messages_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:firebase_core/firebase_core.dart';
import 'package:jawhar/firebase_options.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:jawhar/services/account_api.dart';
import 'package:jawhar/services/account_deletion.dart';
import 'package:jawhar/services/account_slot.dart';
import 'package:jawhar/services/app_check_service.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/auth_sync_coordinator.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/device_account.dart';
import 'package:jawhar/data/surah_metadata.dart' show rewayaHafs, rewayaWarsh;
import 'package:jawhar/services/offline/offline_audio_service.dart';
import 'package:jawhar/services/offline/offline_content_coordinator.dart';
import 'package:jawhar/services/offline/offline_verse_content.dart';
import 'package:jawhar/services/legacy_session_mirror.dart';
import 'package:jawhar/services/outbox_service.dart';
import 'package:jawhar/services/tafsir_service.dart';
import 'package:jawhar/services/uthmani_text_service.dart';
import 'package:jawhar/services/warsh_text_service.dart';
import 'package:jawhar/services/sync_worker.dart';
import 'package:jawhar/services/usage_counts_service.dart';
import 'package:jawhar/services/write_path_store.dart';
import 'package:jawhar/utils/rewaya_switch.dart';
import 'package:jawhar/widgets/update_required_banner.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:jawhar/screens/splash_screen.dart';
import 'package:device_preview_screenshot/device_preview_screenshot.dart';

// Conditional imports for native-only packages
import 'package:jawhar/services/native_init.dart'
    if (dart.library.js_interop) 'package:jawhar/services/native_init_web.dart'
    as native_init;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _runAppGuarded();
}

Future<void> _runAppGuarded() async {
  try {
    await _bootstrap();
  } catch (error, stackTrace) {
    debugPrint('Application startup failed: $error\n$stackTrace');
    runApp(StartupFailureApp(error: error, onRetry: _runAppGuarded));
  }
}

Future<void> _bootstrap() async {
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  GoogleFonts.config.allowRuntimeFetching = false;

  // Initialize local storage
  final prefs = await SharedPreferences.getInstance();
  // Read before anything below writes a preference: an install that already
  // has some is not new.
  final isNewInstall = prefs.getKeys().isEmpty;
  final storageService = LocalStorageService(prefs);

  // Create AudioProvider (works on all platforms for basic playback)
  final offlineAudio = OfflineAudioService();
  final audioProvider = AudioProvider(offline: offlineAudio);

  // A Warsh reader must not see a Hafs page first. The mushaf is in the app
  // bundle, so this needs no network.
  if (storageService.savedRewaya == rewayaWarsh) {
    try {
      await WarshTextService().preload();
    } catch (e) {
      debugPrint('The bundled Warsh mushaf did not load: $e');
    }
  }

  if (kNewDesign) {
    try {
      await UthmaniTextService().preload();
    } catch (e) {
      // Only a damaged install gets here. Hafs then keeps modern spelling.
      debugPrint('The bundled Uthmani text did not load: $e');
    }
  }

  // Initialize push notification service
  final pushNotifService = PushNotificationService();

  // Initialize native-only services (SQLite FFI, AudioSession, AudioService, push notifs)
  // On web this is a no-op via conditional import
  await native_init.initNativePlatform(audioProvider, pushNotifService);
  await audioProvider.initProxy();

  // Initialize Hifz database
  final hifzDb = HifzDatabaseService();
  // Opens the database of the account that this device belongs to, which also
  // creates or migrates it early.
  final deviceAccount = DeviceAccount(prefs, hifzDb);
  await deviceAccount.open();

  // Initialize Firebase (guarded so a startup retry doesn't hit duplicate-app)
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }

  // App Check, LOG-ONLY wave (roadmap §8 Phase 8 task 3): Android only
  // (Play Integrity / debug provider); iOS+web deferred, Windows exempt
  // (§9 — no provider exists). Fail-open: never blocks startup.
  await AppCheckService.activate();

  // Initialize auth service
  final authService = AuthService();
  // Before `init`, which may finish a web sign-in.
  authService.onSignedIn = deviceAccount.noteSignIn;
  authService.init();

  // Per-user sync flags + the §5 force-update gate. The build number feeds
  // the gate (`updateRequired`): below the server's minSupportedBuild, SYNC
  // ONLY pauses — the offline core loop is untouched.
  final writePathStore = WritePathStore(prefs);
  try {
    final packageInfo = await PackageInfo.fromPlatform();
    writePathStore.currentBuildNumber = int.tryParse(packageInfo.buildNumber);
  } catch (e) {
    // Unknown build number disables the gate (fail-open, sync keeps going).
    debugPrint('PackageInfo unavailable, update gate disabled: $e');
  }

  // ID-token source shared by every /v1 client below.
  Future<String?> idTokenProvider({bool forceRefresh = false}) async =>
      FirebaseAuth.instance.currentUser?.getIdToken(forceRefresh);

  // Facts write path (roadmap §7): uid-partitioned outbox + drain worker.
  final outboxService = OutboxService(hifzDb, holds: deviceAccount.holds);

  // Initialize cloud sync service (legacy direct-Firestore mirror, kept
  // compiled-in as the Phase 4 rollback target).
  final cloudSyncService = CloudSyncService(
    hifzDb,
    deviceAccount,
    prefs,
    writePathStore: writePathStore,
  );

  final syncWorker = SyncWorker(
    outbox: outboxService,
    store: writePathStore,
    authChanges: Listenable.merge([deviceAccount, cloudSyncService]),
    // Null until the account's own data is in place on this device.
    uidProvider: () {
      final uid = deviceAccount.readyUid;
      return uid != null && cloudSyncService.mayUpload(uid) ? uid : null;
    },
    idTokenProvider: idTokenProvider,
    appCheckTokenProvider: AppCheckService.getToken,
    connectivityChanges: Connectivity().onConnectivityChanged,
  );

  deviceAccount
    ..pauseUploads = syncWorker.quiesceForAccountDeletion
    ..resumeUploads = syncWorker.resumeAfterFailedAccountDeletion
    ..follow(authService, () => authService.uid);

  // Usage counts: off unless the build turns them on. Never awaited.
  final usageCounts = UsageCountsService(
    prefs,
    // Falls back to the first profile, which is the one HifzProfileProvider
    // activates when none is.
    activeProfile: () async {
      final db = hifzDb.pinned();
      return await db.getActiveProfile() ??
          (await db.getAllProfiles()).firstOrNull;
    },
  )..start(isNewInstall: isNewInstall);

  // Made below, once the content that it reads is loaded.
  late final DailySessionProvider dailySessions;

  final accountDeletion = AccountDeletion(
    deleteOnServer: AccountApi(
      idTokenProvider: idTokenProvider,
      // A long history takes the server longer than an ordinary request.
      requestTimeout: const Duration(seconds: 60),
    ).deleteAccount,
    revokeApple: authService.revokeAppleAccess,
    pauseSync: syncWorker.quiesceForAccountDeletion,
    resumeSync: syncWorker.resumeAfterFailedAccountDeletion,
    forgetAccount: (uid) async {
      await outboxService.clearForUid(uid);
      await writePathStore.clearBackfillMarkerFor(uid);
      await writePathStore.setPathFor(uid, WritePathStore.legacy);
      await deviceAccount.setMergePending(uid, false);
      await prefs.remove(AccountSlot.ownerKey(uid));
    },
    deleteLogin: authService.deleteLogin,
    signOut: () async {
      final uid = authService.uid;
      await authService.signOut();
      // The account is gone. What the person kept waits for the next sign-in.
      if (uid != null) await deviceAccount.release(uid);
    },
    eraseDevice: () async {
      // First, or its clock would write the running session back.
      await dailySessions.clear();
      // One that fails does not keep the others from running.
      await Future.wait([
        hifzDb.eraseUserData(),
        storageService.eraseUserData(),
        usageCounts.erase(),
        // The downloads are the pages this person was learning.
        offlineAudio.clear(),
      ]);
    },
  );

  // App-start trigger: bootstrap meta (writePath/datasetEpoch) + drain.
  unawaited(syncWorker.start());

  // Import mutashabihat dataset if needed (non-blocking). Each account's
  // database has its own copy, with that person's marks.
  final mutashabihatImport = MutashabihatImportService(hifzDb);
  unawaited(mutashabihatImport.importIfNeeded());
  var importedInto = deviceAccount.databaseFile;
  deviceAccount.addListener(() {
    if (importedInto == deviceAccount.databaseFile) return;
    importedInto = deviceAccount.databaseFile;
    unawaited(mutashabihatImport.importIfNeeded());
  });

  // Occasions of revelation: read from the device here. The
  // OfflineContentCoordinator downloads them, on Wi-Fi.
  final asbabService = AsbabNuzulService();
  unawaited(asbabService.loadFromDevice());

  // Determine initial language from saved or system locale
  final savedLocale = prefs.getString('app_locale');
  final systemLang = PlatformDispatcher.instance.locale.languageCode;
  final initialLang = savedLocale ?? (systemLang == 'ar' ? 'ar' : 'en');

  // Set default reciter: check SharedPreferences first, then active profile, then default rewaya
  final savedReciterId = storageService.defaultReciterId;
  if (savedReciterId != null) {
    final name = storageService.defaultReciterName ?? '';
    final apiSourceStr =
        storageService.defaultReciterApiSource ?? 'quranDotCom';
    final serverUrl = storageService.defaultReciterServerUrl;
    final moshafId = storageService.defaultReciterMoshafId;

    audioProvider.setReciter(
      savedReciterId,
      name: name,
      apiSource: apiSourceStr == 'mp3Quran'
          ? ApiSource.mp3Quran
          : ApiSource.quranDotCom,
      serverUrl: serverUrl,
      moshafId: moshafId,
    );
  } else {
    // Try profile default reciter
    final activeProfile = await hifzDb.getActiveProfile();
    if (activeProfile != null) {
      final profileReciterId = activeProfile.defaultReciterId;
      final profileReciterSource = activeProfile.defaultReciterSource;

      String reciterName = '';
      if (profileReciterSource == ReciterSource.mp3Quran) {
        if (profileReciterId == 16) {
          reciterName = initialLang == 'ar'
              ? 'العيون الكوشي'
              : 'Al Ayoun Al Koushi';
        } else {
          reciterName = 'Reciter $profileReciterId';
        }
      } else {
        reciterName = initialLang == 'ar'
            ? (Reciter.arabicNamesById[profileReciterId] ??
                  'قارئ $profileReciterId')
            : 'Reciter $profileReciterId';
      }

      audioProvider.setReciter(
        profileReciterId,
        name: reciterName,
        apiSource: profileReciterSource == ReciterSource.mp3Quran
            ? ApiSource.mp3Quran
            : ApiSource.quranDotCom,
      );
    } else {
      final reciter = Reciter.defaultFor(
        storageService.savedRewaya ?? rewayaHafs,
        isArabic: initialLang == 'ar',
      );
      audioProvider.updateReciterName(reciter.reciterName);
    }
  }
  // The saved reciter may recite the other rewaya than the one on the page.
  audioProvider.useRewaya(
    storageService.savedRewaya ?? rewayaHafs,
    isArabic: initialLang == 'ar',
  );

  dailySessions = DailySessionProvider(
    db: hifzDb,
    outbox: outboxService,
    uid: () => authService.uid,
    mirror: LegacySessionMirror(cloudSyncService, writePathStore),
    meanings: OfflineVerseMeanings(TafsirService(), asbabService),
    audio: OfflineVerseAudio(offlineAudio),
    preferences: () => (
      languageCode: prefs.getString('app_locale') ?? initialLang,
      riwaya: storageService.savedRewaya == rewayaWarsh
          ? Riwaya.warsh
          : Riwaya.hafs,
    ),
    onStarted: usageCounts.sessionStarted,
    onFinished: usageCounts.sessionFinished,
  );

  // Default tab: Dashboard (0) if user has reading history, else Read (2)
  // The new design opens on Today, and its tab 2 is Progress.
  final defaultTab = kNewDesign || storageService.hasReadingHistory ? 0 : 2;

  // Initialize AI services
  final aiPlanService = AIPlanService();
  final aiCalibrationService = AICalibrationService();
  final breakRecoveryService = BreakRecoveryService(
    hifzDb,
    aiService: aiPlanService,
  );
  final contextualTipsService = ContextualTipsService();
  final motivationalService = MotivationalMessagesService();

  // Initialize ThemeProvider with persistence
  final themeProvider = ThemeProvider();
  themeProvider.initWithPrefs(prefs);

  await SentryFlutter.init(
    (options) {
      options.dsn = const String.fromEnvironment('SENTRY_DSN');
      // Disable performance tracing in debug — was 1.0 (100%), caused
      // significant CPU overhead by tracing every UI operation.
      options.tracesSampleRate = kReleaseMode ? 0.2 : 0.0;
    },
    appRunner: () {
      // Enable DevicePreview only on desktop debug builds
      final enablePreview =
          !kReleaseMode &&
          !kIsWeb &&
          (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

      // Save screenshots to a 'screenshots' folder in the project directory
      // Only create on desktop debug builds — on Android, Directory.current
      // is '/' which is not writable and would crash the app.
      Directory? screenshotDir;
      if (enablePreview) {
        screenshotDir = Directory('${Directory.current.path}/screenshots');
        if (!screenshotDir.existsSync()) {
          screenshotDir.createSync();
        }
      }

      runApp(
        DevicePreview(
          enabled: enablePreview,
          tools: [
            ...DevicePreview.defaultTools,
            if (screenshotDir != null)
              DevicePreviewScreenshot(
                onScreenshot: screenshotAsFiles(screenshotDir),
              ),
          ],
          builder: (context) => MultiProvider(
            providers: [
              ChangeNotifierProvider(
                create: (_) {
                  // Detect initial locale for reciter names
                  final savedLocale = prefs.getString('app_locale');
                  String lang;
                  if (savedLocale != null) {
                    lang = savedLocale;
                  } else {
                    final systemLang =
                        PlatformDispatcher.instance.locale.languageCode;
                    lang = systemLang == 'ar' ? 'ar' : 'en';
                  }
                  return QuranReadingProvider(
                    storage: storageService,
                    language: lang,
                  );
                },
              ),
              ChangeNotifierProvider.value(value: audioProvider),
              ChangeNotifierProvider.value(value: themeProvider),
              ChangeNotifierProvider(
                create: (_) => NavigationProvider(defaultTab),
              ),
              ChangeNotifierProvider(
                create: (_) => HifzProfileProvider(
                  hifzDb,
                  authService,
                  cloudSyncService,
                  writePathStore: writePathStore,
                ),
              ),
              ChangeNotifierProvider(
                create: (_) => PlanProvider(
                  hifzDb,
                  authService,
                  cloudSyncService,
                  aiPlanService: aiPlanService,
                  outbox: outboxService,
                  writePathStore: writePathStore,
                  // Today must not wait for a slow network.
                  aiWait: kNewDesign ? const Duration(seconds: 4) : null,
                ),
              ),
              ChangeNotifierProvider(
                create: (_) => SessionProvider(
                  hifzDb,
                  authService,
                  cloudSyncService,
                  outbox: outboxService,
                  writePathStore: writePathStore,
                  usageCounts: usageCounts,
                ),
              ),
              ChangeNotifierProvider.value(value: dailySessions),
              ChangeNotifierProvider(
                create: (_) => FlashcardProvider(
                  hifzDb,
                  authService,
                  cloudSyncService,
                  outbox: outboxService,
                  writePathStore: writePathStore,
                ),
              ),
              ChangeNotifierProvider(
                create: (_) => WerdProvider(
                  storageService,
                  storageChanged: cloudSyncService.localDataChanged,
                ),
              ),
              ChangeNotifierProvider(create: (_) => LocaleProvider(prefs)),
              ChangeNotifierProvider(create: (_) => UpdateProvider()),
              ChangeNotifierProvider(
                create: (_) => BookmarkProvider(
                  storageService,
                  authService,
                  cloudSyncService,
                ),
              ),
              ChangeNotifierProvider(
                create: (_) => NotificationProvider(pushNotifService, prefs),
              ),
              ChangeNotifierProvider(
                create: (_) => SocialProvider(SharingService(), hifzDb),
              ),
              ChangeNotifierProvider(
                create: (_) {
                  final analyticsService = AnalyticsService(hifzDb);
                  final notificationService = NotificationService(
                    analyticsService,
                  );
                  return AnalyticsProvider(
                    analyticsService,
                    notificationService,
                    calibrationService: aiCalibrationService,
                  );
                },
              ),
              // Every screen reads texts in the app language, also before the
              // reading screen was opened once.
              ChangeNotifierProxyProvider<LocaleProvider, ContextProvider>(
                create: (_) => ContextProvider(
                  asbabService: asbabService,
                  accountChanged: hifzDb.file,
                ),
                update: (_, locale, texts) =>
                    texts!..setLocale(locale.locale.languageCode),
              ),
              Provider.value(value: storageService),
              Provider.value(value: hifzDb),
              Provider.value(value: aiPlanService),
              Provider.value(value: breakRecoveryService),
              Provider.value(value: contextualTipsService),
              Provider.value(value: motivationalService),
              ChangeNotifierProvider.value(value: authService),
              ChangeNotifierProvider.value(value: cloudSyncService),
              ChangeNotifierProvider.value(value: deviceAccount),
              Provider.value(value: accountDeletion),
              ChangeNotifierProvider.value(value: outboxService),
              ChangeNotifierProvider.value(value: syncWorker),
              ChangeNotifierProvider.value(value: usageCounts),
              Provider.value(value: writePathStore),
              Provider(
                create: (_) =>
                    AuthSyncCoordinator(authService, cloudSyncService),
                dispose: (_, coordinator) => coordinator.dispose(),
              ),
              Provider(
                lazy: false,
                create: (context) {
                  final locale = context.read<LocaleProvider>();
                  return StoredRewaya(
                    changed: cloudSyncService.localDataChanged,
                    storage: storageService,
                    audio: audioProvider,
                    reading: context.read<QuranReadingProvider>(),
                    isArabic: () => locale.isArabic,
                  );
                },
                dispose: (_, stored) => stored.dispose(),
              ),
              ChangeNotifierProvider.value(value: offlineAudio),
              Provider(
                lazy: false,
                create: (context) {
                  final plans = context.read<PlanProvider>();
                  return OfflineContentCoordinator(
                    audio: offlineAudio,
                    occasions: asbabService,
                    plan: () => plans.todayPlan,
                    voice: () => audioProvider.offlineVoice,
                    changes: Listenable.merge([plans, audioProvider]),
                  );
                },
                dispose: (_, coordinator) => coordinator.dispose(),
              ),
            ],
            child: const JawharApp(),
          ),
        ),
      );
    },
  );
}

class StartupFailureApp extends StatelessWidget {
  final Object error;
  final Future<void> Function()? onRetry;

  const StartupFailureApp({super.key, required this.error, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final isArabic =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'ar';
    final title = isArabic ? 'تعذّر تشغيل جوهر' : 'Jawhar could not start';
    final message = isArabic
        ? 'حدث خطأ أثناء بدء التطبيق. حاول مرة أخرى، وإذا استمرت المشكلة '
              'فأعد تشغيل التطبيق.'
        : 'Something went wrong while starting the app. Try again; if the '
              'problem continues, restart the app.';
    final retryLabel = isArabic ? 'إعادة المحاولة' : 'Retry';

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(message, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    Text(
                      error.toString(),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                    if (onRetry != null) ...[
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: () => unawaited(onRetry!()),
                        icon: const Icon(Icons.refresh),
                        label: Text(retryLabel),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class JawharApp extends StatelessWidget {
  const JawharApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer2<ThemeProvider, LocaleProvider>(
      builder: (context, themeProvider, localeProvider, child) {
        // Sync reciter language when locale changes
        final readingProvider = context.read<QuranReadingProvider>();
        readingProvider.setLanguage(localeProvider.locale.languageCode);

        return MaterialApp(
          builder: (context, child) {
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: themeProvider.systemOverlayStyle,
              child: DevicePreview.appBuilder(
                context,
                // §5 force-update gate: non-dismissable banner over every
                // route while sync is paused; the app (offline core loop)
                // stays fully usable behind it.
                UpdateRequiredGate(child: child),
              ),
            );
          },
          title: 'Jawhar',
          debugShowCheckedModeBanner: false,
          locale: localeProvider.locale,
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],

          theme: ThemeData(
            textTheme: GoogleFonts.geistTextTheme(),
            useMaterial3: true,
            primaryColor: themeProvider.accentColor,
            scaffoldBackgroundColor: themeProvider.scaffoldBackground,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF1A454E),
              primary: themeProvider.accentColor,
              brightness: themeProvider.isDark
                  ? Brightness.dark
                  : Brightness.light,
            ),
          ),
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            dragDevices: {
              PointerDeviceKind.mouse,
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.trackpad,
            },
          ),

          home: const SplashScreen(),
        );
      },
    );
  }
}
