import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import 'live_selfie_capture_screen.dart';

/// Présence caméra locale, puis modération séparée des photos publiques du profil.
class VerificationScreen extends StatefulWidget {
  const VerificationScreen({super.key, this.requiredAtSignup = false});

  final bool requiredAtSignup;

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  static const _minPhotos = 3;
  final _picker = ImagePicker();
  bool _busy = false;
  bool _consent = false;
  bool _allowExit = false;

  Future<void> _addPhoto() async {
    final session = Session.read(context);
    try {
      // Compression côté appareil : limite la consommation de données à l'envoi.
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      if (file == null || !mounted) return;
      setState(() => _busy = true);
      await session.repo.addPhoto(await file.readAsBytes());
      await session.refresh();
      if (mounted) showZayaSnack(context, 'Photo ajoutée. Elle sera examinée par la modération.');
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmPresence() async {
    final session = Session.read(context);
    try {
      final passed = await Navigator.of(
        context,
      ).push<bool>(MaterialPageRoute(builder: (_) => const LiveSelfieCaptureScreen()));
      if (passed != true || !mounted) return;
      setState(() => _busy = true);
      final status = await session.repo.completePresenceCheck();
      if (!mounted) return;
      try {
        await session.refresh();
      } catch (_) {
        // Un rafraîchissement raté ne signifie pas que le contrôle n'a pas été confirmé.
      }
      if (!mounted) return;
      if ((status == 'presence_confirmed' || status == 'approved') && widget.requiredAtSignup) {
        setState(() => _allowExit = true);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) Navigator.of(context).pop();
        return;
      }
      showZayaSnack(context, switch (status) {
        'not_enough_photos' => 'Ajoutez d’abord $_minPhotos photos de profil.',
        'presence_confirmed' =>
          'Présence confirmée. Vous pouvez parcourir ZAYA en lecture seule pendant la revue des photos.',
        'approved' => 'Vérification complète : vos photos approuvées peuvent être publiées.',
        _ => 'Le contrôle de présence n’a pas été terminé. Reprenez le test caméra.',
      }, error: status == 'not_enough_photos');
    } catch (e) {
      if (mounted) showZayaSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.of(context).me;
    if (me == null) return const SizedBox.shrink();
    final photosDone = me.photoCount >= _minPhotos;
    final canRequest = photosDone && me.presenceCheckedAt == null;

    return PopScope(
      canPop: !widget.requiredAtSignup || _allowExit,
      child: Scaffold(
        appBar: AppBar(automaticallyImplyLeading: !widget.requiredAtSignup, title: const Text('Contrôle de présence')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              _statusBanner(me),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ZColors.primarySoft,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: ZColors.primary.withValues(alpha: 0.18)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.verified_user_outlined, color: ZColors.primaryDark),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.s.profileVerificationBenefitsTitle,
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 5),
                          Text(context.s.profileVerificationBenefitsBody, style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _Step(
                number: 1,
                done: photosDone,
                title: 'Ajoutez au moins $_minPhotos photos',
                text:
                    'Des photos récentes où votre visage est bien visible. Pas de nudité ni de photo d’une autre personne.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (me.photoCount / _minPhotos).clamp(0.0, 1.0).toDouble(),
                        minHeight: 8,
                        backgroundColor: ZColors.line,
                        color: photosDone ? ZColors.success : ZColors.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${me.photoCount} photo${me.photoCount > 1 ? 's' : ''} sur $_minPhotos',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _addPhoto,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('Ajouter une photo'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _Step(
                number: 2,
                done: me.presenceCheckedAt != null,
                title: 'Confirmez votre présence en direct',
                text:
                    'La caméra frontale détecte localement un visage et vérifie qu’il suit la consigne. '
                    'Aucune vidéo, mesure faciale ni photo de selfie n’est envoyée. '
                    'Ce test ne vérifie pas votre identité civile et ne garantit pas la détection de toutes les fraudes.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (canRequest)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _consent,
                        onChanged: (v) => setState(() => _consent = v ?? false),
                        title: const Text(
                          'J’accepte l’analyse locale de mon visage pendant ce contrôle de présence. '
                          'Les images de la caméra ne quittent pas mon téléphone.',
                          style: TextStyle(fontSize: 14, height: 1.35),
                        ),
                      ),
                    const SizedBox(height: 6),
                    GradientButton(
                      label: me.isVerified
                          ? 'Profil validé'
                          : me.presenceCheckedAt != null
                          ? 'Photos en attente de validation'
                          : 'Lancer le contrôle caméra',
                      icon: Icons.photo_camera_outlined,
                      busy: _busy,
                      onPressed: canRequest && _consent ? _confirmPresence : null,
                    ),
                    if (!photosDone) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Disponible après l’ajout de vos $_minPhotos photos.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Le badge apparaît après le contrôle de présence et l’approbation d’au moins $_minPhotos photos. '
                'Il ne confirme pas votre identité civile. Les membres en attente peuvent consulter les profils en lecture seule ; '
                'les interactions restent bloquées jusqu’à la validation complète.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusBanner(MyProfile me) => switch (me.verificationStatus) {
    'approved' => const InfoBanner(
      tone: BannerTone.success,
      icon: Icons.verified,
      text:
          'Votre contrôle de présence et vos photos ont été validés. Votre profil peut être proposé dans la découverte.',
    ),
    'pending' when me.presenceCheckedAt != null => const InfoBanner(
      icon: Icons.hourglass_top,
      text:
          'Présence confirmée. Vous pouvez consulter les profils en lecture seule. Les likes, fleurs, publications et autres actions seront activés après validation des photos.',
    ),
    'pending' => const InfoBanner(
      icon: Icons.hourglass_top,
      text: 'Terminez le contrôle caméra pour accéder à l’aperçu de ZAYA.',
    ),
    'rejected' => const InfoBanner(
      tone: BannerTone.danger,
      icon: Icons.error_outline,
      text: 'Le contrôle doit être repris. Vérifiez l’éclairage et suivez la consigne à l’écran.',
    ),
    'more_info_required' || 'redo' => const InfoBanner(
      tone: BannerTone.warning,
      icon: Icons.refresh,
      text: 'Une nouvelle vérification est nécessaire. Vérifiez vos photos puis reprenez un selfie.',
    ),
    _ => const InfoBanner(
      tone: BannerTone.warning,
      icon: Icons.visibility_off_outlined,
      text: 'Terminez le contrôle caméra. Vos photos de profil restent soumises à une revue séparée.',
    ),
  };
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.done, required this.title, required this.text, required this.child});
  final int number;
  final bool done;
  final String title;
  final String text;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: ZColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: done ? ZColors.success : ZColors.primarySoft, shape: BoxShape.circle),
              child: Center(
                child: done
                    ? const Icon(Icons.check, size: 18, color: Colors.white)
                    : Text(
                        '$number',
                        style: const TextStyle(fontWeight: FontWeight.w700, color: ZColors.primaryDark),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ],
        ),
        const SizedBox(height: 8),
        Text(text, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}
