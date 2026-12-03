import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/repository.dart';

/// Média d'une publication du Foyer (migration 0135) : photo ou vidéo, dans l'ordre choisi par l'auteur.
class PostMedia {
  const PostMedia({
    required this.path,
    required this.kind,
    this.width,
    this.height,
    this.durationMs,
    this.position = 0,
  });

  factory PostMedia.fromRow(Map<String, dynamic> row) => PostMedia(
    path: row['storage_path'] as String,
    kind: (row['kind'] ?? 'image') as String,
    width: (row['width'] as num?)?.toInt(),
    height: (row['height'] as num?)?.toInt(),
    durationMs: (row['duration_ms'] as num?)?.toInt(),
    position: (row['position'] as num?)?.toInt() ?? 0,
  );

  final String path;
  final String kind; // image | video
  final int? width;
  final int? height;
  final int? durationMs;
  final int position;

  bool get isVideo => kind == 'video';
}

/// Fichier choisi dans la galerie, prêt à être envoyé.
class PickedMedia {
  const PickedMedia({required this.bytes, required this.kind, required this.extension, this.durationMs});

  final Uint8List bytes;
  final String kind; // image | video
  final String extension; // jpg | png | webp | mp4
  final int? durationMs;

  bool get isVideo => kind == 'video';

  String get contentType => switch (extension) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    'mp4' => 'video/mp4',
    _ => 'image/jpeg',
  };
}

/// Refus lisible (code serveur ou contrôle local), traduit à l'écran par [communityMediaError].
class CommunityMediaException implements Exception {
  const CommunityMediaException(this.code);
  final String code;
  @override
  String toString() => code;
}

String communityMediaError(Object error) {
  final code = error is CommunityMediaException ? error.code : error.toString();
  if (code.contains('MEDIA_DISABLED')) return 'Les photos et vidéos du Foyer sont momentanément désactivées.';
  if (code.contains('TOO_LARGE')) return 'Ce fichier est trop lourd (15 Mo au plus).';
  if (code.contains('INVALID_MEDIA')) return 'Ce média ne peut pas être publié (format, nombre ou durée).';
  if (code.contains('MEDIA_NOT_UPLOADED')) return 'L’envoi du média n’a pas abouti. Réessayez.';
  return 'L’envoi du média n’a pas abouti. Vérifiez votre connexion et réessayez.';
}

/// Photos et vidéos du Foyer. En démo, tout reste en mémoire ; en ligne, fichiers dans le bucket privé
/// « community-media » (dossier du membre), rattachés par attach_post_media et lus par post_media_for (0135).
abstract class CommunityMediaService {
  static const maxBytes = 15 * 1024 * 1024;

  Future<String> upload(PickedMedia media);
  Future<void> attach(String postId, List<(String, PickedMedia)> uploaded);
  Future<void> discard(List<String> paths);
  Future<Map<String, List<PostMedia>>> mediaFor(List<String> postIds);

  /// Lien de lecture (signé, de courte durée), ou null si indisponible.
  Future<String?> url(String path);

  /// Octets locaux (démo, ou fichier que l'on vient d'envoyer) : affichage sans réseau.
  Uint8List? localBytes(String path);

  static CommunityMediaService forRepository(ZayaRepository repo) =>
      repo.isDemo ? DemoCommunityMedia.instance : SupabaseCommunityMedia.instance;
}

class DemoCommunityMedia implements CommunityMediaService {
  DemoCommunityMedia._();
  static final instance = DemoCommunityMedia._();

  final Map<String, Uint8List> _files = {};
  final Map<String, List<PostMedia>> _byPost = {};
  int _seq = 0;

  @override
  Future<String> upload(PickedMedia media) async {
    if (media.bytes.length > CommunityMediaService.maxBytes) throw const CommunityMediaException('TOO_LARGE');
    final path = 'demo/${DateTime.now().microsecondsSinceEpoch}-${_seq++}.${media.extension}';
    _files[path] = media.bytes;
    return path;
  }

  @override
  Future<void> attach(String postId, List<(String, PickedMedia)> uploaded) async {
    _byPost[postId] = [
      for (var i = 0; i < uploaded.length; i++)
        PostMedia(path: uploaded[i].$1, kind: uploaded[i].$2.kind, durationMs: uploaded[i].$2.durationMs, position: i),
    ];
  }

  @override
  Future<void> discard(List<String> paths) async => paths.forEach(_files.remove);

  @override
  Future<Map<String, List<PostMedia>>> mediaFor(List<String> postIds) async => {
    for (final id in postIds)
      if (_byPost[id] != null) id: _byPost[id]!,
  };

  @override
  Future<String?> url(String path) async => null;

  @override
  Uint8List? localBytes(String path) => _files[path];
}

class SupabaseCommunityMedia implements CommunityMediaService {
  SupabaseCommunityMedia._();
  static final instance = SupabaseCommunityMedia._();
  static const _bucket = 'community-media';

  SupabaseClient get _db => Supabase.instance.client;
  final Map<String, Uint8List> _recent = {};
  final Map<String, (String, DateTime)> _signed = {};
  int _seq = 0;

  @override
  Future<String> upload(PickedMedia media) async {
    if (media.bytes.length > CommunityMediaService.maxBytes) throw const CommunityMediaException('TOO_LARGE');
    final me = _db.auth.currentUser?.id;
    if (me == null) throw const CommunityMediaException('NOT_AUTHENTICATED');
    final path = '$me/${DateTime.now().microsecondsSinceEpoch}-${_seq++}.${media.extension}';
    await _db.storage
        .from(_bucket)
        .uploadBinary(path, media.bytes, fileOptions: FileOptions(contentType: media.contentType, upsert: false));
    _recent[path] = media.bytes;
    return path;
  }

  @override
  Future<void> attach(String postId, List<(String, PickedMedia)> uploaded) async {
    await _db.rpc(
      'attach_post_media',
      params: {
        'p_post': postId,
        'p_media': [
          for (final (path, media) in uploaded)
            {'path': path, 'kind': media.kind, if (media.durationMs != null) 'duration_ms': media.durationMs},
        ],
      },
    );
  }

  @override
  Future<void> discard(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _db.storage.from(_bucket).remove(paths);
    } catch (_) {
      // Fichier orphelin dans le dossier du membre : sans publication rattachée, il n'est lisible que par lui.
    }
    paths.forEach(_recent.remove);
  }

  @override
  Future<Map<String, List<PostMedia>>> mediaFor(List<String> postIds) async {
    if (postIds.isEmpty) return const {};
    final rows = await _db.rpc('post_media_for', params: {'p_posts': postIds}) as List;
    final out = <String, List<PostMedia>>{};
    for (final row in rows) {
      final map = Map<String, dynamic>.from(row as Map);
      (out[map['post_id'] as String] ??= <PostMedia>[]).add(PostMedia.fromRow(map));
    }
    return out;
  }

  @override
  Future<String?> url(String path) async {
    final cached = _signed[path];
    if (cached != null && cached.$2.isAfter(DateTime.now())) return cached.$1;
    try {
      final signed = await _db.storage.from(_bucket).createSignedUrl(path, 3600);
      _signed[path] = (signed, DateTime.now().add(const Duration(minutes: 50)));
      return signed;
    } catch (_) {
      return null;
    }
  }

  @override
  Uint8List? localBytes(String path) => _recent[path];
}
