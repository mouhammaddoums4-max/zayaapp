import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class MarriageIntentionsScreen extends StatefulWidget {
  const MarriageIntentionsScreen({super.key});

  @override
  State<MarriageIntentionsScreen> createState() => _MarriageIntentionsScreenState();
}

class _MarriageIntentionsScreenState extends State<MarriageIntentionsScreen> {
  static const _knowOptions = ['1_2_months', '3_4_months', '4_12_months', '1_2_years'];
  static const _familyOptions = ['immediately', 'together', 'later'];
  static const _planOptions = [
    '1_2_months',
    '3_4_months',
    '4_12_months',
    '1_2_years',
    '3_4_years',
    'over_4_years',
    'together',
  ];

  final _note = TextEditingController();
  String? _know;
  String? _family;
  String? _plan;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final me = Session.read(context).me;
    _know = me?.marriageGetToKnowTiming;
    _family = me?.marriageFamilyInvolvement;
    _plan = me?.marriagePlanTiming;
    _note.text = me?.marriageIntentionNote ?? '';
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save({bool clear = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    final session = Session.read(context);
    final navigator = Navigator.of(context);
    try {
      await session.repo.updateMarriageIntent(
        getToKnowTiming: clear ? null : _know,
        familyInvolvement: clear ? null : _family,
        planTiming: clear ? null : _plan,
        note: clear ? null : _note.text,
      );
      if (!mounted) return;
      navigator.pop();
      unawaited(session.refresh().catchError((Object _) {}));
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showZayaSnack(context, friendlyError(error), error: true);
      }
    }
  }

  Widget _choices(String group, List<String> options, String? selected, ValueChanged<String> onSelect) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final option in options)
        ChoiceChip(
          label: Text(context.s.marriageIntentOption(group, option)),
          selected: selected == option,
          selectedColor: ZColors.ink,
          labelStyle: TextStyle(color: selected == option ? Colors.white : ZColors.ink),
          onSelected: (_) => setState(() => onSelect(option)),
        ),
    ],
  );

  Widget _section(String title, Widget choices) => Padding(
    padding: const EdgeInsets.only(bottom: 25),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        choices,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      appBar: AppBar(title: Text(s.marriageIntentTitle)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  Text(s.marriageIntentDescription, style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 28),
                  _section(s.marriageIntentGetToKnow, _choices('know', _knowOptions, _know, (value) => _know = value)),
                  _section(
                    s.marriageIntentFamily,
                    _choices('family', _familyOptions, _family, (value) => _family = value),
                  ),
                  _section(s.marriageIntentPlan, _choices('plan', _planOptions, _plan, (value) => _plan = value)),
                  Text(s.marriageIntentAbout, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _note,
                    maxLength: 500,
                    minLines: 3,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: s.marriageIntentDescription,
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _saving ? null : () => _save(clear: true),
                    icon: const Icon(Icons.restart_alt_rounded),
                    label: Text(s.marriageIntentClear),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: GradientButton(label: s.marriageIntentSave, busy: _saving, onPressed: _save),
            ),
          ],
        ),
      ),
    );
  }
}
