import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../discovery/profile_widgets.dart';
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
  final List<TextEditingController> _pollOptions = [TextEditingController(), TextEditingController()];
  bool _isPoll = false;
  bool _anonymous = false;
  late String? _communityId = widget.editing?.communityId ?? widget.initialCommunityId;
  late final String _kind = widget.editing?.kind ?? 'question';
  final List<PickedMedia> _media = <PickedMedia>[];
  bool _busy = false;
  String? _blockedCategory;

  /// Erreur affichée au-dessus du bouton (un message en bas d'écran le masquerait).
  String? _error;

  bool get _isEditing => widget.editing != null;

  @override
  void dispose() {
    _body.dispose();
    for (final option in _pollOptions) {
      option.dispose();
    }
    super.dispose();
  }

  int get _mediaMax {
    final value = Session.read(context).publicConfigCache['community_post_media_max'];
    return value is num ? value.toInt().clamp(0, 10) : 4;
  }

  bool get _mediaEnabled => Session.read(context).publicConfigCache['community_media_enabled'] != false;

  /// Nombre maximal de choix dans un sondage (contrôlé aussi côté serveur).
  int get _pollMaxOptions {
    final value = Session.read(context).publicConfigCache['community_poll_max_options'];
    return value is num ? value.toInt().clamp(2, 10) : 6;
  }

  /// Durée d'ouverture d'un sondage, en jours, telle que configurée par l'équipe.
  int get _pollDurationDays {
    final value = Session.read(context).publicConfigCache['community_poll_duration_hours'];
    final hours = value is num ? value.toInt() : 168;
    return (hours / 24).round().clamp(1, 365);
  }

  void _addPollOption() {
    if (_pollOptions.length >= _pollMaxOptions) return;
    setState(() => _pollOptions.add(TextEditingController()));
  }

  void _removePollOption(int index) {
    if (_pollOptions.length <= 2) return;
    final removed = _pollOptions.removeAt(index);
    removed.dispose();
    setState(() {});
  }

  int get _videoMaxSeconds {
    final value = Session.read(context).publicConfigCache['community_video_max_seconds'];
    return value is num ? value.toInt().clamp(5, 600) : 60;
  }

  String get _hint => 'Quoi de neuf ?';

  bool get _canSubmit =>
      !_busy &&
      _communityId != null &&
      _body.text.trim().isNotEmpty &&
      (!_isPoll || (_pollOptions.where((option) => option.text.trim().isNotEmpty).length >= 2));

  /// Communauté choisie pour la publication (par défaut la première proposée).
  Community? get _selectedCommunity {
    for (final c in widget.communities) {
      if (c.id == _communityId) return c;
    }
    return widget.communities.isEmpty ? null : widget.communities.first;
  }

  /// Ouvre la liste des communautés pour choisir où publier. Sans effet en modification (la communauté est figée).
  Future<void> _pickCommunity() async {
    if (_isEditing || _busy || widget.communities.length < 2) return;
    FocusScope.of(context).unfocus();
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: ZColors.surface,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                'Publier dans',
                style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w700, color: ZColors.ink),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  for (final c in widget.communities)
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: ZColors.primarySoft,
                        child: Icon(communityIcon(c.icon), color: ZColors.primaryDark, size: 20),
                      ),
                      title: Text(c.name, style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600)),
                      subtitle: c.memberCount > 0
                          ? Text(c.memberCount <= 1 ? '${c.memberCount} membre' : '${c.memberCount} membres')
                          : null,
                      trailing: c.id == _communityId
                          ? const Icon(Icons.check_circle_rounded, color: ZColors.primary)
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(c.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted) setState(() => _communityId = chosen);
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
      if (!_isEditing && !_isPoll) {
        for (final item in _media) {
          uploaded.add((await media.upload(item), item));
        }
      }
      final editing = widget.editing;
      final result = editing == null
          ? _isPoll
                ? await repo.createPollPost(
                    communityId: _communityId!,
                    question: _body.text,
                    options: _pollOptions.map((item) => item.text.trim()).where((item) => item.isNotEmpty).toList(),
                    anonymous: _anonymous,
                  )
                : await repo.createPost(
                    communityId: _communityId!,
                    kind: _kind,
                    body: _body.text,
                    anonymous: _anonymous,
                  )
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
        backgroundColor: ZColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Fermer',
          onPressed: () => Navigator.of(context).pop(),
        ),
        centerTitle: true,
        title: Text(
          _isEditing ? 'Modifier la publication' : 'Nouvelle publication',
          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: ZColors.ink),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _PublishAction(
              label: _isEditing ? 'Enregistrer' : 'Publier',
              enabled: _canSubmit,
              busy: _busy,
              onTap: _submit,
            ),
          ),
        ],
      ),
      // resizeToAvoidBottomInset (défaut) réduit le corps quand le clavier s'ouvre ; la barre d'outils, placée en
      // dernier enfant de la colonne du corps (et non en bottomNavigationBar, que le clavier recouvrait), reste
      // ainsi toujours visible juste au-dessus du clavier.
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                children: [
            Row(
              children: [
                RemoteAvatar(name: me?.displayName ?? '', photoPath: me?.mainPhotoPath, size: 58),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        me?.displayName ?? '',
                        style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700, color: ZColors.ink),
                      ),
                      const SizedBox(height: 6),
                      _CommunityPill(
                        label: editing != null
                            ? editing.communityName
                            : (_selectedCommunity?.name ?? 'Choisir une communauté'),
                        icon: communityIcon(_selectedCommunity?.icon ?? 'groups'),
                        // En modification ou avec une seule communauté, la puce informe sans ouvrir de choix.
                        onTap: editing == null && widget.communities.length > 1 ? _pickCommunity : null,
                      ),
                    ],
                  ),
                ),
                if (me?.isVerified == true) const Icon(Icons.verified_rounded, size: 18, color: ZColors.verified),
              ],
            ),
            const SizedBox(height: 22),
            TextField(
              controller: _body,
              minLines: 8,
              maxLines: 16,
              maxLength: _maxLength,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              style: GoogleFonts.inter(
                fontSize: 18,
                height: 1.45,
                color: blocked != null ? ZColors.danger : ZColors.ink,
              ),
              decoration: InputDecoration(
                hintText: _hint,
                hintStyle: GoogleFonts.inter(fontSize: 20, color: ZColors.muted),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                counterText: '',
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: (_) => setState(() {
                _blockedCategory = null;
                _error = null;
              }),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Text('$length / $_maxLength', style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted)),
            ),
            if (_isPoll) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                decoration: BoxDecoration(
                  color: ZColors.fill.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ZColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.bar_chart_rounded, size: 18, color: ZColors.brand),
                        const SizedBox(width: 6),
                        Text(
                          'Sondage',
                          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: ZColors.ink),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Supprimer le sondage',
                          visualDensity: VisualDensity.compact,
                          onPressed: _busy ? null : () => setState(() => _isPoll = false),
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (var i = 0; i < _pollOptions.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: _pollOptions[i],
                          maxLength: 80,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            labelText: 'Choix ${i + 1}',
                            filled: true,
                            fillColor: ZColors.surface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                            counterText: '',
                            suffixIcon: _pollOptions.length > 2
                                ? IconButton(
                                    tooltip: 'Retirer ce choix',
                                    icon: const Icon(Icons.remove_circle_outline, size: 20),
                                    onPressed: _busy ? null : () => _removePollOption(i),
                                  )
                                : null,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    if (_pollOptions.length < _pollMaxOptions)
                      TextButton.icon(
                        onPressed: _busy ? null : _addPollOption,
                        style: TextButton.styleFrom(foregroundColor: ZColors.brand),
                        icon: const Icon(Icons.add_rounded, size: 20),
                        label: const Text('Ajouter un choix'),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4, left: 2),
                      child: Row(
                        children: [
                          const Icon(Icons.schedule_rounded, size: 14, color: ZColors.muted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _pollDurationDays == 1
                                  ? 'Un seul vote par membre · reste ouvert 1 jour.'
                                  : 'Un seul vote par membre · reste ouvert $_pollDurationDays jours.',
                              style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (!_isEditing) ...[
              if (_mediaEnabled) ...[
                if (_media.isNotEmpty) ...[
                  const SizedBox(height: 16),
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
                      ],
                    ),
                  ),
                ],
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
                ],
              ),
            ),
            if (!_isEditing)
              Container(
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: ZColors.line))),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Ajouter',
                          style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: ZColors.muted),
                        ),
                        const SizedBox(width: 12),
                        _ComposeTool(
                          icon: Icons.bar_chart_rounded,
                          tooltip: 'Créer un sondage',
                          active: _isPoll,
                          onTap: _busy || _media.isNotEmpty ? null : () => setState(() => _isPoll = !_isPoll),
                        ),
                        if (!_isPoll && _mediaEnabled) ...[
                          const SizedBox(width: 10),
                          _ComposeTool(
                            icon: Icons.photo_outlined,
                            tooltip: context.s.communityComposerAddPhotos,
                            onTap: _busy || _media.length >= _mediaMax || _media.any((m) => m.isVideo)
                                ? null
                                : _pickPhotos,
                          ),
                          const SizedBox(width: 10),
                          _ComposeTool(
                            icon: Icons.videocam_outlined,
                            tooltip: context.s.communityComposerAddVideo,
                            onTap: _busy || _media.isNotEmpty ? null : _pickVideo,
                          ),
                        ],
                        const Spacer(),
                        _ComposeTool(
                          icon: _anonymous ? Icons.visibility_off_rounded : Icons.visibility_off_outlined,
                          tooltip: context.s.communityPostAnonymous,
                          active: _anonymous,
                          onTap: _busy ? null : () => setState(() => _anonymous = !_anonymous),
                        ),
                      ],
                    ),
                    if (_anonymous) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.visibility_off_rounded, size: 14, color: ZColors.muted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              context.s.communityPostAnonymousHint,
                              style: GoogleFonts.inter(fontSize: 12, color: ZColors.muted),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bouton « Publier / Enregistrer » de l'en-tête : dégradé de la marque quand c'est possible, gris sinon.
class _PublishAction extends StatelessWidget {
  const _PublishAction({required this.label, required this.enabled, required this.busy, required this.onTap});
  final String label;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = enabled && !busy;
    return Semantics(
      button: true,
      enabled: active,
      label: label,
      child: PressScale(
        onTap: active ? onTap : null,
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: enabled ? ZColors.brandGradient : null,
            color: enabled ? null : ZColors.line,
            borderRadius: BorderRadius.circular(99),
          ),
          child: busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: enabled ? Colors.white : ZColors.muted,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Pastille ronde d'action du compositeur (sondage, photo, vidéo) : pleine marque si active, désactivée en gris.
class _ComposeTool extends StatelessWidget {
  const _ComposeTool({required this.icon, required this.tooltip, this.onTap, this.active = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final iconColor = !enabled ? ZColors.subtle : (active ? Colors.white : ZColors.brand);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? ZColors.brand : ZColors.fill,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, size: 24, color: iconColor)),
        ),
      ),
    );
  }
}

/// Type de publication présenté en choix compact pour garder le champ de rédaction au premier plan.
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

/// Puce « Publier dans… » sous le nom : rappelle la communauté choisie et, quand [onTap] est fourni, ouvre la
/// liste pour en changer (chevron). En modification ou avec une seule communauté, elle informe sans chevron.
class _CommunityPill extends StatelessWidget {
  const _CommunityPill({required this.label, required this.icon, this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: EdgeInsets.fromLTRB(10, 6, onTap != null ? 6 : 12, 6),
      decoration: BoxDecoration(color: ZColors.primarySoft, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: ZColors.primaryDark),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: ZColors.primaryDark),
            ),
          ),
          if (onTap != null) const Icon(Icons.arrow_drop_down_rounded, size: 20, color: ZColors.primaryDark),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(borderRadius: BorderRadius.circular(999), onTap: onTap, child: content);
  }
}
