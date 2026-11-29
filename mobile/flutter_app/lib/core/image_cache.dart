import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'theme.dart';

/// Cache privé des profils et conversations. Ces fichiers sont supprimés à la déconnexion.
final CacheManager zayaPrivateImageCache = CacheManager(Config(
  'zaya-private-images-v1',
  stalePeriod: const Duration(days: 30),
  maxNrOfCacheObjects: 100,
));

/// Cache indépendant pour les affiches d'événements et visuels publicitaires.
final CacheManager zayaPublicImageCache = CacheManager(Config(
  'zaya-public-images-v1',
  stalePeriod: const Duration(days: 30),
  maxNrOfCacheObjects: 80,
));

String zayaPhotoCacheKey(String path, {bool blurred = false}) => '${blurred ? 'blur' : 'photo'}:$path';

ImageProvider zayaCachedImageProvider(String url, {String? cacheKey, bool isPrivate = false}) =>
    CachedNetworkImageProvider(
      url,
      cacheManager: isPrivate ? zayaPrivateImageCache : zayaPublicImageCache,
      cacheKey: cacheKey ?? url,
    );

Future<void> cacheZayaImage(String url, {String? cacheKey, bool isPrivate = false}) async {
  final cache = isPrivate ? zayaPrivateImageCache : zayaPublicImageCache;
  await cache.downloadFile(url, key: cacheKey ?? url);
}

Future<void> clearZayaPrivateImageCache() => zayaPrivateImageCache.emptyCache();

/// Redimensionne au dÃ©codage sans changer le ratio intrinsÃ¨que de l'image.
/// ResizeImage avec largeur et hauteur simultanÃ©es peut dÃ©former les photos portrait ou paysage.
ImageProvider zayaResizeImageForBox(
  ImageProvider provider, {
  required BoxConstraints constraints,
  required double devicePixelRatio,
  int maxWidth = 1920,
  int maxHeight = 2400,
}) {
  final width = constraints.maxWidth.isFinite
      ? (constraints.maxWidth * devicePixelRatio).round().clamp(64, maxWidth).toInt()
      : null;
  final height = constraints.maxHeight.isFinite
      ? (constraints.maxHeight * devicePixelRatio).round().clamp(64, maxHeight).toInt()
      : null;

  if (width == null) return ResizeImage.resizeIfNeeded(null, height, provider);
  if (height == null) return ResizeImage.resizeIfNeeded(width, null, provider);
  return constraints.maxWidth >= constraints.maxHeight
      ? ResizeImage.resizeIfNeeded(width, null, provider)
      : ResizeImage.resizeIfNeeded(null, height, provider);
}

/// Image réseau mise en cache sur disque, décodée à la taille utile et révélée avec un fondu.
class ZayaNetworkImage extends StatelessWidget {
  const ZayaNetworkImage({
    super.key,
    required this.url,
    this.cacheKey,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.errorBuilder,
    this.isPrivate = false,
    this.fade = true,
  });

  final String url;
  final String? cacheKey;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? placeholder;
  final ImageErrorWidgetBuilder? errorBuilder;
  final bool isPrivate;
  final bool fade;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: height,
        child: LayoutBuilder(builder: (context, constraints) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final fallback = placeholder ?? const ColoredBox(color: ZColors.line);
          return Stack(fit: StackFit.expand, children: [
            fallback,
            Image(
              image: zayaResizeImageForBox(
                zayaCachedImageProvider(url, cacheKey: cacheKey, isPrivate: isPrivate),
                constraints: constraints,
                devicePixelRatio: dpr,
              ),
              width: width,
              height: height,
              fit: fit,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: errorBuilder ?? (_, __, ___) => fallback,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (!fade || wasSynchronouslyLoaded) return child;
                return AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: ZMotion.of(context, ZMotion.medium),
                  child: child,
                );
              },
            ),
          ]);
        }),
      );
}
