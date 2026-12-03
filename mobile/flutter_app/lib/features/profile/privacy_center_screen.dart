import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';

/// Centre de confidentialité et de sécurité : visibilité, discrétion, blocages et données personnelles.
/// Toutes ces protections sont gratuites.
class PrivacyCenterScreen extends StatefulWidget {
  const PrivacyCenterScreen({super.key});

  @override
  State<PrivacyCenterScreen> createState() => _PrivacyCenterScreenState();
}

class _PrivacyCenterScreenState extends State<PrivacyCenterScreen> {
  bool _busy = false;
  late Future<bool> _birthdaySharing;

  @override
  void initState() {
    super.initState();
    _birthdaySharing = Session.read(context).repo.birthdaySharingEnabled();
  }

  /// E-mail facultatif (0121) ; `null` tant qu'il n'est pas lu ou qu'il n'y en a pas.
  String? _email;

  @override
  void initState() {
    super.initState();
    _loadEmail();
  }

  Future<void> _loadEmail() async {
    try {
      final email = await Session.read(context).repo.myContactEmail();
      if (mounted) setState(() => _email = email);
    } catch (_) {
      // Serveur sans la migration 0121 : la ligne reste « aucune adresse ».
    }
  }

  Future<void> _editEmail() async {
    final s = context.s;
    final repo = Session.read(context).repo;
    final controller = TextEditingController(text: _email ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) {
          final typed = controller.text.trim();
          final valid = typed.isEmpty || isPlausibleEmail(typed);
          return AlertDialog(
            title: Text(s.emailSettingsTitle),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.emailSettingsHint, style: Theme.of(dialogContext).textTheme.bodyMedium),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                enableSuggestions: false,
                maxLength: 254,
                decoration: InputDecoration(
                  labelText: s.emailFieldLabel,
                  counterText: '',
                  errorText: valid ? null : s.emailInvalid,
                ),
                onChanged: (_) => setDialog(() {}),
              ),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(s.cancel)),
              TextButton(
                onPressed: valid ? () => Navigator.of(dialogContext).pop(typed) : null,
                child: Text(s.emailSave),
              ),
            ],
          );
        },
      ),
    );
    // Le contrôleur n'est pas libéré ici : la fenêtre l'utilise encore pendant son animation de fermeture.
    if (value == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final saved = await repo.setMyEmail(value);
      if (!mounted) return;
      setState(() => _email = saved);
      showZayaSnack(context, saved == null ? s.emailRemoved : s.emailSaved);
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Écrit les données dans un fichier JSON et ouvre le partage du téléphone (enregistrer, envoyer par e-mail…).
  Future<void> _shareDataFile(String data) async {
    final s = context.s;
    try {
      final directory = await getTemporaryDirectory();
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final file = File('${directory.path}/zaya_mes_donnees_$day.json');
      await file.writeAsString(data, flush: true);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: s.dataFileSubject,
      ));
    } catch (_) {
      if (mounted) showZayaSnack(context, s.dataFileError, error: true);
    }
  }

  /// Exécute une action, recharge le profil et affiche le résultat. Retourne `true` en cas de succès.
  Future<bool> _run(Future<void> Function() action, {String? done}) async {
    final session = Session.read(context);
    setState(() => _busy = true);
    var success = false;
    try {
      await action();
      await session.refresh();
      success = true;
      if (mounted && done != null) showZayaSnack(context, done);
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return success;
  }

  Future<void> _setStatus(String status) async {
    final session = Session.read(context);
    if (session.me?.status == status) return;
    final ok = await _run(() => session.repo.setProfileStatus(status));
    if (ok) session.feed.load();
  }

  Future<void> _setBirthdaySharing(bool enabled) async {
    final before = await _birthdaySharing;
    if (!mounted || before == enabled) return;
    setState(() {
      _busy = true;
      _birthdaySharing = Future.value(enabled);
    });
    try {
      await Session.read(context).repo.setBirthdaySharingEnabled(enabled);
    } catch (error) {
      if (mounted) {
        setState(() => _birthdaySharing = Future.value(before));
        showZayaSnack(context, friendlyError(error), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    final repo = Session.read(context).repo;
    setState(() => _busy = true);
    String? json;
    try {
      json = await repo.exportMyData();
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final data = json;
    if (data == null) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Vos données personnelles'),
        content: SizedBox(
          width: double.maxFinite,
          height: 320,
          child: SingleChildScrollView(
            child: SelectableText(data, style: const TextStyle(fontSize: 12, height: 1.35)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(context.s.close)),
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: data));
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              if (mounted) showZayaSnack(context, context.s.dataCopied);
            },
            child: Text(context.s.dataCopy),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.download_outlined, size: 18),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _shareDataFile(data);
            },
            label: Text(context.s.dataDownloadFile),
          ),
        ],
      ),
    );
  }

  Future<void> _requestDeletion() async {
    final session = Session.read(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer mon compte ?'),
        content: const Text(
          'Votre profil sera immédiatement retiré de la découverte.\n\n'
          'Votre compte et vos données seront ensuite supprimés définitivement à l’issue d’un délai de rétractation, '
          'pendant lequel vous pouvez annuler. La date vous sera indiquée après votre demande.\n\n'
          'Certaines informations peuvent être conservées plus longtemps lorsque la loi ou la sécurité des membres l’exige.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Annuler')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: ZColors.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Demander la suppression'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final done = await _run(() async {
      await session.repo.requestAccountDeletion();
    }, done: 'Demande de suppression enregistrée.');
    if (done) session.feed.load();
  }

  Future<void> _cancelDeletion() async {
    final session = Session.read(context);
    final done = await _run(() => session.repo.cancelAccountDeletion(),
        done: 'Suppression annulée. Votre profil est de nouveau proposé.');
    if (done) session.feed.load();
  }

  @override
  Widget build(BuildContext context) {
    final session = Session.of(context);
    final me = session.me;
    if (me == null) return const SizedBox.shrink();
    final deletion = me.deletionScheduledFor;

    return Scaffold(
      appBar: AppBar(title: const Text('Confidentialité et sécurité')),
      body: SafeArea(
        child: AbsorbPointer(
          absorbing: _busy,
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
            if (_busy) const LinearProgressIndicator(minHeight: 3, color: ZColors.primary),
            const SectionTitle('Visibilité du profil'),
            if (deletion != null)
              InfoBanner(
                tone: BannerTone.danger,
                icon: Icons.delete_outline,
                text: 'Suppression du compte prévue le ${formatDate(deletion)}. '
                    'D’ici là, votre profil n’est plus proposé et vous pouvez annuler votre demande.',
                action: TextButton(
                  style: TextButton.styleFrom(
                      padding: EdgeInsets.zero, minimumSize: const Size(0, 34), foregroundColor: ZColors.danger),
                  onPressed: _cancelDeletion,
                  child: const Text('Annuler la suppression', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              )
            else ...[
              ChoiceTile(
                icon: Icons.visibility_outlined,
                label: 'Visible',
                subtitle: 'Votre profil est proposé dans la découverte.',
                selected: me.status == 'active',
                onTap: () => _setStatus('active'),
              ),
              ChoiceTile(
                icon: Icons.pause_circle_outline,
                label: 'En pause',
                subtitle: 'Vous n’êtes plus proposé. Vos matchs voient toujours votre profil.',
                selected: me.status == 'paused',
                onTap: () => _setStatus('paused'),
              ),
              ChoiceTile(
                icon: Icons.visibility_off_outlined,
                label: 'Masqué',
                subtitle: 'Votre profil est invisible pour tous. Vos conversations sont conservées.',
                selected: me.status == 'hidden',
                onTap: () => _setStatus('hidden'),
              ),
            ],
            const SizedBox(height: 10),
            const SectionTitle('Discrétion'),
            _Group(children: [
              _PrivacySwitchTile(
                value: me.incognito,
                title: 'Mode incognito',
                subtitle: 'Votre profil n’est montré qu’aux personnes que vous avez aimées.',
                onChanged: (v) => _run(() => session.repo.updatePrivacy(incognito: v)),
              ),
              const Divider(indent: 16),
              _PrivacySwitchTile(
                value: me.discreetBrowsing,
                title: 'Navigation discrète',
                subtitle: 'Vous n’apparaissez pas dans la liste des visiteurs des profils consultés.',
                onChanged: (v) => _run(() => session.repo.updatePrivacy(discreetBrowsing: v)),
              ),
              const Divider(indent: 16),
              _PrivacySwitchTile(
                value: me.showOnline,
                title: 'Afficher mon activité',
                subtitle: 'Indiquer aux autres membres quand vous êtes en ligne.',
                onChanged: (v) => _run(() => session.repo.updatePrivacy(showOnline: v)),
              ),
              const Divider(indent: 16),
              FutureBuilder<bool>(
                future: _birthdaySharing,
                builder: (context, snapshot) {
                  if (snapshot.hasData) {
                    return _PrivacySwitchTile(
                      value: snapshot.data!,
                      title: context.s.birthdayShareTitle,
                      subtitle: context.s.birthdayShareDescription,
                      onChanged: _setBirthdaySharing,
                    );
                  }
                  if (snapshot.hasError) {
                    return ListTile(
                      title: Text(context.s.birthdayShareTitle),
                      subtitle: Text(friendlyError(snapshot.error!)),
                      trailing: IconButton(
                        tooltip: context.s.retry,
                        onPressed: () => setState(
                          () => _birthdaySharing = Session.read(context).repo.birthdaySharingEnabled(),
                        ),
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    );
                  }
                  return ListTile(
                    title: Text(context.s.birthdayShareTitle),
                    trailing: const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                },
              ),
            ]),
            const SizedBox(height: 10),
            const SectionTitle('Sécurité'),
            _Group(children: [
              ListTile(
                leading: const Icon(Icons.block, color: ZColors.primaryDark),
                title: const Text('Personnes bloquées'),
                subtitle: const Text('Consulter la liste et débloquer'),
                trailing: const Icon(Icons.chevron_right, color: ZColors.muted),
                onTap: () => Navigator.of(context).push(zRoute<void>(const BlockedUsersScreen())),
              ),
            ]),
            const SizedBox(height: 10),
            const SectionTitle('Mes données'),
            _Group(children: [
              ListTile(
                leading: const Icon(Icons.alternate_email, color: ZColors.primaryDark),
                title: Text(context.s.emailSettingsTitle),
                subtitle: Text(_email ?? context.s.emailSettingsNone),
                trailing: const Icon(Icons.chevron_right, color: ZColors.muted),
                onTap: _editEmail,
              ),
              const Divider(indent: 16),
              ListTile(
                leading: const Icon(Icons.download_outlined, color: ZColors.primaryDark),
                title: const Text('Télécharger mes données'),
                subtitle: const Text('Obtenir une copie de vos informations'),
                onTap: _export,
              ),
              if (deletion == null) ...[
                const Divider(indent: 16),
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: ZColors.danger),
                  title: const Text('Supprimer mon compte', style: TextStyle(color: ZColors.danger)),
                  subtitle: const Text('Suppression définitive après un délai de rétractation'),
                  onTap: _requestDeletion,
                ),
              ],
            ]),
            const SizedBox(height: 16),
            Text(
              'Bloquer, signaler, masquer son profil, exporter et supprimer ses données sont gratuits pour tous les membres.',
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
        color: ZColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: ZColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      );
}

class _PrivacySwitchTile extends StatelessWidget {
  const _PrivacySwitchTile({required this.value, required this.title, required this.subtitle, required this.onChanged});
  final bool value;
  final String title;
  final String subtitle;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
        minVerticalPadding: 12,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle)),
        trailing: SizedBox(
          width: 62,
          child: Switch.adaptive(
            value: value,
            onChanged: onChanged,
            activeTrackColor: ZColors.primary,
            inactiveTrackColor: const ZColor(0xFFD8D4D8),
            thumbColor: const WidgetStatePropertyAll(Colors.white),
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          ),
        ),
        onTap: () => onChanged(!value),
      );
}

/// Liste des personnes bloquées, avec déblocage.
class BlockedUsersScreen extends StatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  late Future<List<BlockedUser>> _future = Session.read(context).repo.blockedUsers();

  Future<void> _unblock(BlockedUser user) async {
    final session = Session.read(context);
    try {
      await session.repo.unblock(user.userId);
      if (!mounted) return;
      showZayaSnack(context, '${user.displayName} est débloqué(e).');
      setState(() {
        _future = session.repo.blockedUsers();
      });
      session.feed.load();
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Personnes bloquées')),
      body: FutureBuilder<List<BlockedUser>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final users = snapshot.data;
          if (snapshot.hasError || users == null) {
            return const EmptyState(
              icon: Icons.wifi_off,
              title: 'Connexion interrompue',
              message: 'La liste ne peut pas être chargée pour le moment.',
            );
          }
          if (users.isEmpty) {
            return const EmptyState(
              icon: Icons.block,
              title: 'Aucune personne bloquée',
              message: 'Les personnes que vous bloquez ne peuvent plus voir votre profil ni vous écrire.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: users.length,
            separatorBuilder: (_, __) => const Divider(indent: 76),
            itemBuilder: (context, i) => ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              leading: ProfileAvatar(name: users[i].displayName, size: 46),
              title: Text(users[i].displayName),
              trailing: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: () => _unblock(users[i]),
                child: const Text('Débloquer'),
              ),
            ),
          );
        },
      ),
    );
  }
}
