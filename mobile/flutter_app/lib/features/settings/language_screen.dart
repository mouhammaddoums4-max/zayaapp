import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'settings_widgets.dart';
import 'support_screens.dart';

/// Langue de l'interface (CARTE_ECRANS F14, cahier des charges §22.15).
/// L’interface est disponible en français et en anglais, avec suivi du téléphone par défaut.
class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key});

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final controller = LanguageScope.of(context);
    final current = controller.language;

    return Scaffold(
      appBar: AppBar(title: Text(s.languageTitle)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 28 + MediaQuery.paddingOf(context).bottom),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text(s.languageIntro, style: Theme.of(context).textTheme.bodyLarge),
          ),
          SettingsGroup(
            children: [
              SettingsTile(
                icon: controller.followsSystem ? Icons.phone_android_rounded : Icons.phone_android_outlined,
                title: s.languageFollowPhone,
                subtitle: s.languagePhoneCurrent(s.languageName(controller.systemLanguage)),
                enabled: true,
                trailing: controller.followsSystem
                    ? const Icon(Icons.check, color: ZColors.primary)
                    : const Icon(Icons.radio_button_unchecked_rounded),
                onTap: () async {
                  await controller.followSystem();
                  if (context.mounted) {
                    showZayaSnack(context, LanguageController.stringsFor(controller.language).languageChanged);
                  }
                },
              ),
              for (final l in AppLanguage.values)
                _LanguageTile(
                  language: l,
                  localName: s.languageName(l),
                  selected: l == current,
                  onTap: () async {
                    await controller.select(l);
                    if (context.mounted) showZayaSnack(context, LanguageController.stringsFor(l).languageChanged);
                  },
                ),
            ],
          ),
          const SizedBox(height: 22),
          Text(s.languageReportTitle, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.flag_outlined, size: 20),
            label: Text(s.languageReportButton),
            onPressed: () =>
                Navigator.of(context).push(zRoute<void>(const SupportRequestScreen(initialCategory: 'translation'))),
          ),
        ],
      ),
    );
  }
}

class _LanguageTile extends StatelessWidget {
  const _LanguageTile({required this.language, required this.localName, required this.selected, required this.onTap});

  final AppLanguage language;
  final String localName;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sameName = localName == language.nativeName;
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: SettingsTile(
        icon: selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        title: language.nativeName,
        subtitle: sameName ? null : localName,
        enabled: true,
        trailing: selected ? const Icon(Icons.check, color: ZColors.primary) : const SizedBox.shrink(),
        onTap: selected ? null : onTap,
      ),
    );
  }
}
