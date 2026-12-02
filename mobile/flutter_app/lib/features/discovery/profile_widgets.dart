import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/image_cache.dart';
import '../../core/l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';

/// Télécharge une photo dans le cache privé, sans la décoder en mémoire.
Future<void> cacheZayaPhoto(String url, String path, {bool blurred = false}) async {
  await cacheZayaImage(url, cacheKey: zayaPhotoCacheKey(path, blurred: blurred), isPrivate: true);
}

/// Mouvement photographique très léger, décalé et propre à chaque profil ; il s'arrête si les animations sont réduites.
class RandomPhotoDrift extends StatefulWidget {
  const RandomPhotoDrift({super.key, required this.seed, required this.child});
  final String seed;
  final Widget child;

  /// Mouvement décoratif sans fin : coupé par test/flutter_test_config.dart, car un test attend que l'écran se pose.
  static bool enabled = true;

  @override
  State<RandomPhotoDrift> createState() => _RandomPhotoDriftState();
}

class _RandomPhotoDriftState extends State<RandomPhotoDrift> with SingleTickerProviderStateMixin {
  late final math.Random _random = math.Random(widget.seed.hashCode);
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 2600 + _random.nextInt(2000)),
  );
  late final double _scale = 1.012 + _random.nextDouble() * 0.018;
  late final Offset _offset = Offset((_random.nextDouble() - 0.5) * 0.018, (_random.nextDouble() - 0.5) * 0.018);
  Timer? _startTimer;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = ZMotion.reduced(context);
    if (reduced == _reduced) return;
    _reduced = reduced;
    if (reduced) {
      _startTimer?.cancel();
      _controller.stop();
      _controller.value = 0;
    } else {
      _schedule();
    }
  }

  void _schedule() {
    if (!RandomPhotoDrift.enabled || _reduced || !mounted || _controller.isAnimating) return;
    _startTimer?.cancel();
    _startTimer = Timer(Duration(milliseconds: 250 + _random.nextInt(2300)), () {
      if (mounted && !_reduced) _controller.repeat(reverse: true);
    });
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduced) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => Transform.translate(
        offset: _offset * _controller.value,
        child: Transform.scale(scale: 1 + (_scale - 1) * _controller.value, child: child),
      ),
    );
  }
}

/// Image d'une photo de profil. La clé stable permet un affichage immédiat même lorsque l'URL signée change.
ImageProvider zayaPhoto(String url, String path, {bool blurred = false}) => zayaCachedImageProvider(
      url,
      cacheKey: zayaPhotoCacheKey(path, blurred: blurred),
      isPrivate: true,
    );

/// Photo d'un profil : image (URL signée) si disponible, sinon dégradé de marque avec l'initiale.
class ProfilePhotoView extends StatefulWidget {
  const ProfilePhotoView({
    super.key,
    required this.name,
    this.photoPath,
    this.initialSize = 120,
    this.avatar = false,
    this.blurred = false,
    this.fit = BoxFit.cover,
  });
  final String name;
  final String? photoPath;
  final double initialSize;

  /// Cadrage de l'image : remplie (cartes, galerie) ou entière (visionneuse plein écran).
  final BoxFit fit;

  /// `photoPath` désigne la version floutée fabriquée par le serveur (bucket profile-photos-blur).
  final bool blurred;

  /// Présentation « avatar » : initiale centrée et opaque (au lieu du grand filigrane des cartes).
  final bool avatar;

  @override
  State<ProfilePhotoView> createState() => _ProfilePhotoViewState();
}

class _ProfilePhotoViewState extends State<ProfilePhotoView> {
  Future<String?>? _url;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(ProfilePhotoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoPath != widget.photoPath || oldWidget.blurred != widget.blurred) _resolve();
  }

  void _resolve() {
    final path = widget.photoPath;
    if (path == null) {
      _url = null;
      return;
    }
    final repo = Session.read(context).repo;
    // URL déjà signée : réponse immédiate, la photo s'affiche dès la première image au lieu du fond provisoire.
    // Sans cela, une carte qui passe devant ou la photo qui vole vers la fiche clignote en rose une image.
    final known = repo.cachedPhotoUrl(path, blurred: widget.blurred);
    _url = known != null ? SynchronousFuture<String?>(known) : repo.photoUrl(path, blurred: widget.blurred);
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.name.isEmpty ? '' : widget.name.characters.first.toUpperCase();
    final placeholder = DecoratedBox(
      decoration: const BoxDecoration(gradient: ZColors.brandGradient),
      child: Align(
        alignment: widget.avatar ? Alignment.center : const Alignment(0, -0.3),
        child: Text(initial,
            style: GoogleFonts.sora(
                fontSize: widget.initialSize,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: widget.avatar ? 1 : 0.35))),
      ),
    );
    final future = _url;
    if (future == null) return placeholder;
    return FutureBuilder<String?>(
      future: future,
      builder: (context, snapshot) {
        final url = snapshot.data;
        if (url == null) return placeholder;
        return LayoutBuilder(builder: (context, constraints) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          return Stack(fit: StackFit.expand, children: [
            placeholder,
            Image(
              image: zayaResizeImageForBox(
                zayaPhoto(url, widget.photoPath!, blurred: widget.blurred),
                constraints: constraints,
                devicePixelRatio: dpr,
              ),
              fit: widget.fit,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) => wasSynchronouslyLoaded
                  ? child
                  : AnimatedOpacity(
                      opacity: frame == null ? 0 : 1,
                      duration: ZMotion.of(context, ZMotion.medium),
                      child: child,
                    ),
            ),
          ]);
        });
      },
    );
  }
}

/// Galerie des photos d'un profil consulté, telles que le serveur les autorise (migration 0009) : nettes,
/// floutées (version fabriquée par le serveur, jamais l'original flouté sur le téléphone) ou privées.
class ProfilePhotoGallery extends StatelessWidget {
  const ProfilePhotoGallery({super.key, required this.name, required this.photos, this.onOpen});
  final String name;
  final List<ProfilePhoto> photos;

  /// Ouvre une photo nette ou floutée en plein écran (les photos privées ne s'ouvrent pas).
  final ValueChanged<ProfilePhoto>? onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 160,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: photos.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (context, i) => _GalleryTile(name: name, photo: photos[i], onOpen: onOpen),
        ),
      );
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({required this.name, required this.photo, this.onOpen});
  final String name;
  final ProfilePhoto photo;
  final ValueChanged<ProfilePhoto>? onOpen;

  @override
  Widget build(BuildContext context) {
    final p = photo;
    // Libellé honnête : une photo floutée par sa propriétaire ne devient pas nette avec Premium.
    final String? label = p.isHidden ? 'Privée' : (p.isBlurred ? (p.blurredByOwner ? 'Floutée' : 'Premium') : null);
    final premium = p.isBlurred && !p.blurredByOwner;
    final open = onOpen;
    final ouvrable = !p.isHidden && open != null;

    final tile = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 120,
        child: Stack(fit: StackFit.expand, children: [
          if (p.isHidden)
            const ColoredBox(color: ZColors.line)
          else
            ProfilePhotoView(
              name: name,
              photoPath: p.isBlurred ? p.blurPath : p.path,
              blurred: p.isBlurred,
              initialSize: 44,
            ),
          if (label != null) ...[
            if (!p.isHidden) const ColoredBox(color: Color(0x33000000)),
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.lock_outline, size: 26, color: p.isHidden ? ZColors.muted : Colors.white),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: premium ? ZColors.premium : Colors.white,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(label,
                      style: GoogleFonts.inter(
                          fontSize: 12, fontWeight: FontWeight.w700, color: premium ? Colors.white : ZColors.ink)),
                ),
              ]),
            ),
          ],
        ]),
      ),
    );
    return Semantics(
      label: label == null ? 'Photo de $name' : 'Photo de $name, $label',
      button: ouvrable,
      child: ouvrable ? GestureDetector(onTap: () => open(p), child: tile) : tile,
    );
  }
}

/// Avatar rond d'un membre : sa photo publique si elle est accessible, sinon son initiale.
class RemoteAvatar extends StatelessWidget {
  const RemoteAvatar({super.key, required this.name, this.photoPath, this.size = 52});
  final String name;
  final String? photoPath;
  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
        child: SizedBox(
          width: size,
          height: size,
          child: ProfilePhotoView(name: name, photoPath: photoPath, initialSize: size * 0.42, avatar: true),
        ),
      );
}

/// Dégradé sombre en bas d'une photo, pour garder le texte lisible.
class PhotoScrim extends StatelessWidget {
  const PhotoScrim({super.key, this.start = 0.4});
  final double start;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [start, 1],
            colors: const [Colors.transparent, Color(0xE6140A18)],
          ),
        ),
      );
}

/// Vignette de profil pour les grilles (Explorer, Likes).
class ProfileTile extends StatelessWidget {
  const ProfileTile({super.key, required this.profile, required this.onTap, this.heroTag});
  final DiscoveryProfile profile;
  final VoidCallback onTap;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final p = profile;
    Widget photo = RandomPhotoDrift(
      seed: p.id,
      child: ProfilePhotoView(name: p.displayName, photoPath: p.photoPath, initialSize: 72),
    );
    final tag = heroTag;
    if (tag != null) photo = Hero(tag: tag, child: photo);
    return Semantics(
      button: true,
      label: '${p.displayName}, ${p.age} ans${p.city == null ? '' : ', ${p.city}'}',
      child: PressScale(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(fit: StackFit.expand, children: [
            photo,
            const PhotoScrim(start: 0.45),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Flexible(
                    child: Text('${p.displayName}, ${p.age}',
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.sora(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                  if (p.isVerified) ...[const SizedBox(width: 5), const VerifiedBadge(size: 16)],
                ]),
                if (p.city != null)
                  Text(p.city!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 12, color: Colors.white.withValues(alpha: 0.9))),
                if (p.lastActiveAt != null)
                  Text(context.s.lastActiveLabel(p.lastActiveAt!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 11, color: Colors.white.withValues(alpha: 0.9))),
              ]),
            ),
            if (p.isPremium) const Positioned(top: 10, left: 10, child: PremiumBadge()),
            if (p.isNewMember)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(color: ZColors.surface, borderRadius: BorderRadius.circular(999)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.auto_awesome_rounded, size: 12, color: ZColors.brand),
                    const SizedBox(width: 4),
                    Text(context.s.profileNewMemberBadge,
                        style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w700, color: ZColors.ink)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
