import '../../../core/localization/app_strings.dart';
import 'package:flutter/foundation.dart';

import '../../../core/localization/language_provider.dart';
import '../../../core/theme/app_theme_tokens.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../data/models/app_settings.dart';
import '../../../data/repositories/settings_repository.dart';

/// Holds the backend's public settings. Starts on [AppSettings.fallback] so
/// screens always have values; [load] swaps in the server's once they arrive.
class AppSettingsProvider extends ChangeNotifier {
  AppSettingsProvider({SettingsRepository? repository})
    : _repository = repository ?? SettingsRepository();

  final SettingsRepository _repository;

  AppSettings _settings = AppSettings.fallback;
  bool _loaded = false;

  /// True once the API answered at least once this session.
  bool get loaded => _loaded;

  bool _paymentsHidden = false;

  /// `simple_payment: true` on the server: no payment, balance or
  /// subscription UI anywhere. Shown until the server says otherwise.
  bool get paymentsHidden => _paymentsHidden;

  double get subscriptionPrice => _settings.subscriptionPrice;

  /// Whole-currency monthly fee, for the top-up/coverage maths.
  int get monthlyFee => _settings.subscriptionPrice.round();
  String get currency => _settings.currency;
  String get supportContact => _settings.supportContact;
  List<AppLanguage> get locales => _settings.locales;
  List<KomekciTheme> get themes => _settings.themes;
  AppThemeTokens themeTokensFor(KomekciTheme theme) {
    final bundled = tokensFor(theme);
    // Keep the existing Ivory look, including its server-provided gold detail.
    if (theme == KomekciTheme.ivory) {
      final tokens = _settings.themeColors[theme]?.applyTo(bundled) ?? bundled;
      return tokens.copyWith(
        surface: goldTokens.surface,
        surfaceElevated: goldTokens.surface,
        border: goldTokens.border,
      );
    }
    // Public settings still contain the old Onyx/Champagne/Rose palettes.
    // These named choices have fixed app palettes until the server catches up.
    if (theme == KomekciTheme.onyx ||
        theme == KomekciTheme.champagne ||
        theme == KomekciTheme.rose) {
      return bundled;
    }
    final tokens = _settings.themeColors[theme]?.applyTo(bundled) ?? bundled;
    // Legacy red-theme cards and inputs stay white.
    return themeStyleFor(theme) == KomekciThemeStyle.red
        ? tokens.copyWith(surfaceElevated: tokens.surface)
        : tokens;
  }

  AppContact get contact => _settings.contact;
  AppAbout get about => _settings.about;
  int _loadGeneration = 0;

  /// Currency as written in UI copy: Turkmen manat is spelled out in Turkmen
  /// and Russian, anything else shows the ISO code the API sent.
  String currencyLabel(AppLanguage language) {
    if (currency.toUpperCase() == 'TMT') {
      return AppStrings.appTmt.select(language);
    }
    return currency;
  }

  /// Never throws: on failure the current (fallback) settings stay in place.
  Future<void> load({AppLanguage locale = AppLanguage.tk}) async {
    final generation = ++_loadGeneration;
    final simplePayment = loadSimplePayment();
    try {
      final settings = await _repository.fetchPublic(locale: locale.name);
      if (generation != _loadGeneration) return;
      _settings = settings;
      _loaded = true;
      notifyListeners();
    } catch (error) {
      debugPrint('Public settings request failed: $error');
      final cached = await _repository.cached();
      if (cached != null && generation == _loadGeneration) {
        _settings = cached;
        notifyListeners();
      }
    }
    await simplePayment;
  }

  /// Never throws: on failure the last value the server sent stays in place.
  Future<void> loadSimplePayment() async {
    bool? hidden;
    try {
      hidden = await _repository.fetchSimplePayment();
    } catch (error) {
      debugPrint('Simple payment request failed: $error');
      hidden = await _repository.cachedSimplePayment();
    }
    if (hidden == null || hidden == _paymentsHidden) return;
    _paymentsHidden = hidden;
    notifyListeners();
  }
}
