import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../profile/verification_screen.dart';
import 'community_media.dart';
import 'community_widgets.dart';

/// Rédaction d'une publication du Foyer (ou modification si [editing] est fourni), refonte du 03/12/2026 :
/// en-tête « qui publie », choix du type en cartes, grand champ avec idées pour démarrer, photos (4 au plus) ou
/// une vidéo (60 s au plus), règles en une ligne. Le texte est contrôlé par le serveur avant publication : un
/// contenu refusé n'est jamais diffusé et reste dans le champ pour être corrigé ; les médias envoyés sont alors
/// retirés. Se ferme en renvoyant `true` une fois publié.
class ComposePostScreen extends StatefulWidget {
  const ComposePostScreen({super.key, this.communities = const <Community>[], this.initialCommunityId, this.editing});

  final List<Community> communities;
  final String? initialCommunityId;
  final CommunityPost? editing;

  @override
  State<ComposePostScreen> createState() => _ComposePostScreenState();
}

class _ComposePostScreenState extends State<ComposePostScreen> {
  static const _maxLength = 2000;

  late final TextEditingController _body = TextEditingController(text: widget.editing?.body ?? '');
  late String? _communityId = widget.editing?.communityId ?? widget.initialCommunityId;
  late String _kind = widget.editing?.kind ?? 'question';
  final List<PickedMedia> _media = <PickedMedia>[];
  bool _busy = false;
  String? _blockedCategory;

  /// Erreur affichée au-dessus du bouton (un message en bas d'écran le masquerait).
  String? _error;

  bool get _isEditing => widget.editing != null;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  int get _mediaMax {
    final value = Session.read(context).publicConfigCache['community_post_media_max'];
    return value is num ? value.toInt().clamp(0, 10) : 4;
  }

  bool get _mediaEnabled => Session.read(context).publicConfigCache['community_media_enabled'] != false;

  int get _videoMaxSeconds {
    final value = Session.read(context).publicConfigCache['community_video_max_seconds'];
    return value is num ? value.toInt().clamp(5, 600) : 60;
  }

  String get _hint => switch (_kind) {
    'advice' => 'Partagez un conseil qui vous a aidé, une idée pour le mariage…',
    'experience' => 'Racontez votre expérience, votre parcours…',
    _ => 'Posez votre question à la communauté…',
  };

  List<String> get _starters => switch (_kind) {
    'advice' => const ['Un conseil qui m’a aidé : ', 'Avant le mariage, pensez à ', 'Notre idée de mariage : '],
    'experience' => const ['Notre rencontre s’est faite ', 'Ce que j’ai appris : ', 'Le jour où '],
    _ => const ['Comment avez-vous abordé ', 'Quels conseils pour ', 'Avez-vous déjà vécu '],
  };

  bool get _canSubmit => !_busy && _communityId != null && _body.text.trim().isNotEmpty;

  void _useStarter(String starter) {
    final text = _body.text;
    final next = text.trim().isEmpty ? starter : '${text.trimRight()}\n$starter';
    _body.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() {});
  }

  Future<void> _pickPhotos() async {
    final room = _mediaMax - _media.length;
    if (room <= 0 || _media.any((m) => m.isVideo)) return;
    try {
      final files = await ImagePicker().pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 82, limit: room);
      final picked = <PickedMedia>[];
      for (final file in files.take(room)) {
        final name = file.name.toLowerCase();
        final ext = name.endsWith('.png') ? 'png' : (name.endsWith('.webp') ? 'webp' : 'jpg');
        picked.add(PickedMedia(bytes: await file.readAsBytes(), kind: 'image', extension: ext));
      }
      if (mounted && picked.isNotEmpty) setState(() => _media.addAll(picked));
    } catch (_) {
      if (mounted) showZayaSnack(context, 'Impossible d’ouvrir vos photos.', error: true);
    }
  }

  Future<void> _pickVideo() async {
    if (_media.isNotEmpty) return;
    try {
      final file = await ImagePicker().pickVideo(
        source: ImageSource.gallery,
        maxDuration: Duration(seconds: _videoMaxSeconds),
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.length > CommunityMediaService.maxBytes) {
        showZayaSnack(
          context,
          'Cette vidéo est trop lourde (15 Mo au plus). Choisissez-en une plus courte.',
          error: true,
        );
        return;
      }
      setState(() => _media.add(PickedMedia(bytes: bytes, kind: 'video', extension: 'mp4')));
    } catch (_) {
      if (mounted) showZayaSnack(context, 'Impossible d’ouvrir vos vidéos.', error: true);
    }
  }

  Future<void> _submit() async {
    final session = Session.read(context);
    final repo = session.repo;
    final media = CommunityMediaService.forRepository(repo);
    final navigator = Navigator.of(context);
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _blockedCategory = null;
      _error = null;
    });
    final uploaded = <(String, PickedMedia)>[];
    try {
      // Médias envoyés d'abord : une publication n'est créée que si ses médias sont bien arrivés.
      if (!_isEditing) {
        for (final item in _media) {
          uploaded.add((await media.upload(item), item));
        }
      }
      final editing = widget.editing;
      final result = editing == null
          ? await repo.createPost(communityId: _communityId!, kind: _kind, body: _body.text)
          : await repo.editPost(editing.id, _body.text);
      if (!mounted) return;
      if (result.isBlocked) {
        await media.discard([for (final u in uploaded) u.$1]);
        setState(() {
          _busy = false;
          _blockedCategory = result.blockedCategory;
        });
        await session.refresh();
        if (!mounted) return;
        if (session.me?.status == 'banned') navigator.popUntil((route) => route.isFirst);
        return;
      }
      final postId = result.id;
      if (uploaded.isNotEmpty && postId != null) {
        try {
          await media.attach(postId, uploaded);
        } catch (e) {
          await media.discard([for (final u in uploaded) u.$1]);
          if (mounted) showZayaSnack(context, 'Publication en ligne, mais sans ses médias : ${communityMediaError(e)}');
        }
      }
      navigator.pop(true);
    } catch (e) {
      await media.discard([for (final u in uploaded) u.$1]);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = uploaded.length < _media.length && !_isEditing ? communityMediaError(e) : friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.of(context).me;
    final blocked = _blockedCategory;
    final editing = widget.editing;
    final length = _body.text.characters.length;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Fermer',
          onPressed: () => Navigator.of(context).pop(),
        ),
        centerTitle: true,
        title: Text(_isEditing ? 'Modifier la publication' : 'Nouvelle publication'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                children: [
                  if (me != null && !me.isVerified) ...[
                    InfoBanner(
                      tone: BannerTone.warning,
                      icon: Icons.verified_outlined,
                      text: 'Pour publier, votre profil doit d’abord être vérifié.',
                      action: TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 32),
                          foregroundColor: ZColors.warning,
                        ),
                        onPressed: () => Navigator.of(context).push(zRoute<void>(const VerificationScreen())),
                        child: const Text('Vérifier mon profil  →', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  // Qui publie : nom de profil et badge, jamais la photo dans le fil (C15).
                  Row(
                    children: [
                      ProfileAvatar(name: me?.displayName ?? '', size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              me?.displayName ?? '',
                              style: GoogleFonts.sora(fontSize: 16, fontWeight: FontWeight.w700, color: ZColors.ink),
                            ),
                            Text(
                              'Visible par la communauté : votre nom et votre badge, jamais votre photo.',
                              style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.3),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (editing == null)
                    ZPickerField<String>(
                      label: 'Choisir une communauté',
                      options: {for (final c in widget.communities) c.id: c.name},
                      value: _communityId,
                      onChanged: (v) => setState(() => _communityId = v),
                    )
                  else
                    Text('Dans « ${editing.communityName} »', style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 18),
                  Text('Type de publication', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final e in postKindLabels.entries) ...[
                        if (e.key != postKindLabels.keys.first) const SizedBox(width: 8),
                        Expanded(
                          child: _KindCard(
                            icon: postKindIcon(e.key),
                            label: e.value,
                            caption: switch (e.key) {
                              'advice' => 'Ce qui vous a aidé',
                              'experience' => 'Votre parcours',
                              _ => 'L’avis des autres',
                            },
                            selected: _kind == e.key,
                            onTap: _isEditing ? null : () => setState(() => _kind = e.key),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 18),
                  // Grand champ sur un aplat sable, compteur discret.
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                    decoration: BoxDecoration(
                      color: ZColors.sand,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: blocked != null ? ZColors.danger : Colors.transparent, width: 1.4),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _body,
                          minLines: 6,
                          maxLines: 14,
                          maxLength: _maxLength,
                          autofocus: _isEditing,
                          textCapitalization: TextCapitalization.sentences,
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            height: 1.45,
                            color: blocked != null ? ZColors.danger : ZColors.ink,
                          ),
                          decoration: InputDecoration(
                            hintText: _hint,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            counterText: '',
                            contentPadding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                          onChanged: (_) => setState(() {
                            _blockedCategory = null;
                            _error = null;
                          }),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            '$length / $_maxLength',
                            style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_isEditing) ...[
                    const SizedBox(height: 12),
                    Text('Pour bien commencer', style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final starter in _starters)
                          ActionChip(
                            avatar: const Icon(Icons.auto_awesome_rounded, size: 16, color: ZColors.primaryDark),
                            label: Text(starter.trim()),
                            onPressed: () => _useStarter(starter),
                          ),
                      ],
                    ),
                    if (_mediaEnabled) ...[
                      const SizedBox(height: 18),
                      Text('Photos ou vidéo', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        '$_mediaMax photos au plus, ou une vidéo de $_videoMaxSeconds secondes. Pas de visage d’une '
                        'autre personne sans son accord.',
                        style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.35),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 96,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (var i = 0; i < _media.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: _PickedThumb(
                                  media: _media[i],
                                  onRemove: _busy ? null : () => setState(() => _media.removeAt(i)),
                                ),
                              ),
                            if (_media.length < _mediaMax && !_media.any((m) => m.isVideo)) ...[
                              _AddMediaButton(
                                icon: Icons.add_photo_alternate_outlined,
                                label: 'Photo',
                                onTap: _pickPhotos,
                              ),
                              if (_media.isEmpty) ...[
                                const SizedBox(width: 8),
                                _AddMediaButton(icon: Icons.videocam_outlined, label: 'Vidéo', onTap: _pickVideo),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    InfoBanner(tone: BannerTone.danger, icon: Icons.error_outline, text: _error!),
                  ],
                  if (blocked != null) ...[
                    const SizedBox(height: 12),
                    InfoBanner(
                      tone: BannerTone.danger,
                      icon: Icons.error_outline,
                      text:
                          'Votre publication n’a pas été publiée : la charte ZAYA interdit '
                          '${blockedCategoryLabels[blocked] ?? 'ce type de contenu'}. Modifiez-la avant de la publier.',
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.shield_outlined, size: 18, color: ZColors.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Restez bienveillant. Pas de coordonnées (numéro, e-mail, lien) ni de demande d’argent : '
                          'les échanges privés commencent après un match.',
                          style: GoogleFonts.inter(fontSize: 12.5, color: ZColors.muted, height: 1.4),
                        ),
                      ),
                      TextButton(onPressed: () => showCommunityRules(context), child: const Text('Règles')),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: GradientButton(
                label: _isEditing ? 'Enregistrer' : 'Publier',
                icon: _isEditing ? Icons.check : Icons.send,
                busy: _busy,
                onPressed: _canSubmit ? _submit : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Carte de type de publication : pictogramme, nom et raison d'être ; lilas une fois choisie.
class _KindCard extends StatelessWidget {
  const _KindCard({required this.icon, required this.label, required this.caption, required this.selected, this.onTap});
  final IconData icon;
  final String label;
  final String caption;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: PressScale(
      onTap: onTap ?? () {},
      child: AnimatedContainer(
        duration: ZMotion.of(context, ZMotion.fast),
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
        decoration: BoxDecoration(
          color: selected ? ZColors.lilac : ZColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? ZColors.ink : ZColors.line, width: selected ? 1.8 : 1),
        ),
        child: Column(
          children: [
            Icon(icon, size: 24, color: ZColors.ink),
            const SizedBox(height: 6),
            Text(
              label,
              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: ZColors.ink),
            ),
            const SizedBox(height: 2),
            Text(
              caption,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: GoogleFonts.inter(fontSize: 11.5, color: ZColors.muted, height: 1.25),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AddMediaButton extends StatelessWidget {
  const _AddMediaButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressScale(
    onTap: onTap,
    child: Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(color: ZColors.primarySoft, borderRadius: BorderRadius.circular(18)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 28, color: ZColors.primaryDark),
          const SizedBox(height: 6),
          Text(
            label,
            style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: ZColors.primaryDark),
          ),
        ],
      ),
    ),
  );
}

/// Aperçu d'un média choisi, avec sa croix pour le retirer.
class _PickedThumb extends StatelessWidget {
  const _PickedThumb({required this.media, this.onRemove});
  final PickedMedia media;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 96,
    height: 96,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: media.isVideo
              ? const DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xFF1E1620)),
                  child: Icon(Icons.play_circle_fill_rounded, size: 40, color: Colors.white),
                )
              : Image.memory(media.bytes, fit: BoxFit.cover, cacheWidth: 288),
        ),
        if (onRemove != null)
          Positioned(
            top: 4,
            right: 4,
            child: Material(
              color: Colors.black.withValues(alpha: 0.55),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close_rounded, size: 16, color: Colors.white),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
