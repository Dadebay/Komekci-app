part of '../../../app/komekci_app.dart';

/// SMS verification: the server texts a six-digit code to [phone]. The user
/// types it, or Android reads it from the SMS (User Consent, no SMS
/// permission) and fills it in. On success the whole stack is replaced by
/// [nextBuilder].
class SmsOtpScreen extends StatefulWidget {
  const SmsOtpScreen({
    super.key,
    required this.phone,
    required this.challenge,
    required this.nextBuilder,
    this.purpose = 'login',
    this.role,
    this.onVerified,
  });

  /// API form, `+993XXXXXXXX`.
  final String phone;
  final SmsOtpChallenge challenge;
  final Widget Function(Me me) nextBuilder;
  final String purpose;
  final String? role;
  final Future<void> Function(Me me)? onVerified;

  @override
  State<SmsOtpScreen> createState() => _SmsOtpScreenState();
}

class _SmsOtpScreenState extends State<SmsOtpScreen> {
  static const _codeLength = 6;

  late SmsOtpChallenge _challenge = widget.challenge;
  final _codeController = TextEditingController();
  final _sms = const SmsCodeListener();
  Timer? _clock;
  bool _verifying = false;
  bool _resending = false;
  int _resendSecondsLeft = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startCountdown(_challenge.retryAfter);
    _listenForSms();
  }

  @override
  void dispose() {
    _sms.cancel();
    _clock?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _clock?.cancel();
    _resendSecondsLeft = max(0, seconds);
    if (_resendSecondsLeft == 0) return;
    _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        if (_resendSecondsLeft > 0) _resendSecondsLeft -= 1;
        if (_resendSecondsLeft == 0) timer.cancel();
      });
    });
  }

  /// Android: fills in and submits the code from the incoming SMS.
  Future<void> _listenForSms() async {
    await _sms.cancel();
    final code = await _sms.listen();
    if (!mounted || code == null || _verifying) return;
    _codeController.text = code;
    await _verify();
  }

  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (_verifying || code.length != _codeLength) return;
    final auth = context.read<AuthProvider>();
    final language = context.read<LanguageProvider>().language;
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final me = await auth.verifySmsOtp(_challenge, code);
      await _finishSignIn(me);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _verifying = false;
        _error = apiErrorMessage(error, language);
      });
    }
  }

  Future<void> _finishSignIn(Me me) async {
    await _sms.cancel();
    _clock?.cancel();
    if (widget.onVerified case final onVerified?) {
      try {
        await onVerified(me);
      } catch (error) {
        debugPrint('SMS verification follow-up failed: $error');
      }
    }
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushAndRemoveUntil(pageRoute(widget.nextBuilder(me)), (_) => false);
  }

  /// One tap, one request: the button stays off until `retry_after` passes.
  Future<void> _resend() async {
    if (_resending || _verifying || _resendSecondsLeft > 0) return;
    final auth = context.read<AuthProvider>();
    final language = context.read<LanguageProvider>().language;
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      final next = await auth.requestSmsOtp(
        widget.phone,
        purpose: widget.purpose,
        role: widget.role ?? _challenge.role,
      );
      if (!mounted) return;
      if (next == null) {
        await _finishSignIn(auth.me!);
        return;
      }
      _codeController.clear();
      setState(() {
        _challenge = next;
        _resending = false;
      });
      _startCountdown(next.retryAfter);
      _listenForSms();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _resending = false;
        _error = apiErrorMessage(error, language);
        if (error is ApiException && error.retryAfterSeconds != null) {
          _startCountdown(error.retryAfterSeconds!);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    final tokens = context.appTokens;
    final canResend = _resendSecondsLeft == 0 && !_resending && !_verifying;

    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: AppBar(
        backgroundColor: tokens.surface,
        leading: IconButton(
          icon: const AppIcon(Icons.arrow_back),
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Column(
            children: [
              AppIcon(Icons.sms_outlined, size: 68, color: tokens.accent),
              const SizedBox(height: 16),
              Text(
                AppStrings.authConfirmBySms.select(language),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.3,
                ),
              ),
              const SizedBox(height: 10),
              Text.rich(
                _boldPhone(
                  AppStrings.profileEnterThe6DigitCode(
                    displayPhone(widget.phone),
                  ).select(language),
                  displayPhone(widget.phone),
                  tokens.textPrimary,
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 26),
              // Same boxed code field as the Yaka app.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: tokens.surfaceElevated,
                  border: Border.all(color: tokens.border),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .04),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.authCode.select(language),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _CodeBoxes(
                      controller: _codeController,
                      length: _codeLength,
                      enabled: !_verifying,
                      hasError: _error != null,
                      onChanged: (value) {
                        if (_error != null) setState(() => _error = null);
                        if (value.length == _codeLength) _verify();
                      },
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tokens.danger,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: canResend ? _resend : null,
                icon: AppIcon(
                  Icons.refresh,
                  size: 18,
                  color: canResend ? tokens.accent : tokens.disabled,
                ),
                label: Text(
                  _resending
                      ? AppStrings.authSending.select(language)
                      : _resendSecondsLeft == 0
                      ? AppStrings.authGetANewCode.select(language)
                      : AppStrings.authNewCodeInS(
                          _resendSecondsLeft,
                        ).select(language),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: canResend ? tokens.accent : tokens.disabled,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 14),
          child: PrimaryButton(
            label: AppStrings.profileConfirm.select(language),
            loading: _verifying,
            onTap: _verify,
          ),
        ),
      ),
    );
  }
}

/// The sentence with the phone number in bold; the number sits at a
/// different place in each language, so split around it.
TextSpan _boldPhone(String text, String phone, Color color) {
  final parts = text.split(phone);
  return TextSpan(
    children: [
      for (var i = 0; i < parts.length; i++) ...[
        if (i > 0)
          TextSpan(
            text: phone,
            style: TextStyle(fontWeight: FontWeight.w800, color: color),
          ),
        TextSpan(text: parts[i]),
      ],
    ],
  );
}

/// Six separate boxes over one invisible field, so typing, paste and the
/// iOS one-time-code suggestion all keep working.
class _CodeBoxes extends StatefulWidget {
  const _CodeBoxes({
    required this.controller,
    required this.length,
    required this.enabled,
    required this.hasError,
    required this.onChanged,
  });
  final TextEditingController controller;
  final int length;
  final bool enabled;
  final bool hasError;
  final ValueChanged<String> onChanged;

  @override
  State<_CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<_CodeBoxes> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTokens;
    return SizedBox(
      height: 56,
      child: Stack(
        children: [
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: widget.controller,
            builder: (context, value, _) => Row(
              children: [
                for (var i = 0; i < widget.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          width: 1.5,
                          color: widget.hasError
                              ? tokens.danger
                              : i < value.text.length ||
                                    (_focus.hasFocus && i == value.text.length)
                              ? tokens.accent
                              : tokens.border,
                        ),
                      ),
                      child: Text(
                        i < value.text.length ? value.text[i] : '',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                autofocus: true,
                enabled: widget.enabled,
                keyboardType: TextInputType.number,
                maxLength: widget.length,
                showCursor: false,
                enableInteractiveSelection: false,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: widget.onChanged,
                decoration: const InputDecoration(
                  counterText: '',
                  border: InputBorder.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
