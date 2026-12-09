part of '../../../app/komekci_app.dart';

/// Watches client connection decisions independently of the current route.
class ClientConnectionResponseHost extends StatefulWidget {
  const ClientConnectionResponseHost({
    super.key,
    required this.navigatorKey,
    required this.clientId,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final int? clientId;
  final Widget child;

  @override
  State<ClientConnectionResponseHost> createState() =>
      _ClientConnectionResponseHostState();
}

class _ClientConnectionResponseHostState
    extends State<ClientConnectionResponseHost>
    with WidgetsBindingObserver {
  ClientMastersProvider? _masters;
  Timer? _timer;
  bool _foreground = true;
  bool _scheduled = false;
  bool _presenting = false;
  DialogRoute<void>? _dialog;
  final Map<Route<dynamic>, int> _pendingRoutes = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final masters = context.read<ClientMastersProvider>();
    if (_masters != masters) {
      _masters?.removeListener(_sync);
      _masters = masters..addListener(_sync);
    }
    _sync();
  }

  @override
  void didUpdateWidget(ClientConnectionResponseHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clientId != widget.clientId) {
      final dialog = _dialog;
      if (dialog != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (dialog.isActive) dialog.navigator?.removeRoute(dialog);
        });
      }
    }
    _sync();
  }

  void registerPendingRoute(Route<dynamic> route, int masterId) {
    _pendingRoutes[route] = masterId;
    _sync();
  }

  void unregisterPendingRoute(Route<dynamic>? route) {
    _pendingRoutes.remove(route);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
    if (_foreground) unawaited(_poll());
  }

  void _sync() {
    if (!mounted) return;
    final active = widget.clientId != null && _foreground;
    if (active && (_masters?.pending.isNotEmpty ?? false)) {
      _timer ??= Timer.periodic(
        const Duration(seconds: 10),
        (_) => unawaited(_poll()),
      );
    } else {
      _timer?.cancel();
      _timer = null;
    }
    if (!active ||
        _scheduled ||
        _presenting ||
        !(_masters?.responses.isNotEmpty ?? false)) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _scheduled = false;
      if (!mounted || !_foreground || widget.clientId == null) return;
      await _presentResponse();
    });
  }

  Future<void> _poll() async {
    final masters = _masters;
    if (!mounted ||
        !_foreground ||
        widget.clientId == null ||
        masters == null ||
        masters.loading ||
        masters.pending.isEmpty) {
      return;
    }
    try {
      await masters.load();
    } catch (error) {
      debugPrint('Refreshing connection responses failed: $error');
    }
  }

  Future<void> _presentResponse() async {
    if (_presenting) return;
    final navigator = widget.navigatorKey.currentState;
    if (navigator?.overlay == null) return;
    _presenting = true;
    try {
      final response = _masters?.takeResponse();
      if (response == null ||
          (response.accountId != null &&
              response.accountId != widget.clientId)) {
        return;
      }
      final waiting = _pendingRoutes.entries.any(
        (entry) => entry.key.isCurrent && entry.value == response.master.id,
      );
      if (waiting) {
        navigator!.pushAndRemoveUntil(
          pageRoute(const ClientHome()),
          (_) => false,
        );
      }
      final declined = response.status == ConnectionStatus.declined;
      final dialog = DialogRoute<void>(
        context: navigator!.overlay!.context,
        builder: (dialogContext) {
          final language = dialogContext.watch<LanguageProvider>().language;
          final tokens = dialogContext.appTokens;
          return AlertDialog(
            icon: Icon(
              declined ? Icons.cancel_outlined : Icons.check_circle_outline,
              color: declined ? tokens.danger : tokens.success,
            ),
            title: Text(
              (declined
                      ? AppStrings.authRequestDeclined
                      : AppStrings.authRequestAccepted)
                  .select(language),
            ),
            content: Text(
              (declined
                      ? AppStrings.authRequestDeclinedDetail
                      : AppStrings.authMasterAcceptedYou(response.master.name))
                  .select(language),
              textAlign: TextAlign.center,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(AppStrings.notificationsGotIt.select(language)),
              ),
            ],
          );
        },
      );
      _dialog = dialog;
      await navigator.push(dialog);
    } finally {
      _dialog = null;
      _presenting = false;
      if (mounted) _sync();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _masters?.removeListener(_sync);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
