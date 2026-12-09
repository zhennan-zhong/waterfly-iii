import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_sharing_intent/flutter_sharing_intent.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/design/theme_config.dart';
import 'package:waterflyiii/design/theme_provider.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/layout.dart';
import 'package:waterflyiii/notifications/application/listeners/notification_listener.dart';
import 'package:waterflyiii/notifications/application/listeners/notification_listener_registration_service.dart';
import 'package:waterflyiii/notifications/application/migrations/notification_migration_review_service.dart';
import 'package:waterflyiii/notifications/application/resources/firefly_currency_resolver.dart';
import 'package:waterflyiii/notifications/application/resources/firefly_resource_label_resolver.dart';
import 'package:waterflyiii/notifications/data/listeners/platform_notification_listener_registration_gateway.dart';
import 'package:waterflyiii/notifications/data/migrations/platform_notification_migration_review_notifier.dart';
import 'package:waterflyiii/notifications/data/resources/api_firefly_currency_gateway.dart';
import 'package:waterflyiii/notifications/data/resources/api_firefly_resource_label_gateway.dart';
import 'package:waterflyiii/notifications/debug/notification_debug_tools.dart';
import 'package:waterflyiii/notifications/notification_feature_scope.dart';
import 'package:waterflyiii/notifications/data/listeners/platform_notification_listener_health_notifier.dart';
import 'package:waterflyiii/notifications/presentation/definitions/pages/notification_definitions_page.dart';
import 'package:waterflyiii/notifications/presentation/health/controllers/notification_listener_health_view_model.dart';
import 'package:waterflyiii/notifications/presentation/definitions/controllers/notification_definitions_view_model.dart';
import 'package:waterflyiii/notifications/presentation/history/controllers/recent_notifications_view_model.dart';
import 'package:waterflyiii/notifications/presentation/alerts/controllers/notification_alerts_view_model.dart';
import 'package:waterflyiii/notifications/presentation/shared/notification_card_theme.dart';
import 'package:waterflyiii/pages/lock.dart';
import 'package:waterflyiii/pages/login.dart';
import 'package:waterflyiii/pages/navigation.dart';
import 'package:waterflyiii/pages/splash.dart';
import 'package:waterflyiii/pages/transaction.dart';
import 'package:waterflyiii/settings.dart';
import 'package:waterflyiii/theme.dart';

final Logger log = Logger("App");

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>(
  debugLabel: "Main Navigator",
);

class WaterflyApp extends StatefulWidget {
  const WaterflyApp({super.key, this.notificationDebugToolsFactory});

  final NotificationDebugToolsFactory? notificationDebugToolsFactory;

  @override
  State<WaterflyApp> createState() => _WaterflyAppState();
}

class _WaterflyAppState extends State<WaterflyApp> {
  bool _startup = true;
  String? _quickAction;
  NotificationTransaction? _notificationPayload;
  bool _notificationHealthPayload = false;
  bool _notificationMigrationReviewPayload = false;
  // Not needed right now, as sharing while the app is open does not work
  //late StreamSubscription<List<SharedFile>> _intentDataStreamSubscription;
  List<SharedFile>? _filesSharedToApp;
  DateTime? _lcLastOpen;

  final FireflyService _fireflyService = FireflyService();
  late final FireflyResourceLabelResolver _resourceLabels =
      FireflyResourceLabelResolver(
        ApiFireflyResourceLabelGateway(_fireflyService),
      );
  late final FireflyCurrencyResolver _currencyResolver =
      FireflyCurrencyResolver(ApiFireflyCurrencyGateway(_fireflyService));
  final SettingsProvider _settingsProvider = SettingsProvider();
  final ThemeProvider _themeProvider = ThemeProvider();
  final LayoutProvider _layoutProvider = LayoutProvider();
  late final NotificationFeatureScope _notificationFeatureScope =
      NotificationFeatureScope.encrypted(currencyResolver: _currencyResolver);
  late final NotificationDebugTools? _notificationDebugTools = widget
      .notificationDebugToolsFactory
      ?.call(_notificationFeatureScope);
  final NotificationListenerRegistrationService
  _notificationListenerRegistration = NotificationListenerRegistrationService(
    gateway: const PlatformNotificationListenerRegistrationGateway(),
    callback: nlCallback,
  );
  final NotificationMigrationReviewService _migrationReviewService =
      const NotificationMigrationReviewService(
        notification: PlatformNotificationMigrationReviewNotifier(),
        announcements:
            SharedPreferencesNotificationMigrationReviewAnnouncementStore(),
      );

  @override
  void initState() {
    super.initState();

    _initializePlatformServices();
    _handleStartup();
  }

  void _initializePlatformServices() {
    // Notifications (Android only)
    if (Platform.isAndroid) {
      _initNotifications();
    }
    // Quick Actions (Android + iOS)
    _initQuickActions();
    // Share to Waterfly III
    _initSharingIntent();
    // App Lifecycle State
    _initLifecycleListener();
  }

  void _initNotifications() {
    FlutterLocalNotificationsPlugin().initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_notification'),
      ),
      onDidReceiveNotificationResponse: nlNotificationTap,
    );

    FlutterLocalNotificationsPlugin().getNotificationAppLaunchDetails().then((
      NotificationAppLaunchDetails? details,
    ) {
      log.config("checking NotificationAppLaunchDetails");
      if ((details?.didNotificationLaunchApp ?? false) &&
          (details?.notificationResponse?.payload?.isNotEmpty ?? false)) {
        log.info("Was launched from notification!");
        final String payload = details!.notificationResponse!.payload!;
        if (payload == notificationListenerHealthPayload) {
          _notificationHealthPayload = true;
        } else if (payload == notificationMigrationReviewPayload) {
          _notificationMigrationReviewPayload = true;
        } else {
          _notificationPayload = .fromJson(jsonDecode(payload));
        }
        if (mounted) setState(() {});
      }
    });
  }

  void _initQuickActions() {
    const QuickActions quickActions = QuickActions();
    quickActions.initialize((String shortcutType) {
      log.info("Was launched from QuickAction $shortcutType");
      _quickAction = shortcutType;
      if (!_startup && navigatorKey.currentState != null) {
        log.finest(() => "App already started, pushing route");
        navigatorKey.currentState!.push(
          MaterialPageRoute<Widget>(
            builder: (BuildContext context) => const TransactionPage(),
          ),
        );
      }
    });
    quickActions.clearShortcutItems();
  }

  void _initSharingIntent() {
    // While the app is open...
    /* Sharing while app is open is currently not supported :(
       The fix from https://github.com/bhagat-techind/flutter_sharing_intent/issues/33
       does not seem to work, unfortunately.

    _intentDataStreamSubscription = FlutterSharingIntent.instance
        .getMediaStream()
        .listen((List<SharedFile> value) {
      setState(() {
        list = value;
      });
      debugPrint(
          "Shared: getMediaStream ${value.map((SharedFile f) => f.value).join(",")}");
    }, onError: (Object err) {
      debugPrint("getIntentDataStream error: $err");
    });*/

    // For sharing images coming from outside the app while the app is closed
    FlutterSharingIntent.instance.getInitialSharing().then((
      List<SharedFile> value,
    ) {
      log.config("App was opened via file sharing");
      log.finest(
        () => "files: ${value.map((SharedFile f) => f.value).join(",")}",
      );
      _filesSharedToApp = value;
    });
  }

  void _initLifecycleListener() {
    AppLifecycleListener(
      onResume: () {
        log.finest(() => "Lifecycle: Resume");
        unawaited(_ensureNotificationListenerRegistered());
        // If lock is enabled, check if we need to re-authenticate based on timeout (10 mins)
        if (_settingsProvider.lock &&
            (_lcLastOpen?.isBefore(
                  DateTime.now().subtract(const Duration(minutes: 10)),
                ) ??
                false)) {
          log.finest(() => "App resuming, timeout reached. Requiring re-auth.");
          _settingsProvider.sessionLock();
          if (mounted) {
            setState(() => _lcLastOpen = null);
          }
        }
      },
      onPause: () {
        log.finest(() => "Lifecycle: Pause");
        _resourceLabels.invalidate();
        if (_settingsProvider.lock) {
          _lcLastOpen ??= DateTime.now();
        }
      },
    );
  }

  Future<void> _handleStartup() async {
    try {
      log.finer(() => "Load Step 1: Loading Settings");
      await _settingsProvider.loadSettings();
      await _themeProvider.load();
      await _ensureNotificationListenerRegistered();

      log.finer(() => "Load Step 2: Sign in");
      final bool signedIn = await _fireflyService.signInFromStorage();
      if (signedIn) {
        await _fireflyService.tzHandler.setUseServerTime(
          _settingsProvider.useServerTime,
        );
      }
      await _initializeNotificationMigration();

      log.finer(() => "Loading done.");
    } catch (error, stackTrace) {
      // Never strand the user on the splash spinner when secure storage or
      // the encrypted notification database fails to initialize (issue #896).
      log.severe('Startup failed', error, stackTrace);
    } finally {
      if (mounted) {
        setState(() => _startup = false);
      }
    }
  }

  Future<void> _initializeNotificationMigration() async {
    if (!Platform.isAndroid) return;
    try {
      await _notificationFeatureScope.definitionStore.load();
      await _migrationReviewService.refresh(
        await _notificationFeatureScope.alertStore.load(),
      );
    } catch (error, stackTrace) {
      log.severe(
        'Failed to initialize notification migration.',
        error,
        stackTrace,
      );
    }
  }

  Future<void> _ensureNotificationListenerRegistered() async {
    try {
      await _notificationListenerRegistration.ensureRegistered();
    } catch (error, stackTrace) {
      log.severe(
        'Failed to initialize the notification listener.',
        error,
        stackTrace,
      );
    }
  }

  @override
  void dispose() {
    unawaited(_resourceLabels.close());
    _fireflyService.dispose();
    _settingsProvider.dispose();
    _themeProvider.dispose();
    _layoutProvider.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (mounted) {
      _layoutProvider.updateSize(context);
    }
  }

  Widget _getHome(SettingsProvider settings, FireflyService firefly) {
    // 1. Show Splash during initial startup or until settings are loaded
    if (_startup || !settings.loaded) {
      log.finest(
        () =>
            "_getHome: showing splash (startup: $_startup, settings: ${settings.loaded})",
      );
      return const SplashPage();
    }

    // 2. Show LockPage if security is enabled and user isn't authenticated
    if (settings.lock && !settings.isSessionAuthed) {
      log.finest(
        () =>
            "_getHome: showing lockpage (authed: ${settings.isSessionAuthed})",
      );
      return LockPage(onSuccess: settings.sessionAuthed);
    }

    // 3. Handle Login/Errors
    if (firefly.storageSignInException != null) {
      log.finest(() => "_getHome: showing splash (storageSignInException)");
      return const SplashPage();
    }

    if (!firefly.signedIn) {
      log.finest(() => "_getHome: showing login");
      return const LoginPage();
    }

    // 4. Handle Deep Links
    if (_notificationHealthPayload || _notificationMigrationReviewPayload) {
      log.finest(() => "_getHome: showing notification setup");
      return const NotificationDefinitionsPage(showAppBar: true);
    }
    if (_notificationPayload != null ||
        _quickAction == "action_transaction_add" ||
        (_filesSharedToApp?.isNotEmpty ?? false)) {
      log.finest(() => "_getHome: showing transaction");
      return TransactionPage(
        notification: _notificationPayload,
        files: _filesSharedToApp,
      );
    }

    // 5. Default to Home
    log.finest(() => "_getHome: showing navpage");
    return const NavPage();
  }

  @override
  Widget build(BuildContext context) {
    log.fine(() => "WaterflyApp() building");

    return DynamicColorBuilder(
      builder: (ColorScheme? cSchemeDynamicLight, ColorScheme? cSchemeDynamicDark) {
        log.finest(
          () =>
              "has dynamic color? light: ${cSchemeDynamicLight != null}, dark: ${cSchemeDynamicDark != null}",
        );

        return MultiProvider(
          providers: <SingleChildWidget>[
            ChangeNotifierProvider<FireflyService>.value(
              value: _fireflyService,
            ),
            Provider<FireflyResourceLabelResolver>.value(
              value: _resourceLabels,
            ),
            Provider<FireflyCurrencyResolver>.value(value: _currencyResolver),
            ChangeNotifierProvider<SettingsProvider>.value(
              value: _settingsProvider,
            ),
            ChangeNotifierProvider<ThemeProvider>.value(value: _themeProvider),
            ChangeNotifierProvider<LayoutProvider>.value(
              value: _layoutProvider,
            ),
            Provider<NotificationFeatureScope>.value(
              value: _notificationFeatureScope,
            ),
            if (_notificationDebugTools case final NotificationDebugTools tools)
              Provider<NotificationDebugTools>.value(value: tools),
            ChangeNotifierProvider<NotificationDefinitionsViewModel>.value(
              value: _notificationFeatureScope.definitionsViewModel,
            ),
            ChangeNotifierProvider<RecentNotificationsViewModel>.value(
              value: _notificationFeatureScope.recentNotificationsViewModel,
            ),
            ChangeNotifierProvider<NotificationAlertsViewModel>.value(
              value: _notificationFeatureScope.alertsViewModel,
            ),
            ChangeNotifierProvider<NotificationListenerHealthViewModel>.value(
              value: _notificationFeatureScope.healthViewModel,
            ),
          ],
          builder: (BuildContext context, _) {
            final SettingsProvider settings = context.watch<SettingsProvider>();
            final FireflyService firefly = context.watch<FireflyService>();
            // 必须在这里读取：ThemeProvider 由下方的 MultiProvider 提供，
            // 在外层 build 里 watch 会直接抛 ProviderNotFoundException（白屏）。
            final ThemeProvider themes = context.watch<ThemeProvider>();
            final AppThemeConfig themeConfig = themes.active;
            // 设计稿色板：以墨蓝为种子，再把关键角色覆盖成精确 hex。
            // 不用 fromSeed 的默认结果 —— M3 色调算法会把墨蓝洗成通用蓝。
            final ColorScheme cSchemeLight = _schemeFor(
              themeConfig.light,
              .light,
            );
            final ColorScheme cSchemeDark = _schemeFor(
              themeConfig.darkPalette,
              .dark,
            );
            final bool useDynamicLight =
                settings.dynamicColors && cSchemeDynamicLight != null;
            final bool useDynamicDark =
                settings.dynamicColors && cSchemeDynamicDark != null;
            final ColorScheme lightScheme = useDynamicLight
                ? cSchemeDynamicLight.harmonized()
                : cSchemeLight;
            final ColorScheme darkScheme = useDynamicDark
                ? cSchemeDynamicDark.harmonized()
                : cSchemeDark;

            return MaterialApp(
              title: 'Waterfly III',
              theme: _themeData(
                brightness: .light,
                config: themeConfig,
                scheme: lightScheme,
                useDynamic: useDynamicLight,
              ),
              darkTheme: _themeData(
                brightness: .dark,
                config: themeConfig,
                scheme: darkScheme,
                useDynamic: useDynamicDark,
              ),
              themeMode: settings.theme,
              localizationsDelegates: <LocalizationsDelegate<dynamic>>[
                S.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: S.supportedLocales,
              locale: settings.locale,
              navigatorKey: navigatorKey,
              // Android 15+ forces edge-to-edge for apps targeting SDK 35+.
              // Pages end in a scroll view with no bottom inset handling, so
              // the last item hides behind the system navigation bar. Keep the
              // inset at the root instead of patching every page (issue #892).
              builder: (BuildContext context, Widget? child) => ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: SafeArea(
                  top: false,
                  left: false,
                  right: false,
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
              home: _getHome(settings, firefly),
            );
          },
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// 主题装配
//
// 以前这一整块写死在 build() 里，换主题只能改源码。现在拆成三个纯函数：
// 色板 → ColorScheme → ThemeData。自定义主题只影响配色与圆角，
// 结构与交互一律不变。
// ─────────────────────────────────────────────────────────────

ColorScheme _schemeFor(ThemePalette p, Brightness brightness) {
  final bool dark = brightness == Brightness.dark;
  final Color onSecondary = p.transfer.computeLuminance() > 0.55
      ? const Color(0xFF101418)
      : Colors.white;
  return ColorScheme.fromSeed(
    seedColor: p.primary,
    brightness: brightness,
  ).copyWith(
    primary: p.primary,
    onPrimary: p.onPrimary,
    primaryContainer: p.primaryContainer,
    onPrimaryContainer: p.onPrimaryContainer,
    secondary: p.transfer,
    onSecondary: onSecondary,
    tertiary: p.transfer,
    onTertiary: onSecondary,
    surface: p.surface,
    onSurface: p.ink,
    onSurfaceVariant: p.inkSecondary,
    surfaceContainerLowest: dark ? p.page : Colors.white,
    surfaceContainerLow: p.page,
    surfaceContainer: p.fill,
    surfaceContainerHigh: p.hairline,
    surfaceContainerHighest: p.surfaceContainerHighest,
    outline: p.outline,
    outlineVariant: p.hairline,
    error: p.error,
    onError: dark ? const Color(0xFF601410) : Colors.white,
    errorContainer: dark ? const Color(0xFF601410) : const Color(0xFFFBE9E7),
    onErrorContainer: dark ? const Color(0xFFF9DEDC) : const Color(0xFF601410),
  );
}

/// 动态取色（系统壁纸）开启时，把动态 scheme 反推成一套令牌，
/// 让全 App 的 cXxx 也跟着系统配色走，而不是页面底色还停在旧主题。
ThemePalette _paletteFromScheme(ColorScheme s, bool dark) => ThemePalette(
  primary: s.primary,
  page: s.surfaceContainerLow,
  surface: s.surface,
  fill: s.surfaceContainer,
  hairline: s.outlineVariant,
  ink: s.onSurface,
  inkSecondary: s.onSurfaceVariant,
  inkTertiary: s.onSurfaceVariant,
  moneyIn: dark ? Tok.moneyInDark : Tok.moneyIn,
  moneyOut: dark ? Tok.moneyOutDark : Tok.moneyOut,
  transfer: dark ? Tok.transferDark : Tok.transfer,
  error: s.error,
  warn: dark ? Tok.warnDark : Tok.warn,
);

ThemeData _themeData({
  required Brightness brightness,
  required AppThemeConfig config,
  required ColorScheme scheme,
  required bool useDynamic,
}) {
  final bool dark = brightness == Brightness.dark;
  final ThemePalette palette = useDynamic
      ? _paletteFromScheme(scheme, dark)
      : (dark ? config.darkPalette : config.light);
  final ThemeRadius radius = config.radius;

  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: palette.page,
    inputDecorationTheme: Tok.inputTheme(
      dark: dark,
      palette: palette,
      radius: radius.control,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      modalBackgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius.sheet)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(radius.sheet)),
      ),
    ),
    // M3 的 Card 默认色是 surfaceContainerLow，而本设计的页底色正好就是
    // 这个值，会导致卡片与背景融为一体。这里把卡片强制成 surface，
    // 靠底色差而非投影建立层级。
    cardTheme: CardThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius.card),
      ),
    ),
    // FAB 是页面上唯一的「行动召唤」，用主色实底，
    // 不用 M3 默认的 primaryContainer（浅到接近白色，在浅灰页底上看不见）。
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: palette.primary,
      foregroundColor: palette.onPrimary,
      elevation: 2,
      focusElevation: 4,
      hoverElevation: 4,
      highlightElevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(radius.fab)),
      ),
    ),
    extensions: <ThemeExtension<dynamic>>[
      if (useDynamic)
        NotificationCardTheme(
          surfaceColor: dark
              ? scheme.surfaceContainerHigh
              : scheme.surfaceContainerLowest,
          nestedSurfaceColor: scheme.surfaceContainerLow,
          deepNestedSurfaceColor: scheme.surfaceContainer,
        ),
      TransactionColors(
        positiveColor: palette.moneyIn,
        negativeColor: palette.moneyOut,
        transferColor: palette.transfer,
        neutralColor: palette.inkTertiary,
      ),
      AppThemeTokens(palette: palette, radius: radius, isDark: dark),
    ],
    appBarTheme: AppBarTheme(
      shape: const RoundedRectangleBorder(),
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      },
    ),
  );
}
