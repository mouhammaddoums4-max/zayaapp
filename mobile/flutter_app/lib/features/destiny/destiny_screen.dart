import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../app.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../discovery/profile_detail_screen.dart';
import '../discovery/profile_widgets.dart';

enum _MagicStep { idle, prompt, listening, searching, results }

/// Destiny s’appuie sur des profils réels filtrés par le serveur ; Magic est son entrée vocale ou textuelle.
class DestinyScreen extends StatefulWidget {
  const DestinyScreen({super.key});

  @override
  State<DestinyScreen> createState() => _DestinyScreenState();
}

class _DestinyScreenState extends State<DestinyScreen> with SingleTickerProviderStateMixin {
  final _query = TextEditingController();
  final _speech = stt.SpeechToText();
  late final AnimationController _orb = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))
    ..repeat(reverse: true);
  List<DestinyRecommendation> _results = const [];
  final Set<String> _selectedInterests = {};
  bool _nearby = false;
  bool _soon = false;
  bool _loading = false;
  bool _listening = false;
  String? _error;
  _MagicStep _step = _MagicStep.idle;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    unawaited(_speech.stop());
    _orb.dispose();
    _query.dispose();
    super.dispose();
  }

  Map<String, Object?> _criteriaFromQuery() {
    final text = _query.text.toLowerCase();
    final nearby =
        _nearby ||
        text.contains('près de moi') ||
        text.contains('pres de moi') ||
        text.contains('près de toi') ||
        text.contains('pres de toi') ||
        text.contains('proche de moi');
    final soon =
        _soon ||
        text.contains('bientôt') ||
        text.contains('bientot') ||
        text.contains('prêt à se marier') ||
        text.contains('prete à se marier') ||
        text.contains('prêt(e) à se marier');
    final interests = <String>{..._selectedInterests};
    for (final interest in interestOptions) {
      if (text.contains(interest.toLowerCase())) interests.add(interest.toLowerCase());
    }
    return {'nearby': nearby, 'marriage_soon': soon, if (interests.isNotEmpty) 'interests': interests.take(5).toList()};
  }

  Future<void> _search() async {
    if (_loading || _query.text.trim().isEmpty && _selectedInterests.isEmpty && !_nearby && !_soon) {
      if (!_loading) {
        showZayaSnack(context, 'Formule un vœu ou choisis un critère.', error: true);
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _step = _MagicStep.searching;
    });
    try {
      final results = await Session.read(context).repo.destinyRecommendations(criteria: _criteriaFromQuery(), limit: 5);
      if (mounted) setState(() => _results = results);
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error));
    } finally {
      if (mounted)
        setState(() {
          _loading = false;
          _listening = false;
          _step = _MagicStep.results;
        });
    }
  }

  Future<void> _startWish() async {
    if (_loading) return;
    setState(() {
      _query.clear();
      _results = const [];
      _error = null;
      _step = _MagicStep.prompt;
    });
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (mounted) await _startListening();
  }

  Future<void> _startListening() async {
    if (_listening) {
      await _speech.stop();
      if (mounted)
        setState(() {
          _listening = false;
          _step = _MagicStep.prompt;
        });
      return;
    }
    final available = await _speech.initialize(
      onStatus: (status) {
        if (!mounted) return;
        setState(() {
          _listening = status == 'listening';
          if (status == 'listening') _step = _MagicStep.listening;
          if ((status == 'done' || status == 'notListening') && _step == _MagicStep.listening) {
            _step = _MagicStep.prompt;
          }
        });
      },
      onError: (_) {
        if (mounted)
          setState(() {
            _listening = false;
            if (_step == _MagicStep.listening) _step = _MagicStep.prompt;
          });
      },
    );
    if (!available) {
      if (mounted) showZayaSnack(context, 'La dictée vocale n’est pas disponible sur ce téléphone.', error: true);
      return;
    }
    setState(() {
      _listening = true;
      _step = _MagicStep.listening;
    });
    await _speech.listen(
      listenOptions: stt.SpeechListenOptions(
        localeId: 'fr_FR',
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 4),
      ),
      onResult: (result) {
        if (!mounted || result.recognizedWords.isEmpty) return;
        setState(() {
          _query.text = result.recognizedWords;
          _query.selection = TextSelection.collapsed(offset: _query.text.length);
        });
        if (result.finalResult) unawaited(_search());
      },
    );
  }

  Future<void> _toggleVoice() => _startListening();

  void _newWish() {
    unawaited(_speech.stop());
    setState(() {
      _query.clear();
      _results = const [];
      _error = null;
      _listening = false;
      _step = _MagicStep.idle;
    });
  }

  void _openProfile(DestinyRecommendation recommendation) {
    final profile = recommendation.profile;
    Navigator.of(context).push(
      zRoute<void>(
        ProfileDetailScreen(
          userId: profile.id,
          name: profile.displayName,
          preview: profile,
          showActions: !(Session.read(context).me?.isReadOnlyPreview ?? false),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = Session.of(context).publicConfigCache;
    final magicEnabled = config['magic_enabled'] != false;
    if (config['destiny_enabled'] == false) {
      return Scaffold(
        appBar: AppBar(title: const Text('Zaya Destiny')),
        body: const Center(
          child: InfoBanner(icon: Icons.lock_outline, text: 'Zaya Destiny est momentanément indisponible.'),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Zaya Destiny'),
        actions: [
          if (_step == _MagicStep.results)
            IconButton(tooltip: 'Nouveau vœu', onPressed: _newWish, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: Tween<double>(begin: 0.97, end: 1).animate(animation), child: child),
          ),
          child: switch (_step) {
            _MagicStep.idle => _welcome(magicEnabled),
            _MagicStep.prompt || _MagicStep.listening => _composer(magicEnabled),
            _MagicStep.searching => _searchingView(),
            _MagicStep.results => _resultsView(),
          },
        ),
      ),
    );
  }

  Widget _welcome(bool magicEnabled) => Center(
    key: const ValueKey('destiny-welcome'),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'Zaya Destiny',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Text(
            magicEnabled
                ? 'Une envie, un souhait ? Dis-le à Magic.'
                : 'Trouve des profils qui correspondent à tes envies.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 36),
          if (magicEnabled)
            _MagicOrb(animation: _orb, listening: false, size: 216, label: 'Formuler un vœu', onTap: _startWish)
          else
            FilledButton.icon(
              onPressed: () => setState(() => _step = _MagicStep.prompt),
              icon: const Icon(Icons.search),
              label: const Text('Chercher'),
            ),
          const SizedBox(height: 24),
          Text('Appuie sur la boule pour commencer', style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    ),
  );

  Widget _composer(bool magicEnabled) => ListView(
    key: const ValueKey('destiny-composer'),
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
    children: [
      Text(
        _listening ? 'Je t’écoute…' : 'Formule un vœu',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 10),
      Text(
        'Décris la personne ou la rencontre que tu souhaites. Tu peux parler ou écrire.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      const SizedBox(height: 28),
      TextField(
        controller: _query,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _search(),
        decoration: InputDecoration(
          hintText: 'Ex. une personne proche de moi, prête à se marier…',
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          FilterChip(
            selected: _nearby,
            avatar: const Icon(Icons.near_me_outlined, size: 18),
            label: const Text('Près de toi'),
            onSelected: (value) => setState(() => _nearby = value),
          ),
          FilterChip(
            selected: _soon,
            avatar: const Icon(Icons.favorite_border_rounded, size: 18),
            label: const Text('Prêt(e) à se marier'),
            onSelected: (value) => setState(() => _soon = value),
          ),
        ],
      ),
      if (magicEnabled) ...[
        const SizedBox(height: 12),
        Center(
          child: TextButton.icon(
            onPressed: _toggleVoice,
            icon: Icon(_listening ? Icons.stop_circle_outlined : Icons.mic_none_rounded),
            label: Text(_listening ? 'Arrêter' : 'Parler à Magic'),
          ),
        ),
      ],
      if (_error != null) ...[
        const SizedBox(height: 8),
        InfoBanner(icon: Icons.info_outline, tone: BannerTone.warning, text: _error!),
      ],
      const SizedBox(height: 22),
      SizedBox(
        height: 54,
        child: FilledButton.icon(
          onPressed: _loading ? null : _search,
          icon: const Icon(Icons.auto_awesome_rounded),
          label: const Text('Lancer la recherche'),
          style: FilledButton.styleFrom(
            backgroundColor: ZColors.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
        ),
      ),
      const SizedBox(height: 18),
      const InfoBanner(
        icon: Icons.mic_none_rounded,
        text: 'La dictée démarre uniquement après ton appui. ZAYA ne conserve pas de fichier audio.',
      ),
    ],
  );

  Widget _searchingView() => Center(
    key: const ValueKey('destiny-searching'),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _MagicOrb(animation: _orb, listening: true, size: 168, label: 'Magic'),
        const SizedBox(height: 28),
        Text(
          'Magic analyse ton vœu…',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        const SizedBox(width: 180, child: LinearProgressIndicator()),
      ],
    ),
  );

  Widget _resultsView() => ListView(
    key: const ValueKey('destiny-results'),
    padding: const EdgeInsets.fromLTRB(18, 20, 18, 32),
    children: [
      Text('Tes résultats', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      if (_query.text.trim().isNotEmpty) ...[
        const SizedBox(height: 6),
        Text('Pour : “${_query.text.trim()}”', style: Theme.of(context).textTheme.bodyMedium),
      ],
      const SizedBox(height: 18),
      if (_error != null)
        InfoBanner(icon: Icons.wifi_off_rounded, tone: BannerTone.warning, text: _error!)
      else if (_results.isEmpty)
        const InfoBanner(
          icon: Icons.people_outline_rounded,
          text: 'Aucun profil ne correspond pour le moment. Essaie un autre vœu.',
        )
      else ...[
        for (final recommendation in _results) ...[
          _RecommendationCard(recommendation: recommendation, onTap: () => _openProfile(recommendation)),
          const SizedBox(height: 10),
        ],
      ],
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: _newWish,
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Formuler un autre vœu'),
      ),
    ],
  );
}

class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard({required this.recommendation, required this.onTap});
  final DestinyRecommendation recommendation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final profile = recommendation.profile;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: SizedBox(
                  width: 82,
                  height: 100,
                  child: ProfilePhotoView(
                    name: profile.displayName,
                    photoPath: profile.photoPath,
                    initialSize: 32,
                    avatar: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${profile.displayName}, ${profile.age}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (profile.city?.isNotEmpty == true) ...[
                      const SizedBox(height: 3),
                      Text(profile.city!, style: Theme.of(context).textTheme.bodyMedium),
                    ],
                    if (recommendation.reasons.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final reason in recommendation.reasons.take(3))
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: ZColors.primarySoft,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                child: Text(
                                  reason,
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: ZColors.ink),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      'Voir le profil',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: ZColors.primary),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

class _MagicOrb extends StatelessWidget {
  const _MagicOrb({
    required this.animation,
    required this.listening,
    required this.size,
    required this.label,
    this.onTap,
  });
  final Animation<double> animation;
  final bool listening;
  final double size;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, _) {
      final t = animation.value;
      final scale = 0.94 + t * 0.07 + (listening ? 0.03 * math.sin(t * math.pi * 8) : 0);
      return Transform.scale(
        scale: scale,
        child: Semantics(
          button: onTap != null,
          label: label,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    center: Alignment(-0.35, -0.42),
                    radius: 0.9,
                    colors: [Color(0xFFFFF3FA), Color(0xFFFF8DB6), Color(0xFFFD2B7B), Color(0xFF8B164F)],
                    stops: [0, 0.2, 0.58, 1],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: ZColors.primary.withValues(alpha: 0.28 + t * 0.18),
                      blurRadius: 25 + t * 16,
                      spreadRadius: 1,
                    ),
                    BoxShadow(
                      color: const Color(0xFFFF7158).withValues(alpha: 0.25),
                      blurRadius: 12,
                      offset: const Offset(5, 8),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: 18,
                      top: 15,
                      child: Container(
                        width: 20,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    Center(
                      child: Icon(
                        listening ? Icons.graphic_eq_rounded : Icons.auto_awesome_rounded,
                        size: size * 0.32,
                        color: Colors.white,
                      ),
                    ),
                    Positioned(
                      right: 5 + 4 * math.sin(t * math.pi * 2),
                      top: 20 + 6 * math.cos(t * math.pi * 2),
                      child: const Icon(Icons.circle, size: 8, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
