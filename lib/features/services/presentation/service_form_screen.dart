part of '../../../app/komekci_app.dart';

class ServiceFormScreen extends StatefulWidget {
  const ServiceFormScreen({super.key, this.service});

  /// Null when adding, populated when editing an existing service.
  final SalonService? service;

  @override
  State<ServiceFormScreen> createState() => _ServiceFormScreenState();
}

class _ServiceFormScreenState extends State<ServiceFormScreen> {
  /// Backend limits (`POST /me/services`).
  static const _nameMax = 60;
  static const _descriptionMax = 300;
  static const _priceMax = 999999;
  static const _minMinutes = 5;
  static const _maxMinutes = 480;

  late final _nameController = TextEditingController(
    text: widget.service?.name ?? '',
  );
  late final _descriptionController = TextEditingController(
    text: widget.service?.description ?? '',
  );
  late final _priceController = TextEditingController(
    text: widget.service?.price.toString() ?? '',
  );
  late int? _minutes = widget.service?.minutes;

  /// A duration that is not one of the quick-pick chips is typed in.
  late bool _customDuration =
      widget.service != null &&
      !_serviceDurations.contains(widget.service!.minutes);
  late final _customController = TextEditingController(
    text: _customDuration ? '${widget.service!.minutes}' : '',
  );
  File? _photo;
  final _photoKey = GlobalKey();
  final _nameKey = GlobalKey();
  final _priceKey = GlobalKey();
  final _durationKey = GlobalKey();
  bool _showErrors = false;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.service != null;
  bool get _hasImage =>
      _photo != null || (widget.service?.imagePath.isNotEmpty ?? false);
  bool get _nameOk => _nameController.text.trim().length >= 2;
  bool get _priceOk {
    final price = int.tryParse(_priceController.text.trim()) ?? 0;
    return price > 0 && price <= _priceMax;
  }

  bool get _durationOk =>
      _minutes != null && _minutes! >= _minMinutes && _minutes! <= _maxMinutes;
  bool get _complete => _hasImage && _nameOk && _priceOk && _durationOk;

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _customController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_complete) {
      setState(() => _showErrors = true);
      // Bring the first invalid field into view; the save bar is pinned, so
      // the user would otherwise never see which field is wrong.
      final target = !_hasImage
          ? _photoKey
          : !_nameOk
          ? _nameKey
          : !_priceOk
          ? _priceKey
          : _durationKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = target.currentContext;
        if (ctx == null) return;
        Scrollable.ensureVisible(
          ctx,
          alignment: .15,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final provider = context.read<ServiceProvider>();
    final language = context.read<LanguageProvider>().language;
    final navigator = Navigator.of(context);
    final service = SalonService(
      id: widget.service?.id ?? '0',
      name: _nameController.text.trim(),
      description: _descriptionController.text.trim(),
      price: int.parse(_priceController.text.trim()),
      minutes: _minutes!,
      imagePath: widget.service?.imagePath ?? '',
      active: widget.service?.active ?? true,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_isEditing) {
        await provider.update(service, photoPath: _photo?.path);
      } else {
        await provider.add(
          name: service.name,
          description: service.description,
          price: service.price,
          minutes: service.minutes,
          photoPath: _photo!.path,
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = apiErrorMessage(error, language);
      });
      return;
    }
    navigator.pop();
  }

  void _pickPreset(int minutes) => setState(() {
    _customDuration = false;
    _minutes = minutes;
  });

  void _chooseCustom() => setState(() {
    _customDuration = true;
    _minutes = int.tryParse(_customController.text.trim());
  });

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>().language;
    final tokens = context.appTokens;
    final currency = context.watch<AppSettingsProvider>().currencyLabel(
      language,
    );
    final required = AppStrings.servicesThisFieldIsRequired.select(language);

    String? nameError() {
      if (!_showErrors || _nameOk) return null;
      return _nameController.text.trim().isEmpty
          ? required
          : AppStrings.servicesAtLeast2Characters.select(language);
    }

    String? durationError() {
      if (!_showErrors || _durationOk) return null;
      return _minutes == null
          ? AppStrings.servicesChooseADuration.select(language)
          : AppStrings.servicesBetweenAndMinutes(
              _minMinutes,
              _maxMinutes,
            ).select(language);
    }

    return Scaffold(
      backgroundColor: tokens.surface,
      appBar: CabinetAppBar(
        title: _isEditing
            ? AppStrings.servicesEditService.select(language)
            : AppStrings.servicesNewService.select(language),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                children: [
                  _ServicePhotoBox(
                    key: _photoKey,
                    file: _photo,
                    existing: widget.service,
                    invalid: _showErrors && !_hasImage,
                    title: AppStrings.servicesServicePhoto.select(language),
                    hint: AppStrings.servicesJpgOrPngThePhoto.select(language),
                    changeLabel: AppStrings.servicesChangePhoto.select(
                      language,
                    ),
                    errorText: required,
                    onPicked: (file) => setState(() => _photo = file),
                  ),
                  const SizedBox(height: 14),
                  _ProfileSection(
                    icon: Icons.content_cut,
                    title: AppStrings.servicesAboutTheService.select(language),
                    backgroundColor: tokens.surface,
                    children: [
                      _ProfileField(
                        key: _nameKey,
                        controller: _nameController,
                        label: AppStrings.servicesServiceName.select(language),
                        icon: Icons.content_cut,
                        hint: AppStrings.servicesExampleHaircut.select(
                          language,
                        ),
                        errorText: nameError(),
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          LengthLimitingTextInputFormatter(_nameMax),
                        ],
                        onChanged: (_) => setState(() {}),
                      ),
                      _ProfileField(
                        controller: _descriptionController,
                        label: AppStrings.servicesDescriptionOptional.select(
                          language,
                        ),
                        icon: Icons.sticky_note_2_outlined,
                        hint: AppStrings.servicesBrieflyDescribeTheService
                            .select(language),
                        maxLines: 4,
                        minLines: 3,
                        keyboardType: TextInputType.multiline,
                        maxLength: _descriptionMax,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _ProfileSection(
                    icon: Icons.payments_outlined,
                    title: AppStrings.servicesPriceTime.select(language),
                    backgroundColor: tokens.surface,
                    children: [
                      _ProfileField(
                        key: _priceKey,
                        controller: _priceController,
                        label: AppStrings.servicesPrice.select(language),
                        icon: Icons.payments_outlined,
                        hint: AppStrings.servicesExample80.select(language),
                        errorText: _showErrors && !_priceOk ? required : null,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        statusIcon: Text(
                          currency,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: tokens.textSecondary,
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      _DurationPicker(
                        key: _durationKey,
                        label: AppStrings.servicesDurationMin.select(language),
                        otherLabel: AppStrings.servicesOther.select(language),
                        customFieldLabel: AppStrings.servicesCustomDurationMin
                            .select(language),
                        customHint: '$_minMinutes–$_maxMinutes',
                        selected: _customDuration ? null : _minutes,
                        custom: _customDuration,
                        customController: _customController,
                        errorText: durationError(),
                        onPreset: _pickPreset,
                        onCustom: _chooseCustom,
                        onCustomChanged: (value) => setState(
                          () => _minutes = int.tryParse(value.trim()),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _ServiceSaveBar(
              error: _error,
              saving: _saving,
              label: _saving
                  ? AppStrings.servicesSaving.select(language)
                  : _isEditing
                  ? AppStrings.servicesSave.select(language)
                  : AppStrings.servicesAddService.select(language),
              onSave: _save,
            ),
          ],
        ),
      ),
    );
  }
}

/// Large tappable photo area: shows the picked file, else the service's
/// current picture, else an empty prompt. A red outline marks a missing photo
/// once the form has been submitted.
