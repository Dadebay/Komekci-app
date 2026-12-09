part of '../../../app/komekci_app.dart';

/// Step 2 of master sign-up. Submitting creates the account on the server
/// (`POST /auth/register`), followed by outgoing SMS verification.
class MasterRegistrationScreen extends StatefulWidget {
  const MasterRegistrationScreen({super.key, required this.phone});

  /// `+993XXXXXXXX`, collected on the previous step.
  final String phone;

  @override
  State<MasterRegistrationScreen> createState() =>
      _MasterRegistrationScreenState();
}

class _MasterRegistrationScreenState extends State<MasterRegistrationScreen> {
  static const _nameIndex = 0;
  static const _nicknameIndex = 1;
  static const _addressIndex = 2;
  static const _aboutIndex = 3;
  static const _instagramIndex = 4;
  static const _tiktokIndex = 5;

  /// Instagram and TikTok are the only optional fields.
  static const _firstOptionalIndex = _instagramIndex;

  final _controllers = List.generate(6, (_) => TextEditingController());
  bool _showErrors = false;
  bool _submitting = false;
  bool _registered = false;
  File? _photo;
  File? _banner;

  /// Server-side complaints, keyed by field index (and `-1` for the banner,
  /// `-2` for the photo).
  final Map<int, String> _serverErrors = {};
  List<String> _nicknameSuggestions = const [];
  String? _formError;
  bool _phoneTaken = false;
  _NicknameState _nicknameState = _NicknameState.idle;
  Timer? _nicknameDebounce;

  @override
  void dispose() {
    _nicknameDebounce?.cancel();
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  String _text(int index) => _controllers[index].text.trim();

  bool _missing(int index) =>
      index < _firstOptionalIndex && _text(index).isEmpty;

  bool get _complete =>
      !List.generate(_controllers.length, _missing).contains(true) &&
      _photo != null &&
      _banner != null;

  String get _nickname =>
      _text(_nicknameIndex).toLowerCase().replaceFirst('@', '');

  /// Format first, then (after a pause in typing) ask the server whether the
  /// nickname is free.
  void _onNicknameChanged() {
    _nicknameDebounce?.cancel();
    final value = _nickname;
    _serverErrors.remove(_nicknameIndex);
    if (value.isEmpty) {
      setState(() {
        _nicknameState = _NicknameState.idle;
        _nicknameSuggestions = const [];
      });
      return;
    }
    if (!nicknamePattern.hasMatch(value)) {
      setState(() {
        _nicknameState = _NicknameState.invalid;
        _nicknameSuggestions = const [];
      });
      return;
    }
    setState(() {
      _nicknameState = _NicknameState.checking;
      _nicknameSuggestions = const [];
    });
    final repository = context.read<AuthRepository>();
    _nicknameDebounce = Timer(const Duration(milliseconds: 500), () async {
      try {
        final check = await repository.nicknameAvailable(value);
        if (!mounted || value != _nickname) return;
        setState(() {
          _nicknameState = check.available
              ? _NicknameState.free
              : _NicknameState.taken;
          _nicknameSuggestions = check.suggestions;
        });
      } catch (_) {
        // Offline or rate limited: the server re-checks on submit.
        if (mounted && value == _nickname) {
          setState(() => _nicknameState = _NicknameState.idle);
        }
      }
    });
  }

  void _clearError(int index) {
    if (_serverErrors.containsKey(index) || _formError != null) {
      setState(() {
        _serverErrors.remove(index);
        if (index == _nicknameIndex) _nicknameSuggestions = const [];
        _formError = null;
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _pickPhoto() async {
    final language = context.read<LanguageProvider>().language;
    final picked = await pickCompressedImage(context, language: language);
    if (picked != null) {
      setState(() {
        _photo = picked;
        _serverErrors.remove(-2);
      });
    }
  }

  Future<void> _pickBanner() async {
    final language = context.read<LanguageProvider>().language;
    final picked = await pickCompressedImage(context, language: language);
    if (picked != null) {
      setState(() {
        _banner = picked;
        _serverErrors.remove(-1);
      });
    }
  }

  Future<void> _continue(
    String Function({
      required String tk,
      required String ru,
      required String en,
    })
    t,
  ) => _continueRegistration(t, update: setState);

  Widget _photoHeader(AppThemeTokens tokens, _Tr t) =>
      _buildPhotoHeader(tokens, t, update: setState);

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    String t({required String tk, required String ru, required String en}) =>
        pickTr(language, tk: tk, ru: ru, en: en);
    final tokens = context.appTokens;

    final nicknameSuffix = switch (_nicknameState) {
      _NicknameState.checking => SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: tokens.textSecondary,
        ),
      ),
      _NicknameState.free => AppIcon(
        Icons.check_circle,
        size: 20,
        color: tokens.success,
      ),
      _NicknameState.taken || _NicknameState.invalid => AppIcon(
        Icons.cancel,
        size: 20,
        color: tokens.danger,
      ),
      _NicknameState.idle => null,
    };
    final nicknameNote = switch (_nicknameState) {
      _NicknameState.free => (
        AppStrings.authNicknameIsAvailable.select(language),
        tokens.success,
      ),
      _NicknameState.taken => (
        AppStrings.authThisNicknameIsTaken.select(language),
        tokens.danger,
      ),
      _NicknameState.invalid => (
        AppStrings.auth320CharactersAZ.select(language),
        tokens.danger,
      ),
      _ => (
        AppStrings.authClientsWillFindYouBy.select(language),
        tokens.textSecondary,
      ),
    };

    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: _MasterSetupHeader(
        title: AppStrings.authMasterProfile.select(language),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _MasterProgressIndicator(step: 2),
              const SizedBox(height: 24),
              Center(
                child: Text(
                  AppStrings.authCreateYourProfile.select(language),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.3,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  AppStrings.authThisIsHowClientsWill.select(language),
                  style: TextStyle(fontSize: 13.5, color: tokens.textSecondary),
                ),
              ),
              const SizedBox(height: 22),
              _photoHeader(tokens, t),
              const SizedBox(height: 26),
              _section(AppStrings.authBasics.select(language)),
              _field(
                tokens,
                t,
                index: _nameIndex,
                label: AppStrings.authYourName.select(language),
                hint: AppStrings.authEnterYourName.select(language),
                icon: Icons.person_outline,
                capitalization: TextCapitalization.words,
                maxLength: 50,
              ),
              _field(
                tokens,
                t,
                index: _nicknameIndex,
                label: AppStrings.authNickname.select(language),
                hint: 'ayna_style',
                icon: Icons.alternate_email,
                suffix: nicknameSuffix,
                maxLength: 21,
                formatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_@]')),
                ],
                onChanged: (_) => _onNicknameChanged(),
              ),
              Transform.translate(
                offset: const Offset(0, -12),
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 6),
                  child: Text(
                    _serverErrors[_nicknameIndex] == null
                        ? nicknameNote.$1
                        : '',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: nicknameNote.$2,
                    ),
                  ),
                ),
              ),
              if (_nicknameSuggestions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _NicknameSuggestionChips(
                    suggestions: _nicknameSuggestions,
                    onPick: (value) => setState(() {
                      _controllers[_nicknameIndex].text = value;
                      _onNicknameChanged();
                    }),
                  ),
                ),
              _field(
                tokens,
                t,
                index: _addressIndex,
                label: AppStrings.authWorkAddress.select(language),
                hint: AppStrings.authCityDistrictStreet.select(language),
                icon: Icons.location_on_outlined,
                maxLength: 255,
              ),
              _field(
                tokens,
                t,
                index: _aboutIndex,
                label: AppStrings.cabinetAboutYou.select(language),
                hint: AppStrings.authAFewWordsAboutYour.select(language),
                icon: Icons.edit_outlined,
                maxLines: 4,
                maxLength: 2000,
                capitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 4),
              _section(AppStrings.cabinetSocialMedia.select(language)),
              _field(
                tokens,
                t,
                index: _instagramIndex,
                label: 'Instagram',
                hint: '@instagram_lakam',
                icon: Icons.camera_alt_outlined,
                required: false,
                keyboardType: TextInputType.url,
              ),
              _field(
                tokens,
                t,
                index: _tiktokIndex,
                label: 'TikTok',
                hint: '@tiktok_lakam',
                icon: Icons.music_note_outlined,
                required: false,
                keyboardType: TextInputType.url,
              ),
              if (_formError != null) ...[
                _FieldError(_formError!),
                const SizedBox(height: 10),
              ],
              if (_phoneTaken) ...[
                PhoneTakenNotice(phone: widget.phone),
                const SizedBox(height: 14),
              ],
              if (_showErrors && !_complete)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    AppStrings.authFillInTheFieldsMarked.select(language),
                    style: TextStyle(fontSize: 12, color: tokens.danger),
                  ),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 14),
          child: MasterActionButton(
            label: _submitting
                ? AppStrings.authSending.select(language)
                : AppStrings.profileSendCode.select(language),
            enabled: !_submitting,
            trailingArrow: true,
            onTap: () => _continue(t),
          ),
        ),
      ),
    );
  }
}
