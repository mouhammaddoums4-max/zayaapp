import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/l10n/l10n.dart';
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
    for (final option in _pollOptions) { option.dispose(); }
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

  String get _hint => 'Quoi de neuf ?';

  bool get _canSubmit => !_busy && _communityId != null && _body.text.trim().isNotEmpty &&
      (!_isPoll || (_pollOptions.where((option) => option.text.trim().isNotEmpty).length >= 2));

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
              ? await repo.createPollPost(communityId: _communityId!, question: _body.text, options: _pollOptions.map((item) => item.text.trim()).where((item) => item.isNotEmpty).toList(), anonymous: _anonymous)
              : await repo.createPost(communityId: _communityId!, kind: _kind, body: _body.text, anonymous: _anonymous)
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
            child: FilledButton(
              onPressed: _canSubmit ? _submit : null,
              style: FilledButton.styleFrom(
                backgroundColor: ZColors.primary,
                disabledBackgroundColor: ZColors.line,
                foregroundColor: Colors.white,
                disabledForegroundColor: ZColors.muted,
                minimumSize: const Size(0, 42),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                shape: const StadiumBorder(),
                textStyle: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              child: _busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_isEditing ? 'Enregistrer' : 'Publier'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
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
              style: GoogleFonts.inter(fontSize: 18, height: 1.45, color: blocked != null ? ZColors.danger : ZColors.ink),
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
            if (!_isEditing)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _anonymous,
                onChanged: _busy ? null : (value) => setState(() => _anonymous = value),
                title: Text(context.s.communityPostAnonymous),
                subtitle: Text(context.s.communityPostAnonymousHint),
              ),
            if (_isPoll) ...[
              const SizedBox(height: 12),
              for (var i = 0; i < _pollOptions.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: _pollOptions[i],
                    maxLength: 80,
                    decoration: InputDecoration(labelText: 'Choix ${i + 1}', border: const OutlineInputBorder(), counterText: ''),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              if (_pollOptions.length < 6)
                TextButton.icon(
                  onPressed: () => setState(() => _pollOptions.add(TextEditingController())),
                  icon: const Icon(Icons.add), label: const Text('Ajouter un choix'),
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
      bottomNavigationBar: !_isEditing
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Créer un sondage',
                      onPressed: _busy || _media.isNotEmpty ? null : () => setState(() => _isPoll = !_isPoll),
                      icon: Icon(Icons.poll_outlined, size: 28, color: _isPoll ? ZColors.primary : null),
                    ),
                    if (!_isPoll && _mediaEnabled) ...[
                    IconButton(
                      tooltip: context.s.communityComposerAddPhotos,
                      onPressed: _busy || _media.length >= _mediaMax || _media.any((m) => m.isVideo)
                          ? null
                          : _pickPhotos,
                      icon: const Icon(Icons.photo_outlined, size: 28),
                    ),
                    const SizedBox(width: 18),
                    IconButton(
                      tooltip: context.s.communityComposerAddVideo,
                      onPressed: _busy || _media.isNotEmpty ? null : _pickVideo,
                      icon: const Icon(Icons.videocam_outlined, size: 28),
                    ),
                    ],
                  ],
                ),
              ),
            )
          : null,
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
