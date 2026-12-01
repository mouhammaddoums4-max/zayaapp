import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'strings.dart';
import 'strings_en.dart';
import 'strings_fr.dart';

export 'strings.dart';

/// L'anglais n'est proposé que lorsque **tous** les écrans sont traduits (cahier des charges §22.15 : ne jamais
/// présenter une langue comme prise en charge avant que ses écrans essentiels le soient).
const bool englishInterfaceComplete = true;

/// Langues de l'interface. Le pular, le maninka et le soussou sont préparés pour la Guinée ; ils restent
/// « bientôt disponibles » tant que leurs traductions n'ont pas été écrites et relues par des locuteurs.
enum AppLanguage {
  fr(code: 'fr', nativeName: 'Français'),
  en(code: 'en', nativeName: 'English'),
  pular(code: 'fuf', nativeName: 'Pular'),
  maninka(code: 'emk', nativeName: 'Maninkakan'),
  soso(code: 'sus', nativeName: 'Sosoxui');

  const AppLanguage({required this.code, required this.nativeName});

  /// Code de langue (ISO 639), aussi utilisé dans `app_config.active_languages` et `legal_documents.lang`.
  final String code;

  /// Nom de la langue dans la langue elle-même : reconnaissable quelle que soit la langue affichée.
  final String nativeName;

  /// Toutes les chaînes de l'application existent dans cette langue.
  bool get isTranslated => switch (this) {
        AppLanguage.fr => true,
        AppLanguage.en => englishInterfaceComplete,
        _ => false,
      };

  static AppLanguage? fromCode(String? code) {
    for (final l in AppLanguage.values) {
      if (l.code == code) return l;
    }
    return null;
  }
}

/// Langue choisie par le membre, mémorisée sur le téléphone (réglage local, CARTE_ECRANS F14).
/// Indépendante des langues parlées indiquées sur le profil.
class LanguageController extends ChangeNotifier with WidgetsBindingObserver {
  LanguageController({AppLanguage? initial}) : _language = initial ?? _systemLanguage() {
    WidgetsBinding.instance.addObserver(this);
  }

  static const prefsKey = 'zaya_app_language';

  AppLanguage _language;
  bool _followsSystem = true;
  AppLanguage get language => _language;
  bool get followsSystem => _followsSystem;

  ZStrings get strings => stringsFor(_language);

  Locale get locale => Locale(_language == AppLanguage.en ? 'en' : 'fr');

  static ZStrings stringsFor(AppLanguage language) =>
      language == AppLanguage.en && language.isTranslated ? const ZStringsEn() : const ZStringsFr();

  static AppLanguage _systemLanguage([List<Locale>? locales]) {
    final candidates = locales ?? WidgetsBinding.instance.platformDispatcher.locales;
    for (final locale in candidates) {
      final language = AppLanguage.fromCode(locale.languageCode);
      if (language != null && language.isTranslated) return language;
    }
    return AppLanguage.fr;
  }

  /// Reprend la langue mémorisée ; à défaut, celle du téléphone si elle est disponible ; sinon le français.
  Future<void> restore() async {
    AppLanguage? found;
    String? stored;
    try {
      final prefs = await SharedPreferences.getInstance();
      stored = prefs.getString(prefsKey);
      found = AppLanguage.fromCode(stored);
    } catch (_) {
      // Stockage indisponible : on garde la langue par défaut.
    }
    _followsSystem = stored == null || found == null || !found.isTranslated;
    found ??= _systemLanguage();
    if (found.isTranslated && found != _language) {
      _language = found;
      notifyListeners();
    }
  }

  Future<void> select(AppLanguage language) async {
    if (!language.isTranslated) return;
    final changed = language != _language || _followsSystem;
    _followsSystem = false;
    _language = language;
    if (changed) notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, language.code);
    } catch (_) {
      // Le choix reste actif pour cette session.
    }
  }

  Future<void> followSystem() async {
    final next = _systemLanguage();
    final changed = !_followsSystem || next != _language;
    _followsSystem = true;
    _language = next;
    if (changed) notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(prefsKey);
    } catch (_) {
      // Le suivi reste actif pour cette session.
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (!_followsSystem || locales == null || locales.isEmpty) return;
    final next = _systemLanguage(locales);
    if (next == _language) return;
    _language = next;
    notifyListeners();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// Rend la langue accessible à tous les écrans : `ZStrings.of(context)`, `LanguageScope.of(context)`.
class LanguageScope extends InheritedNotifier<LanguageController> {
  const LanguageScope({super.key, required LanguageController controller, required super.child})
      : super(notifier: controller);

  static LanguageController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LanguageScope>()?.notifier;

  static LanguageController of(BuildContext context) => maybeOf(context)!;
}

/// Raccourci : `context.s.settingsTitle`.
extension ZStringsContext on BuildContext {
  ZStrings get s => LanguageScope.maybeOf(this)?.strings ?? const ZStringsFr();
}
