import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_tts/flutter_tts.dart' as tts;
import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../app.dart';
import '../../core/l10n/l10n.dart';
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
  final _voice = tts.FlutterTts();
  late final AnimationController _orb = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))
    ..repeat(reverse: true);
  List<DestinyRecommendation> _results = const [];
  bool _loading = false;
  bool _listening = false;
  bool _handlingTurn = false;
  int _turnCount = 0;
  String _currentTurn = '';
  final List<String> _dialogue = [];
  String? _error;
  String? _spokenReply;
  _MagicStep _step = _MagicStep.idle;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    unawaited(_speech.stop());
    unawaited(_voice.stop());
    _orb.dispose();
    _query.dispose();
    super.dispose();
  }

  Map<String, Object?> _criteriaFromQuery() {
    final text = _query.text.toLowerCase();
    final nearby =
        text.contains('près de moi') ||
        text.contains('pres de moi') ||
        text.contains('près de toi') ||
        text.contains('pres de toi') ||
        text.contains('proche de moi');
    final soon =
        text.contains('bientôt') ||
        text.contains('bientot') ||
        text.contains('prêt à se marier') ||
        text.contains('prete à se marier') ||
        text.contains('prêt(e) à se marier');
    final interests = <String>{};
    for (final interest in interestOptions) {
      if (text.contains(interest.toLowerCase())) interests.add(interest.toLowerCase());
    }
    return {'nearby': nearby, 'marriage_soon': soon, if (interests.isNotEmpty) 'interests': interests.take(5).toList()};
  }

  Future<void> _search() async {
    if (_loading || _query.text.trim().isEmpty) return;
    String? reply;
    setState(() {
      _loading = true;
      _error = null;
      _step = _MagicStep.searching;
    });
    try {
      final results = await Session.read(context).repo.destinyRecommendations(criteria: _criteriaFromQuery(), limit: 5);
      if (mounted) {
        setState(() => _results = results);
        reply = context.s.magicResultsReply(results.length, results.firstOrNull?.profile.displayName, false);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = friendlyError(error));
        reply = context.s.magicResultsReply(0, null, true);
      }
    } finally {
      if (mounted)
        setState(() {
          _loading = false;
          _listening = false;
          _step = _MagicStep.results;
        });
      if (mounted && reply != null) {
        setState(() => _spokenReply = reply);
        unawaited(_speakReply(reply!));
      }
    }
  }

  Future<void> _startWish() async {
    if (_loading) return;
    await _speech.stop();
    await _voice.stop();
    setState(() {
      _query.clear();
      _results = const [];
      _spokenReply = null;
      _error = null;
      _dialogue.clear();
      _turnCount = 0;
      _currentTurn = '';
      _handlingTurn = false;
      _step = _MagicStep.prompt;
    });
    await _speakAndListen(context.s.magicWelcomePrompt);
  }

  Future<void> _speakAndListen(String words) async {
    if (!mounted) return;
    await _speech.stop();
    await _voice.stop();
    try {
      await _voice.setLanguage(_voiceLocale);
      await _voice.awaitSpeakCompletion(true);
      await _voice.speak(words);
    } catch (_) {
      // La saisie vocale reste active si le téléphone ne possède pas de voix française.
    }
    if (mounted && !_loading) await _startListening();
  }

  String get _voiceLocale => LanguageScope.maybeOf(context)?.language == AppLanguage.en ? 'en-US' : 'fr-FR';

  Future<void> _speakReply(String words) async {
    try {
      await _voice.stop();
      await _voice.setLanguage(_voiceLocale);
      await _voice.awaitSpeakCompletion(true);
      await _voice.speak(words);
    } catch (_) {
      // Le bouton de lecture reste disponible même si aucune voix système n'est installée.
    }
  }

  Future<void> _startListening() async {
    if (_listening || _handlingTurn || _loading) return;
    final available = await _speech.initialize(
      onStatus: (status) {
        if (!mounted) return;
        setState(() {
          _listening = status == 'listening';
          if (status == 'listening') _step = _MagicStep.listening;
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
        localeId: _voiceLocale == 'en-US' ? 'en_US' : 'fr_FR',
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 4),
      ),
      onResult: (result) {
        if (!mounted || result.recognizedWords.isEmpty || _handlingTurn) return;
        _currentTurn = result.recognizedWords;
        if (result.finalResult) unawaited(_acceptVoiceTurn(result.recognizedWords));
      },
    );
  }

  Future<void> _acceptVoiceTurn(String words) async {
    final turn = words.trim();
    if (turn.isEmpty || _handlingTurn || !mounted) return;
    _handlingTurn = true;
    _turnCount++;
    _currentTurn = turn;
    _dialogue.add(turn);
    _query.text = _dialogue.join('. ');
    setState(() {
      _listening = false;
      _step = _MagicStep.prompt;
    });
    if (_turnCount < 2) {
      _handlingTurn = false;
      await _speakAndListen(
        context.s.magicFollowupPrompt,
      );
    } else {
      await _speech.stop();
      await _voice.stop();
      try {
        await _voice.setLanguage(_voiceLocale);
        await _voice.awaitSpeakCompletion(true);
        await _voice.speak(context.s.magicSearchingPrompt);
      } catch (_) {
        // La recherche continue même sans synthèse vocale.
      }
      if (mounted) await _search();
    }
    _handlingTurn = false;
  }

  Future<void> _tapOrb() async {
    if (_step == _MagicStep.idle || _step == _MagicStep.results) {
      await _startWish();
    } else if (_step == _MagicStep.listening) {
      await _speech.stop();
      if (_currentTurn.isNotEmpty) {
        await _acceptVoiceTurn(_currentTurn);
      } else {
        await _speakAndListen('Je t’écoute. Dis-moi ce que tu souhaites.');
      }
    }
  }

  void _newWish() {
    unawaited(_speech.stop());
    unawaited(_voice.stop());
    setState(() {
      _query.clear();
      _results = const [];
      _spokenReply = null;
      _error = null;
      _dialogue.clear();
      _currentTurn = '';
      _turnCount = 0;
      _handlingTurn = false;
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
    if (config['destiny_enabled'] == false) {
      return Scaffold(
        body: Center(
          child: InfoBanner(icon: Icons.lock_outline, text: context.s.magicUnavailable),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(animation), child: child),
          ),
          child: switch (_step) {
            _MagicStep.idle => _orbOnly(context.s.magicIdleTitle, false),
            _MagicStep.prompt => _orbOnly(context.s.magicPromptTitle, false),
            _MagicStep.listening => _orbOnly(context.s.magicListeningTitle, true),
            _MagicStep.searching => _orbOnly(context.s.magicSearchingTitle, true, key: const ValueKey('destiny-searching')),
            _MagicStep.results => _resultsView(),
          },
        ),
      ),
    );
  }

  Widget _orbOnly(String label, bool active, {Key? key}) => Center(
    key: key ?? ValueKey('destiny-orb-$label'),
    child: _MagicOrb(animation: _orb, listening: active, size: 250, label: label, onTap: _loading ? null : _tapOrb),
  );

  Widget _resultsView() => ListView(
    key: const ValueKey('destiny-results'),
    padding: const EdgeInsets.fromLTRB(18, 20, 18, 32),
    children: [
      if (_spokenReply != null)
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.auto_awesome_rounded)),
            title: Text(_spokenReply!),
            trailing: IconButton(
              tooltip: context.s.magicReplayReply,
              onPressed: () => unawaited(_speakReply(_spokenReply!)),
              icon: const Icon(Icons.volume_up_rounded),
            ),
          ),
        ),
      if (_spokenReply != null) const SizedBox(height: 10),
      if (_error != null)
        InfoBanner(icon: Icons.wifi_off_rounded, tone: BannerTone.warning, text: _error!)
      else if (_results.isEmpty)
        InfoBanner(icon: Icons.people_outline_rounded, text: context.s.magicNoProfiles)
      else
        for (final recommendation in _results) ...[
          _RecommendationCard(recommendation: recommendation, onTap: () => _openProfile(recommendation)),
          const SizedBox(height: 10),
        ],
      TextButton.icon(
        onPressed: _newWish,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: Text(context.s.magicNewWish),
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
      final pulse = 0.5 + 0.5 * math.sin(t * math.pi);
      return Semantics(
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
                    colors: [ZColor(0xFFFFF3FA), Color(0xFFFF8DB6), Color(0xFFFD2B7B), Color(0xFF8B164F)],
                    stops: [0, 0.2, 0.58, 1],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: ZColors.brand.withValues(alpha: 0.22 + pulse * 0.18),
                      blurRadius: 24 + pulse * 12,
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
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(
                      child: ModelViewer(
                        key: const ValueKey('zaya-destiny-3d-orb'),
                        src: 'assets/destiny/divination_orb.glb',
                        alt: 'Boule Destiny lumineuse en 3D',
                        backgroundColor: Colors.transparent,
                        ar: false,
                        autoRotate: true,
                        autoRotateDelay: 0,
                        rotationPerSecond: '18deg',
                        cameraControls: false,
                        disableZoom: true,
                        disablePan: true,
                        autoPlay: true,
                        animationName: 'tick',
                        cameraOrbit: '0deg 75deg 110%',
                        fieldOfView: '30deg',
                        debugLogging: false,
                      ),
                    ),
                    Positioned(
                      left: 18,
                      top: 15,
                      child: IgnorePointer(
                        child: Container(
                          width: 20,
                          height: 10,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 5 + 4 * math.sin(t * math.pi * 2),
                      top: 20 + 6 * math.cos(t * math.pi * 2),
                      child: IgnorePointer(
                        child: Icon(
                          listening ? Icons.graphic_eq_rounded : Icons.auto_awesome_rounded,
                          size: size * 0.11,
                          color: Colors.white.withValues(alpha: 0.88),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    },
  );
}
