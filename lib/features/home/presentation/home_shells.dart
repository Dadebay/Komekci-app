part of '../../../app/komekci_app.dart';

/// Entry point after sign-in or session restore.
Widget homeForAccount(Me me) =>
    me.isMaster ? const MasterEntryGate() : const ClientHome();

/// Checks fresh server billing before a master can enter the app.
class MasterEntryGate extends StatefulWidget {
  const MasterEntryGate({super.key});

  @override
  State<MasterEntryGate> createState() => _MasterEntryGateState();
}

class _MasterEntryGateState extends State<MasterEntryGate>
    with WidgetsBindingObserver {
  Billing? _billing;
  Object? _error;
  bool _checking = true;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_checking &&
        ModalRoute.of(context)?.isCurrent == true) {
      _check(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// [silent] is the re-check when the app comes back to the foreground: the
  /// screen stays as it is (no spinner, so the master is not thrown back to
  /// the first tab), and nothing changes unless the server's answer says the
  /// master may no longer enter, or may enter again.
  Future<void> _check({bool silent = false}) async {
    // With nothing on screen yet (first check or the error page) there is
    // nothing to keep: show the normal spinner.
    silent = silent && _billing != null;
    if (!silent && !_checking) {
      setState(() {
        _checking = true;
        _billing = null;
        _error = null;
      });
    }
    try {
      final billing = await context.read<BillingRepository>().billing();
      if (!mounted) return;
      if (silent && _billing != null) {
        if (billing.permitsMasterEntry == _billing!.permitsMasterEntry) return;
      }
      setState(() {
        _billing = billing;
        _error = null;
        _checking = false;
      });
    } catch (error) {
      if (!mounted || silent) return;
      setState(() {
        _error = error;
        _checking = false;
      });
    }
  }

  Future<void> _leavePayment() async {
    if (_leaving) return;
    final language = context.read<LanguageProvider>().language;
    final confirmed = await _showConfirmDialog(
      context,
      icon: Icons.logout,
      title: AppStrings.homeSwitchAccounts.select(language),
      message: AppStrings.homeSignOutOfTheMaster.select(language),
      confirmLabel: AppStrings.profileSignOut2.select(language),
      cancelLabel: AppStrings.servicesCancel.select(language),
    );
    if (!confirmed || !mounted || _leaving) return;
    setState(() => _leaving = true);
    final navigator = Navigator.of(context);
    try {
      await context.read<AuthProvider>().signOut();
      if (!mounted) return;
      navigator.pushAndRemoveUntil(pageRoute(const RoleScreen()), (_) => false);
    } catch (error) {
      if (!mounted) return;
      setState(() => _leaving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(apiErrorMessage(error, language))));
    }
  }

  @override
  Widget build(BuildContext context) {
    // With payments hidden there is no way to pay, so nobody is held here.
    if (context.watch<AppSettingsProvider>().paymentsHidden) {
      return const MasterHome();
    }
    final billing = _billing;
    if (billing != null) {
      return billing.permitsMasterEntry
          ? const MasterHome()
          : MasterSubscriptionScreen(onboarding: false, onLeave: _leavePayment);
    }
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    return Scaffold(
      backgroundColor: tokens.surface,
      body: SafeArea(
        child: Center(
          child: _checking
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: RetryErrorState(
                    title: AppStrings.homeCouldNotCheckPayment.select(language),
                    text: apiErrorMessage(_error!, language),
                    retryLabel: AppStrings.profileTryAgain.select(language),
                    onRetry: _check,
                  ),
                ),
        ),
      ),
    );
  }
}

class ClientHome extends StatefulWidget {
  const ClientHome({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  State<ClientHome> createState() => _ClientHomeState();
}

class _ClientHomeState extends State<ClientHome> {
  late int tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
    // Loaded once per visit to this shell so the profile tab can offer
    // "switch back to master" only to an account that actually holds the
    // master role (a master who switched to client mode, not a plain
    // client).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      if (auth.accountMode == null) unawaited(_loadAccountMode(auth));
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    final pages = [
      const ClientHomeDashboard(),
      const ClientMastersScreen(),
      const ClientBookingsScreen(),
      const ClientProfile(),
    ];
    final home = Scaffold(
      extendBody: true,
      backgroundColor: tokens.surface,
      floatingActionButton: tab == 0 ? const InstructionHelpFab() : null,
      body: SafeArea(bottom: false, child: pages[tab]),
      bottomNavigationBar: GlassNavBar(
        docked: true,
        currentIndex: tab,
        onSelected: (v) => setState(() => tab = v),
        icons: const [
          HugeIcons.strokeRoundedHome03,
          HugeIcons.strokeRoundedUserStar01,
          HugeIcons.strokeRoundedCalendar05,
          HugeIcons.strokeRoundedUserCircle,
        ],
        labels: [
          AppStrings.homeHome.select(language),
          AppStrings.profileMyMasters.select(language),
          AppStrings.homeBookings2.select(language),
          AppStrings.profileProfile.select(language),
        ],
      ),
    );
    return PermissionReminderHost(needsCalendar: true, child: home);
  }
}

class MasterHome extends StatefulWidget {
  const MasterHome({super.key});
  @override
  State<MasterHome> createState() => _MasterHomeState();
}

class _MasterHomeState extends State<MasterHome> with WidgetsBindingObserver {
  int tab = 0;
  Timer? _connectionRequestsRefresh;
  Timer? _savedDataRefresh;
  StreamSubscription<List<ConnectivityResult>>? _connectivityChanges;
  bool _refreshingSavedData = false;
  late final MasterBookingAlertController _bookingAlerts;
  late final ConnectionRequestsProvider _requestsProvider;
  // Request ids already known; only ones that appear later pop the dialog.
  final Set<int> _knownRequestIds = {};
  bool _requestDialogOpen = false;

  @override
  void initState() {
    super.initState();
    _bookingAlerts = context.read<MasterBookingAlertController>();
    _requestsProvider = context.read<ConnectionRequestsProvider>()
      ..addListener(_onRequestsChanged);
    _knownRequestIds.addAll(
      _requestsProvider.requests.map((request) => request.id),
    );
    _onRequestsChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bookingAlerts.setHomeReady(true);
    });
    WidgetsBinding.instance.addObserver(this);
    _connectionRequestsRefresh = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(_refreshConnectionRequests()),
    );
    _savedDataRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
      // Wi-Fi can stay "connected" the whole time, so no connectivity event
      // ever fires; keep retrying while saved data is shown.
      if (mounted && context.read<MasterOfflineCache>().usingCachedData) {
        unawaited(_refreshSavedData());
      }
    });
    _connectivityChanges = Connectivity().onConnectivityChanged.listen((
      networks,
    ) {
      if (mounted &&
          networks.any((network) => network != ConnectivityResult.none) &&
          context.read<MasterOfflineCache>().usingCachedData) {
        unawaited(_refreshSavedData());
      }
    });
  }

  Future<void> _refreshSavedData() async {
    if (_refreshingSavedData || !mounted) return;
    setState(() => _refreshingSavedData = true);
    final startedAt = DateTime.now();
    final cache = context.read<MasterOfflineCache>();
    try {
      try {
        await context.read<AuthProvider>().refreshMe();
      } catch (_) {
        // Keep the locally restored session while the network is unavailable.
      }
      if (!mounted) return;
      await Future.wait([
        context.read<BookingProvider>().refresh(),
        context.read<CustomerProvider>().load(),
        context.read<ScheduleProvider>().load(),
        context.read<ScheduleProvider>().loadClosedTimes(
          appToday(),
          force: true,
        ),
        context.read<ServiceProvider>().load(),
        context.read<MasterProfileProvider>().refresh(),
      ]);
      cache.forgetStaleBefore(startedAt);
    } finally {
      if (mounted) setState(() => _refreshingSavedData = false);
    }
  }

  /// Requests loaded before this shell are already known. Later arrivals,
  /// including after a failed initial load, open over any current page.
  void _onRequestsChanged() {
    if (!mounted || !_requestsProvider.loaded) return;
    final requests = _requestsProvider.requests;
    final fresh = [
      for (final r in requests)
        if (!_knownRequestIds.contains(r.id)) r,
    ];
    if (fresh.isEmpty) return;
    // Use the root navigator even when a cabinet/detail page is on top.
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (_requestDialogOpen ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    _requestDialogOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (!mounted ||
          (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
        _requestDialogOpen = false;
        return;
      }
      _knownRequestIds.addAll(fresh.map((r) => r.id));
      try {
        await showNewConnectionRequestDialog(context, fresh);
      } finally {
        _requestDialogOpen = false;
        // Requests arriving while this dialog was open must not wait for a
        // changed server list to notify listeners again.
        if (mounted) _onRequestsChanged();
      }
    });
  }

  Future<void> _refreshConnectionRequests() async {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    try {
      await _requestsProvider.load(silent: true);
    } catch (error) {
      debugPrint('Refreshing master connection requests failed: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _onRequestsChanged();
      unawaited(_refreshConnectionRequests());
      if (context.read<MasterOfflineCache>().usingCachedData) {
        unawaited(_refreshSavedData());
      }
    }
  }

  @override
  void dispose() {
    _bookingAlerts.setHomeReady(false);
    _requestsProvider.removeListener(_onRequestsChanged);
    _connectionRequestsRefresh?.cancel();
    _savedDataRefresh?.cancel();
    _connectivityChanges?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Set right before jumping to the Senenama tab from the home dashboard's
  /// day list, so that tab opens on the tapped day instead of "today".
  DateTime? _scheduleInitialDate;

  void _goToSchedule(DateTime day) => setState(() {
    _scheduleInitialDate = day;
    tab = 2;
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    final language = context.watch<LanguageProvider>().language;
    final pendingRequests = context.select<ConnectionRequestsProvider, int>(
      (requests) => requests.count,
    );
    final showingSavedData = context
        .watch<MasterOfflineCache>()
        .usingCachedData;
    // Index 3 ("Müşderi goşmak") is a push-style action, not a persistent tab —
    // the form has its own back arrow and pops rather than swapping content.
    final pages = [
      HomeDashboardScreen(onViewSchedule: _goToSchedule),
      const CustomersScreen(),
      ScheduleScreen(initialDate: _scheduleInitialDate),
      const SizedBox.shrink(),
      const CabinetScreen(),
    ];
    final home = Scaffold(
      extendBody: true,
      backgroundColor: tokens.surface,
      floatingActionButton: tab == 0 ? const InstructionHelpFab() : null,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (showingSavedData)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                color: tokens.warning.withValues(alpha: .12),
                child: Row(
                  children: [
                    AppIcon(
                      Icons.wifi_off_outlined,
                      color: tokens.textPrimary,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        AppStrings.homeShowingSavedDataInternetIs.select(
                          language,
                        ),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: AppStrings.homeRefresh.select(language),
                      onPressed: _refreshingSavedData
                          ? null
                          : _refreshSavedData,
                      icon: _refreshingSavedData
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : AppIcon(
                              Icons.refresh,
                              color: tokens.textPrimary,
                              size: 19,
                            ),
                    ),
                  ],
                ),
              ),
            Expanded(child: pages[tab]),
          ],
        ),
      ),
      bottomNavigationBar: GlassNavBar(
        docked: true,
        currentIndex: tab,
        badgeCounts: {4: pendingRequests},
        onSelected: (v) {
          if (v == 3) {
            Navigator.push(context, pageRoute(const CustomerFormScreen()));
            return;
          }
          if (v == 2) _scheduleInitialDate = null;
          setState(() => tab = v);
        },
        icons: const [
          HugeIcons.strokeRoundedHome03,
          HugeIcons.strokeRoundedUserGroup,
          HugeIcons.strokeRoundedCalendar05,
          HugeIcons.strokeRoundedUserAdd01,
          HugeIcons.strokeRoundedUserCircle,
        ],
        labels: [
          AppStrings.homeHome.select(language),
          AppStrings.homeCustomers.select(language),
          AppStrings.homeCalendar.select(language),
          AppStrings.homeAddCustomer.select(language),
          AppStrings.homeCabinet.select(language),
        ],
      ),
    );
    return PermissionReminderHost(needsCalendar: false, child: home);
  }
}
