part of '../../../app/komekci_app.dart';

class CabinetScreen extends StatefulWidget {
  const CabinetScreen({super.key});

  @override
  State<CabinetScreen> createState() => _CabinetScreenState();
}

class _CabinetScreenState extends State<CabinetScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final requests = context.read<ConnectionRequestsProvider>();
      if (!requests.loading) requests.load();
      final auth = context.read<AuthProvider>();
      if (auth.accountMode == null) unawaited(_loadAccountMode(auth));
    });
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    final tokens = context.appTokens;
    final pendingRequests = context.watch<ConnectionRequestsProvider>().count;
    final paymentsHidden = context.watch<AppSettingsProvider>().paymentsHidden;
    final entries = <(IconData, String, Widget)>[
      (
        Icons.person_outline,
        AppStrings.profileProfile.select(language),
        const CabinetProfileScreen(),
      ),
      (
        Icons.content_cut,
        AppStrings.servicesServices.select(language),
        const ServicesScreen(),
      ),
      (
        Icons.schedule_outlined,
        AppStrings.cabinetWorkingHours.select(language),
        const WorkingHoursScreen(),
      ),
      (
        Icons.send_outlined,
        AppStrings.cabinetClientMessages.select(language),
        const ClientNotifyScreen(),
      ),
      if (!paymentsHidden)
        (
          Icons.account_balance_wallet_outlined,
          AppStrings.cabinetBillingSubscription.select(language),
          const BillingScreen(),
        ),
      (
        Icons.person_add_alt_1_outlined,
        AppStrings.requestsConnectionRequests.select(language),
        const RequestsScreen(),
      ),
      (
        Icons.inbox_outlined,
        AppStrings.profileNotifications.select(language),
        const ClientNotificationSettingsScreen(),
      ),
      (
        Icons.auto_stories_outlined,
        AppStrings.guideTitle.select(language),
        const InstructionLibraryScreen(),
      ),
      (
        Icons.help_outline,
        AppStrings.profileHelp.select(language),
        const SupportScreen(),
      ),
    ];
    return Scaffold(
      backgroundColor: tokens.surface,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 110),
          children: [
            Row(
              children: [
                Tooltip(
                  message: AppStrings.profileSettings.select(language),
                  child: _RoundIconButton(
                    icon: Icons.settings_outlined,
                    onTap: () => Navigator.push(
                      context,
                      pageRoute(const CabinetSettingsScreen()),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    AppStrings.cabinetCabinet.select(language),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _RoundIconButton(
                  icon: Icons.notifications_none,
                  onTap: () => Navigator.push(
                    context,
                    pageRoute(const ClientNotificationSettingsScreen()),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _MasterCard(
              onTap: () => Navigator.push(
                context,
                pageRoute(const CabinetProfileScreen()),
              ),
            ),
            const SizedBox(height: 14),
            if (!paymentsHidden) const _SubscriptionDaysCard(),
            const SizedBox(height: 8),
            ...List.generate(entries.length, (index) {
              final entry = entries[index];
              return _CabinetRow(
                index: index + 1,
                icon: entry.$1,
                label: entry.$2,
                badgeCount: entry.$3 is RequestsScreen ? pendingRequests : 0,
                onTap: () => Navigator.push(context, pageRoute(entry.$3)),
              );
            }),
            if (context.watch<AuthProvider>().canSwitchMode)
              _CabinetRow(
                index: entries.length + 1,
                icon: Icons.swap_horiz_outlined,
                label: AppStrings.cabinetBecomeClient.select(language),
                badgeCount: 0,
                onTap: () => _confirmSwitchToClient(context),
              ),
            const SizedBox(height: 14),
            if (!paymentsHidden) _SubscriptionNotice(),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: OutlinedButton.icon(
                onPressed: () => _confirmSignOut(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tokens.danger,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                ),
                icon: const AppIcon(Icons.logout, size: 18),
                label: Text(AppStrings.cabinetSignOut.select(language)),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: () => _confirmDeleteAccount(context),
                child: Text(
                  AppStrings.profileDeleteAccount.select(language),
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Uploads the master's new profile photo, surfacing a failure as a snackbar.
Future<void> _uploadAvatar(BuildContext context, File file) async {
  final toast = AppToast.of(context);
  final language = context.read<LanguageProvider>().language;
  try {
    await context.read<MasterProfileProvider>().setAvatar(file);
  } catch (error) {
    toast.error(apiErrorMessage(error, language));
  }
}

/// A master switches to the client mode so they can browse masters and place
/// an order like a customer. `POST /v1/me/switch-mode` keeps the same
/// account and token; the client role is already implied by the master role,
/// so this never needs [AuthProvider.activateMaster]'s client counterpart.
Future<void> _confirmSwitchToClient(BuildContext context) async {
  final language = context.read<LanguageProvider>().language;
  final confirmed = await _showConfirmDialog(
    context,
    icon: Icons.swap_horiz_outlined,
    title: AppStrings.cabinetSwitchToClientConfirmTitle.select(language),
    message: AppStrings.cabinetSwitchToClientConfirmMessage.select(language),
    confirmLabel: AppStrings.switchModeContinue.select(language),
    cancelLabel: AppStrings.switchModeNo.select(language),
  );
  if (!confirmed || !context.mounted) return;
  final navigator = Navigator.of(context);
  final auth = context.read<AuthProvider>();
  final ok = await runApi(context, () => auth.switchMode(UserRole.client));
  if (ok) {
    navigator.pushAndRemoveUntil(pageRoute(const ClientHome()), (_) => false);
  }
}

/// Loads [AuthProvider.accountMode] in the background; a failure just keeps
/// the switch-mode row hidden, same as if the account has no second role.
Future<void> _loadAccountMode(AuthProvider auth) async {
  try {
    await auth.loadAccountMode();
  } catch (error) {
    debugPrint('Loading account mode failed: $error');
  }
}
