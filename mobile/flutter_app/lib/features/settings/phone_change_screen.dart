import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

/// Changement de téléphone en deux preuves successives : code sur l'ancien, puis code sur le nouveau numéro.
class PhoneChangeScreen extends StatefulWidget {
  const PhoneChangeScreen({super.key, required this.currentPhone});
  final String currentPhone;

  @override
  State<PhoneChangeScreen> createState() => _PhoneChangeScreenState();
}

class _PhoneChangeScreenState extends State<PhoneChangeScreen> {
  final _oldPhone = TextEditingController();
  final _newPhone = TextEditingController();
  final _oldCode = TextEditingController();
  final _newCode = TextEditingController();
  int _step = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _oldPhone.text = widget.currentPhone;
  }

  @override
  void dispose() {
    _oldPhone.dispose();
    _newPhone.dispose();
    _oldCode.dispose();
    _newCode.dispose();
    super.dispose();
  }

  String _digits(String value) => value.replaceAll(RegExp(r'\D'), '');

  Future<void> _sendOldCode() async {
    final oldPhone = _oldPhone.text.trim();
    final newPhone = _newPhone.text.trim();
    if (_digits(oldPhone) != _digits(widget.currentPhone)) {
      setState(() => _error = context.s.settingsPhoneOldMismatch);
      return;
    }
    if (_digits(newPhone).length < 8 || _digits(newPhone).length > 15 || _digits(newPhone) == _digits(oldPhone)) {
      setState(() => _error = context.s.settingsPhoneInvalidNew);
      return;
    }
    await _run(() async {
      await Session.read(context).repo.requestOtp(oldPhone);
      if (mounted) setState(() => _step = 1);
    });
  }

  Future<void> _verifyOldCode() async {
    await _run(() async {
      final repo = Session.read(context).repo;
      await repo.verifyOtp(_oldPhone.text.trim(), _oldCode.text.trim());
      await repo.beginPhoneChange(_newPhone.text.trim());
      if (mounted) setState(() => _step = 2);
    });
  }

  Future<void> _verifyNewCode() async {
    await _run(() async {
      final session = Session.read(context);
      await session.repo.verifyPhoneChange(_newPhone.text.trim(), _newCode.text.trim());
      await session.refresh();
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = switch (_step) {
      0 => [
          TextField(
            controller: _oldPhone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: context.s.settingsPhoneOld, prefixIcon: const Icon(Icons.phone_outlined)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newPhone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: context.s.settingsPhoneNew, prefixIcon: const Icon(Icons.add_call)),
          ),
        ],
      1 => [
          Text(context.s.settingsPhoneOldCodeSent(widget.currentPhone), style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 12),
          TextField(
            controller: _oldCode,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(labelText: context.s.settingsPhoneOldCode),
          ),
        ],
      _ => [
          Text(context.s.settingsPhoneNewCodeSent(_newPhone.text.trim()),
              style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 12),
          TextField(
            controller: _newCode,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(labelText: context.s.settingsPhoneNewCode),
          ),
        ],
    };
    final action = switch (_step) {
      0 => _sendOldCode,
      1 => _verifyOldCode,
      _ => _verifyNewCode,
    };
    final label = switch (_step) {
      0 => context.s.settingsPhoneSendOldCode,
      1 => context.s.settingsPhoneConfirmOld,
      _ => context.s.settingsPhoneConfirmNew,
    };
    return Scaffold(
      appBar: AppBar(title: Text(context.s.settingsChangePhone)),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Icon(Icons.shield_outlined, color: ZColors.primary, size: 44),
        const SizedBox(height: 12),
        Text(context.s.settingsPhoneVerificationTitle, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(context.s.settingsPhoneVerificationBody),
        const SizedBox(height: 24),
        ...fields,
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: ZColors.danger)),
        ],
        const SizedBox(height: 20),
        GradientButton(label: label, icon: Icons.verified_user_outlined, busy: _busy, onPressed: action),
      ]),
    );
  }
}
