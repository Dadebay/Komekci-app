part of '../../../app/komekci_app.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();
  bool _isOnline = true;
  AppTranslation _status = AppStrings.splashChecking;
  final _intro = VideoPlayerController.asset(
    'assets/videos/splash_intro.mp4',
    // The video is silent; don't stop the user's music on every launch.
    videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
  );

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final settings = context.read<AppSettingsProvider>();
    final language = context.read<LanguageProvider>();
    final theme = context.read<ThemeProvider>();
    final auth = context.read<AuthProvider>();
    final serviceReminder = context.read<MasterServiceReminderScheduler>();
    final requestedLocale = language.language;
    final intro = _playIntro();
    late SessionRestore restore;
    // The public settings call doubles as the server ping: stay here until it
    // answers. A master with saved data still gets in (offline mode).
    while (true) {
      final result = await Future.wait<Object?>([
        settings.load(locale: language.language),
        auth.restoreSession(),
      ]);
      if (!mounted) return;
      restore = result[1] as SessionRestore;
      if (restore == SessionRestore.signedIn ||
          (settings.loaded && restore == SessionRestore.none)) {
        break;
      }
      setState(() {
        _isOnline = false;
        _status = AppStrings.splashServerUnavailable;
      });
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted) return;
    }
    await intro;
    if (!mounted) return;
    // The backend decides which languages exist; don't leave the app on one
    // it has switched off.
    if (settings.locales.isNotEmpty &&
        !settings.locales.contains(language.language)) {
      language.select(settings.locales.first);
    }
    if (settings.themes.isNotEmpty) {
      final preferred = enabledThemeForStyle(
        settings.themes,
        themeStyleFor(theme.selected),
      );
      if (preferred != null && preferred != theme.selected) {
        theme.select(preferred);
      } else if (!settings.themes.contains(theme.selected)) {
        theme.select(settings.themes.first);
      }
    }
    _isOnline = settings.loaded;
    // A tapped notification's launch payload is local even if connectivity is
    // gone by the time the app opens.
    await _initializeFirebase();
    final me = restore == SessionRestore.signedIn ? auth.me : null;
    if (me?.isMaster != true) {
      try {
        await serviceReminder.sync(
          masterId: null,
          hasServices: false,
          locale: 'tk',
        );
      } catch (error) {
        debugPrint('Could not clear master service reminder: $error');
      }
    }
    if (me != null) {
      // Signed in already: take the account's saved language and theme.
      for (final candidate in settings.locales) {
        if (candidate.name == me.locale) language.select(candidate);
      }
      for (final candidate in KomekciTheme.values) {
        if (candidate.name == me.theme) {
          final enabled = enabledThemeForStyle(
            settings.themes,
            themeStyleFor(candidate),
          );
          if (enabled != null) theme.select(enabled);
          break;
        }
      }
      if ((settings.locales.isNotEmpty &&
              me.locale != language.language.name) ||
          (settings.themes.isNotEmpty && me.theme != theme.selected.name)) {
        await auth.savePreferences(
          locale: settings.locales.isEmpty ? null : language.language.name,
          theme: settings.themes.isEmpty ? null : theme.selected.name,
        );
      }
    }
    if (requestedLocale != language.language) {
      await settings.load(locale: language.language);
    }
    if (mounted) {
      setState(
        () => _status = _isOnline
            ? AppStrings.splashReady
            : AppStrings.splashOffline,
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    _splashVisible.value = false;
    Navigator.pushReplacement(
      context,
      pageRoute(me == null ? const LanguageScreen() : homeForAccount(me)),
    );
    _chatPushReady = me != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openChatPushIfReady();
      _openClientPushIfReady();
    });
  }

  /// Completes when the intro has played once; a video that can't play must
  /// never keep the app closed.
  Future<void> _playIntro() async {
    try {
      await _intro.initialize().timeout(const Duration(seconds: 3));
      if (!mounted) return;
      setState(() {});
      await _intro.play();
      await Future<void>.delayed(_intro.value.duration);
    } catch (error) {
      debugPrint('Splash video failed: $error');
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _ambient.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    return Scaffold(
      // The video's own background, so its edges never show.
      backgroundColor: Colors.white,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_intro.value.isInitialized)
            Semantics(
              label: 'KAMAT',
              image: true,
              child: FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox.fromSize(
                  size: _intro.value.size,
                  child: VideoPlayer(_intro),
                ),
              ),
            ),
          AnimatedBuilder(
            animation: _ambient,
            builder: (_, _) => SafeArea(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 46),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 3,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Stack(
                              children: [
                                Container(color: line),
                                Align(
                                  alignment: Alignment(
                                    -1 + 2 * _ambient.value,
                                    0,
                                  ),
                                  child: Container(
                                    width: 50,
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          Colors.transparent,
                                          gold,
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 15),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AppIcon(
                              _isOnline
                                  ? Icons.wifi_rounded
                                  : Icons.wifi_off_rounded,
                              color: Colors.black45,
                              size: 15,
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                _status.select(language),
                                style: const TextStyle(
                                  color: Colors.black54,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 38),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
