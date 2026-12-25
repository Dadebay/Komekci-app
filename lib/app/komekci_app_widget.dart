part of 'komekci_app.dart';

class KomekciApp extends StatelessWidget {
  const KomekciApp({super.key, this.initialLanguage = AppLanguage.tk});

  final AppLanguage initialLanguage;
  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ChangeNotifierProvider(
        create: (_) => LanguageProvider(initialLanguage: initialLanguage),
      ),
      ChangeNotifierProvider(create: (_) => AppSettingsProvider()),
      ChangeNotifierProvider(create: (_) => MasterOfflineCache()),
      ChangeNotifierProvider(create: (_) => MasterBookingAlertController()),
      Provider<ApiClient>(
        create: (context) => ApiClient(
          languageCode: () => context.read<LanguageProvider>().language.name,
          offlineCache: context.read<MasterOfflineCache>(),
        ),
        dispose: (_, client) => client.close(),
      ),
      Provider<AuthRepository>(
        create: (context) => AuthRepository(context.read<ApiClient>()),
      ),
      Provider<MeRepository>(
        create: (context) => MeRepository(context.read<ApiClient>()),
      ),
      Provider<SupportChatRepository>(
        create: (context) => SupportChatRepository(context.read<ApiClient>()),
      ),
      Provider<InstructionRepository>(
        create: (context) => InstructionRepository(context.read<ApiClient>()),
      ),
      Provider<MasterRepository>(
        create: (context) => MasterRepository(context.read<ApiClient>()),
      ),
      Provider<BillingRepository>(
        create: (context) => BillingRepository(context.read<ApiClient>()),
      ),
      Provider<ClientRepository>(
        create: (context) => ClientRepository(context.read<ApiClient>()),
      ),
      Provider<DeviceRegistrar>(
        create: (context) => DeviceRegistrar(context.read<MeRepository>()),
      ),
      Provider<MasterServiceReminderScheduler>(
        create: (_) => MasterServiceReminderScheduler(),
      ),
      ChangeNotifierProvider(
        create: (context) => AuthProvider(
          api: context.read<ApiClient>(),
          auth: context.read<AuthRepository>(),
          meRepository: context.read<MeRepository>(),
          devices: context.read<DeviceRegistrar>(),
          serviceReminder: context.read<MasterServiceReminderScheduler>(),
        ),
      ),
      ChangeNotifierProxyProvider<AuthProvider, BillingProvider>(
        create: (context) => BillingProvider(context.read<BillingRepository>()),
        update: (_, auth, billing) => billing!..onSession(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, SupportUnreadProvider>(
        create: (context) =>
            SupportUnreadProvider(context.read<SupportChatRepository>()),
        update: (_, auth, unread) => unread!..onSession(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, CustomerProvider>(
        create: (context) => CustomerProvider(context.read<MasterRepository>()),
        update: (_, auth, customers) => customers!..onSession(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, ConnectionRequestsProvider>(
        create: (context) =>
            ConnectionRequestsProvider(context.read<MasterRepository>()),
        update: (_, auth, requests) => requests!..onSession(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, ScheduleProvider>(
        create: (context) => ScheduleProvider(context.read<MasterRepository>()),
        update: (_, auth, schedule) => schedule!..onSession(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, ServiceProvider>(
        create: (context) => ServiceProvider(
          context.read<MasterRepository>(),
          reminder: context.read<MasterServiceReminderScheduler>(),
        ),
        update: (_, auth, services) => services!..onSession(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, ClientBookingsProvider>(
        create: (context) =>
            ClientBookingsProvider(context.read<ClientRepository>()),
        update: (_, auth, bookings) => bookings!
          ..onSession(auth.me)
          ..configureReminders(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, NotificationProvider>(
        create: (context) => NotificationProvider(context.read<MeRepository>()),
        update: (_, auth, notifications) => notifications!..onSession(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, MasterProfileProvider>(
        create: (context) => MasterProfileProvider(
          me: context.read<MeRepository>(),
          master: context.read<MasterRepository>(),
          onMeChanged: context.read<AuthProvider>().applyMe,
        ),
        update: (_, auth, profile) => profile!..sync(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, ClientProfileProvider>(
        create: (context) => ClientProfileProvider(
          me: context.read<MeRepository>(),
          onMeChanged: context.read<AuthProvider>().applyMe,
        ),
        update: (_, auth, profile) => profile!..sync(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, ClientMastersProvider>(
        create: (context) =>
            ClientMastersProvider(context.read<ClientRepository>()),
        update: (_, auth, masters) => masters!..onSession(auth.me),
      ),
      ChangeNotifierProxyProvider<AuthProvider, BookingProvider>(
        create: (context) => BookingProvider(context.read<MasterRepository>()),
        update: (_, auth, booking) => booking!..onSession(auth.me),
      ),
    ],
    child: const _KomekciView(),
  );
}

final _navigatorKey = GlobalKey<NavigatorState>();
bool _chatPushPending = false;
bool _chatPushReady = false;

/// The splash is white down to the screen edge; later screens keep the black bar.
final _splashVisible = ValueNotifier(true);

void _openChatPushIfReady() {
  if (!_chatPushPending || !_chatPushReady) return;
  if (SupportChatScreen.isOpen) {
    _chatPushPending = false;
    return;
  }
  final navigator = _navigatorKey.currentState;
  if (navigator == null) return;
  _chatPushPending = false;
  navigator.push(pageRoute(const SupportChatScreen()));
}

/// Data of a push a client tapped, waiting for the navigator to be ready
/// (see [_openClientPushIfReady]).
Map<String, dynamic>? _clientPushPending;

/// An "earlier time freed up" push opens its offer; any other client push
/// (booking confirmed, request accepted, ...) opens the bookings tab.
void _openClientPushIfReady() {
  final data = _clientPushPending;
  if (data == null || !_chatPushReady) return;
  final navigator = _navigatorKey.currentState;
  if (navigator == null) return;
  _clientPushPending = null;
  final offerId = int.tryParse(
    '${data['waitlist_id'] ?? data['waitlist_offer_id']}',
  );
  if (offerId != null) {
    navigator.push(
      pageRoute(
        EarlierSlotOfferScreen(
          offerId: offerId,
          offeredStartsAt: parseApiTime(data['offered_starts_at']),
          currentStartsAt: parseApiTime(data['current_starts_at']),
          durationMin: int.tryParse('${data['service_duration_min']}'),
        ),
      ),
    );
    return;
  }
  navigator.pushAndRemoveUntil(
    pageRoute(const ClientHome(initialTab: 2)),
    (_) => false,
  );
}

class _KomekciView extends StatefulWidget {
  const _KomekciView();
  @override
  State<_KomekciView> createState() => _KomekciViewState();
}

class _KomekciViewState extends State<_KomekciView> {
  late final AppLifecycleListener _lifecycle;

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Apps stay in the background for days; pick up a server-side switch.
    _lifecycle = AppLifecycleListener(
      onResume: context.read<AppSettingsProvider>().loadSimplePayment,
    );
    // The refresh token was rejected: the session is gone, so leave whatever
    // signed-in screen is open and ask for the phone number again.
    context.read<AuthProvider>().onSessionLost = () {
      _navigatorKey.currentState?.pushAndRemoveUntil(
        pageRoute(const LoginScreen()),
        (_) => false,
      );
    };
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navigatorKey,
    debugShowCheckedModeBanner: false,
    theme: buildThemeData(
      context.watch<AppSettingsProvider>().themeTokensFor(
        context.watch<ThemeProvider>().selected,
      ),
    ),
    builder: (context, child) {
      final auth = context.watch<AuthProvider>();
      return ClientConnectionResponseHost(
        navigatorKey: _navigatorKey,
        clientId: auth.isSignedIn && !auth.isMaster ? auth.me!.id : null,
        child: MasterBookingAlertOverlay(
          child: ValueListenableBuilder(
            valueListenable: _splashVisible,
            builder: (_, splash, _) => GlobalSafeAreaWrapper(
              barColor: splash ? Colors.white : Colors.black,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      );
    },
    home: const SplashScreen(),
  );
}
