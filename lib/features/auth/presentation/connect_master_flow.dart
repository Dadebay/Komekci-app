part of '../../../app/komekci_app.dart';

/// Find a master by name, @nickname or phone prefix and send a connection
/// request. Prefix results require the backend's `partial=1` lookup support.
class ConnectMasterScreen extends StatefulWidget {
  const ConnectMasterScreen({super.key});
  @override
  State<ConnectMasterScreen> createState() => _ConnectMasterScreenState();
}

class _ConnectMasterScreenState extends State<ConnectMasterScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _searchDebounce;
  int _searchGeneration = 0;
  String _lastQuery = '';
  bool _searching = false;
  bool _connecting = false;
  bool _notFound = false;
  List<MasterBrief> _results = const [];
  String? _message;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchGeneration++;
    _controller.removeListener(_onQueryChanged);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _query {
    final raw = _controller.text.trim().replaceFirst(RegExp(r'^@'), '').trim();
    if (RegExp(r'^[+\d\s()-]+$').hasMatch(raw)) {
      var digits = raw.replaceAll(RegExp(r'\D'), '');
      if (digits.startsWith('993')) digits = digits.substring(3);
      return digits.isEmpty ? '' : '+993$digits';
    }
    return raw.toLowerCase();
  }

  bool _longEnough(String query) =>
      (query.startsWith('+993') ? query.substring(4) : query).length >= 3;

  void _onQueryChanged({bool force = false}) {
    final query = _query;
    // Caret/selection changes must not trigger another network request.
    if (!force && query == _lastQuery) return;
    _lastQuery = query;
    _searchDebounce?.cancel();
    _searchGeneration++;
    setState(() {
      _results = const [];
      _searching = false;
      _notFound = false;
      _message = null;
    });
    if (_longEnough(query)) {
      _searchDebounce = Timer(
        const Duration(milliseconds: 400),
        () => _search(automatic: true),
      );
    }
  }

  void _clear() {
    _controller.clear();
    _onQueryChanged(force: true);
  }

  Future<void> _search({bool automatic = false}) async {
    _searchDebounce?.cancel();
    final query = _query;
    final generation = ++_searchGeneration;
    final language = context.read<LanguageProvider>().language;
    final masters = context.read<ClientMastersProvider>();
    if (!_longEnough(query)) {
      setState(() {
        _results = const [];
        _searching = false;
        _notFound = false;
        _message = AppStrings.authEnterAtLeast3Characters.select(language);
      });
      return;
    }
    if (!automatic) FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _message = null;
      _notFound = false;
      _results = const [];
    });
    try {
      final found = await masters.search(query);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searching = false;
        _results = found;
        _notFound = found.isEmpty;
      });
    } on ApiException catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searching = false;
        if (error.code == ApiErrors.masterNotFound) {
          _notFound = true;
        } else {
          _message = apiErrorMessage(error, language);
        }
      });
    } catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searching = false;
        _message = apiErrorMessage(error, language);
      });
    }
  }

  Future<void> _connect(MasterBrief master) async {
    if (_connecting) return;
    final language = context.read<LanguageProvider>().language;
    final masters = context.read<ClientMastersProvider>();
    setState(() {
      _connecting = true;
      _message = null;
    });
    final ClientConnection connection;
    try {
      connection = await masters.connect(master.id);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _message = apiErrorMessage(error, language);
      });
      return;
    }
    if (!mounted) return;
    setState(() => _connecting = false);
    if (connection.status == ConnectionStatus.accepted) {
      Navigator.pushAndRemoveUntil(
        context,
        pageRoute(const ClientHome()),
        (_) => false,
      );
      return;
    }
    Navigator.push(context, pageRoute(RequestPendingScreen(master: master)));
  }

  /// Seeds the field with a prefix and puts the caret after it.
  void _fill(String prefix) {
    _controller.value = TextEditingValue(
      text: prefix,
      selection: TextSelection.collapsed(offset: prefix.length),
    );
    _onQueryChanged(force: true);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    final tokens = context.appTokens;
    final masters = context.watch<ClientMastersProvider>();
    final connections = {for (final c in masters.connections) c.master.id: c};

    return Scaffold(
      backgroundColor: tokens.surface,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.maybePop(context),
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: tokens.border.withValues(alpha: .8),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: tokens.textPrimary.withValues(alpha: .06),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: AppIcon(
                        Icons.arrow_back,
                        size: 19,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      AppStrings.authAddMaster.select(language),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 44),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                children: [
                  _ConnectHero(
                    title: AppStrings.authConnectToYourMaster.select(language),
                    subtitle: AppStrings.authEnterYourMasterSNickname.select(
                      language,
                    ),
                  ),
                  const SizedBox(height: 22),
                  _SearchBox(
                    controller: _controller,
                    focusNode: _focus,
                    searching: _searching,
                    hint: AppStrings.authNicknameOr993Phone.select(language),
                    onSearch: () => _search(),
                    onClear: _clear,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _HintChip(
                        icon: Icons.person_outline,
                        label: AppStrings.authNickname2.select(language),
                        onTap: () => _fill('@'),
                      ),
                      const SizedBox(width: 8),
                      _HintChip(
                        icon: Icons.phone_outlined,
                        label: AppStrings.profilePhone.select(language),
                        onTap: () => _fill('+993 '),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  if (_message != null) ...[
                    _FieldError(_message!),
                    const SizedBox(height: 14),
                  ],
                  if (_results.isNotEmpty)
                    for (final result in _results)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _MasterResultCard(
                          master: result,
                          connection: connections[result.id],
                          connecting: _connecting,
                          onConnect: () => _connect(result),
                        ),
                      )
                  else if (_notFound)
                    _NotFoundNote(
                      title: AppStrings.authNoMasterFound.select(language),
                      text: AppStrings.authCheckThatTheNicknameOr.select(
                        language,
                      ),
                    )
                  else if (!_searching)
                    _HowItWorks(
                      title: AppStrings.authHowItWorks.select(language),
                      steps: [
                        (
                          Icons.chat_bubble_outline,
                          AppStrings.authAskYourMasterForTheir.select(language),
                          AppStrings.authOrUseTheirPhoneNumber.select(language),
                        ),
                        (
                          Icons.search,
                          AppStrings.authSearchAndSendARequest.select(language),
                          AppStrings.authTheMasterAddsYouTo.select(language),
                        ),
                        (
                          Icons.calendar_month_outlined,
                          AppStrings.authBookAppointments.select(language),
                          AppStrings.authOnceAcceptedYouCanSee.select(language),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pushAndRemoveUntil(
                context,
                pageRoute(const ClientHome()),
                (_) => false,
              ),
              child: Text(
                AppStrings.authILlConnectLater.select(language),
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

/// Soft accent card at the top: haloed icon, heading and a line of help.
