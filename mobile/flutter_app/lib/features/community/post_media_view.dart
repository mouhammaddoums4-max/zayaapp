import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'community_media.dart';

/// Médias d'une publication du Foyer, sous le texte : 1 grand, 2 côte à côte, 3 (un grand et deux petits) ou 4 en
/// grille. Toucher une photo l'ouvre en plein écran (zoom) ; une vidéo s'ouvre dans le lecteur du téléphone.
class PostMediaGrid extends StatelessWidget {
  const PostMediaGrid({super.key, required this.media});
  final List<PostMedia> media;

  void _open(BuildContext context, int index) {
    final item = media[index];
    if (item.isVideo) {
      _playVideo(context, item);
      return;
    }
    final photos = media.where((m) => !m.isVideo).toList();
    Navigator.of(
      context,
    ).push(zRoute<void>(_MediaViewer(photos: photos, initial: photos.indexOf(item).clamp(0, photos.length - 1))));
  }

  @override
  Widget build(BuildContext context) {
    if (media.isEmpty) return const SizedBox.shrink();
    Widget tile(int i) => _MediaTile(media: media[i], onTap: () => _open(context, i));
    const gap = 4.0;
    final Widget grid = switch (media.length) {
      1 => AspectRatio(aspectRatio: 4 / 3, child: tile(0)),
      2 => AspectRatio(
        aspectRatio: 2,
        child: Row(
          children: [
            Expanded(child: tile(0)),
            const SizedBox(width: gap),
            Expanded(child: tile(1)),
          ],
        ),
      ),
      3 => AspectRatio(
        aspectRatio: 4 / 3,
        child: Row(
          children: [
            Expanded(flex: 2, child: tile(0)),
            const SizedBox(width: gap),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: tile(1)),
                  const SizedBox(height: gap),
                  Expanded(child: tile(2)),
                ],
              ),
            ),
          ],
        ),
      ),
      _ => AspectRatio(
        aspectRatio: 1,
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: tile(0)),
                  const SizedBox(width: gap),
                  Expanded(child: tile(1)),
                ],
              ),
            ),
            const SizedBox(height: gap),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: tile(2)),
                  const SizedBox(width: gap),
                  Expanded(child: tile(3)),
                ],
              ),
            ),
          ],
        ),
      ),
    };
    return ClipRRect(borderRadius: BorderRadius.circular(16), child: grid);
  }
}

Future<void> _playVideo(BuildContext context, PostMedia item) async {
  final service = CommunityMediaService.forRepository(Session.read(context).repo);
  final link = await service.url(item.path);
  final uri = link == null ? null : Uri.tryParse(link);
  if (uri == null) {
    if (context.mounted) showZayaSnack(context, 'Cette vidéo n’est pas disponible pour le moment.', error: true);
    return;
  }
  final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!opened && context.mounted) showZayaSnack(context, 'Impossible d’ouvrir la vidéo sur ce téléphone.', error: true);
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({required this.media, required this.onTap});
  final PostMedia media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: media.isVideo ? 'Lire la vidéo' : 'Agrandir la photo',
    child: GestureDetector(
      onTap: onTap,
      child: media.isVideo ? _VideoCover(media: media) : PostMediaImage(path: media.path),
    ),
  );
}

/// Couverture d'une vidéo : aplat sombre, bouton lecture et durée.
class _VideoCover extends StatelessWidget {
  const _VideoCover({required this.media});
  final PostMedia media;

  @override
  Widget build(BuildContext context) {
    final seconds = ((media.durationMs ?? 0) / 1000).round();
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2A1B2E), Color(0xFF111114)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.92), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, size: 34, color: Color(0xFF111114)),
            ),
          ),
          Positioned(
            left: 10,
            bottom: 8,
            child: Row(
              children: [
                const Icon(Icons.videocam_rounded, size: 16, color: Colors.white),
                const SizedBox(width: 4),
                Text(
                  seconds > 0 ? '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}' : 'Vidéo',
                  style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Photo d'une publication : octets locaux si on vient de l'envoyer (ou en démo), sinon lien signé mis en cache
/// sous le chemin du fichier (le lien change, la photo reste en cache).
class PostMediaImage extends StatefulWidget {
  const PostMediaImage({super.key, required this.path, this.fit = BoxFit.cover});
  final String path;
  final BoxFit fit;

  @override
  State<PostMediaImage> createState() => _PostMediaImageState();
}

class _PostMediaImageState extends State<PostMediaImage> {
  late final CommunityMediaService _service = CommunityMediaService.forRepository(Session.read(context).repo);
  late final Future<String?> _url = _service.url(widget.path);

  @override
  Widget build(BuildContext context) {
    final local = _service.localBytes(widget.path);
    if (local != null) return Image.memory(local, fit: widget.fit, gaplessPlayback: true);
    return FutureBuilder<String?>(
      future: _url,
      builder: (context, snap) {
        final url = snap.data;
        if (url == null) {
          return ColoredBox(
            color: ZColors.sand,
            child: snap.connectionState == ConnectionState.done
                ? const Center(child: Icon(Icons.image_not_supported_outlined, color: ZColors.muted))
                : null,
          );
        }
        return CachedNetworkImage(
          imageUrl: url,
          cacheKey: 'community-media/${widget.path}',
          fit: widget.fit,
          fadeInDuration: ZMotion.of(context, ZMotion.fast),
          placeholder: (_, _) => const ColoredBox(color: ZColors.sand),
          errorWidget: (_, _, _) => const ColoredBox(
            color: ZColors.sand,
            child: Center(child: Icon(Icons.image_not_supported_outlined, color: ZColors.muted)),
          ),
        );
      },
    );
  }
}

/// Photos en plein écran : glisser pour passer de l'une à l'autre, pincer pour zoomer.
class _MediaViewer extends StatefulWidget {
  const _MediaViewer({required this.photos, required this.initial});
  final List<PostMedia> photos;
  final int initial;

  @override
  State<_MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<_MediaViewer> {
  late final PageController _pager = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: widget.photos.length > 1 ? Text('${_index + 1} / ${widget.photos.length}') : null,
      leading: IconButton(
        icon: const Icon(Icons.close_rounded),
        tooltip: 'Fermer',
        onPressed: () => Navigator.of(context).pop(),
      ),
    ),
    body: PageView.builder(
      controller: _pager,
      itemCount: widget.photos.length,
      onPageChanged: (i) => setState(() => _index = i),
      itemBuilder: (context, i) => InteractiveViewer(
        minScale: 1,
        maxScale: 4,
        child: Center(
          child: PostMediaImage(path: widget.photos[i].path, fit: BoxFit.contain),
        ),
      ),
    ),
  );
}
