import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/confetti.dart';
import '../../core/l10n/l10n.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import 'chat_screen.dart';

class BirthdaysScreen extends StatefulWidget {
  const BirthdaysScreen({super.key});

  @override
  State<BirthdaysScreen> createState() => _BirthdaysScreenState();
}

class _BirthdaysScreenState extends State<BirthdaysScreen> {
  late Future<List<BirthdayMatch>> _birthdays;

  @override
  void initState() {
    super.initState();
    _birthdays = _load();
  }

  Future<List<BirthdayMatch>> _load() => Session.read(context).repo.birthdaysToday();

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _birthdays = next);
    await next;
  }

  Future<void> _sendGreeting(BirthdayMatch person) async {
    final match = MatchSummary(matchId: person.matchId, userId: person.userId, displayName: person.displayName);
    await Navigator.of(context).push(
      zRoute<void>(
        ChatScreen(
          match: match,
          prefilledMessage: context.s.birthdayGreetingDefault(person.displayName),
        ),
      ),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.s.birthdaysTitle)),
    body: FutureBuilder<List<BirthdayMatch>>(
      future: _birthdays,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(friendlyError(snapshot.error!), textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _refresh, child: Text(context.s.retry)),
                ],
              ),
            ),
          );
        }
        final birthdays = snapshot.data ?? const <BirthdayMatch>[];
        final list = RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom),
            children: birthdays.isEmpty
                ? [
                    const SizedBox(height: 88),
                    Icon(Icons.cake_outlined, size: 54, color: ZColors.brand.withValues(alpha: 0.8)),
                    const SizedBox(height: 16),
                    Text(
                      context.s.birthdaysEmptyTitle,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.s.birthdaysEmptyBody,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: ZColors.muted),
                    ),
                  ]
                : [
                    _BirthdayHeader(count: birthdays.length),
                    const SizedBox(height: 16),
                    for (var index = 0; index < birthdays.length; index++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: FadeSlideIn(
                          index: index,
                          child: _BirthdayCard(person: birthdays[index], onSend: () => _sendGreeting(birthdays[index])),
                        ),
                      ),
                  ],
          ),
        );
        if (birthdays.isEmpty) return list;
        // Jour de fête : une pluie de confettis passe une fois au-dessus de la liste.
        return Stack(
          children: [
            Positioned.fill(child: list),
            const Positioned.fill(child: ZConfetti()),
          ],
        );
      },
    ),
  );
}

/// Bandeau festif en tête de liste : dégradé de la marque, nombre d'anniversaires du jour.
class _BirthdayHeader extends StatelessWidget {
  const _BirthdayHeader({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: ZColors.brandGradient,
      borderRadius: BorderRadius.circular(22),
      boxShadow: const [BoxShadow(color: Color(0x33FA3976), blurRadius: 18, offset: Offset(0, 8))],
    ),
    child: Row(
      children: [
        const Text('🎉', style: TextStyle(fontSize: 34)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                count == 1 ? '1 anniversaire aujourd’hui' : '$count anniversaires aujourd’hui',
                style: GoogleFonts.sora(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              const SizedBox(height: 4),
              Text(
                'Un petit mot fait toujours plaisir. Souhaitez une belle journée 🎂',
                style: GoogleFonts.inter(fontSize: 13, height: 1.35, color: Colors.white.withValues(alpha: 0.92)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _BirthdayCard extends StatelessWidget {
  const _BirthdayCard({required this.person, required this.onSend});

  final BirthdayMatch person;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: ZColors.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: ZColors.line),
      boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, 4))],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const BirthdayBadge(size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person.displayName,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(context.s.birthdayToday(person.displayName), style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onSend,
          style: FilledButton.styleFrom(
            backgroundColor: ZColors.brand,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 46),
            shape: const StadiumBorder(),
          ),
          icon: const Icon(Icons.celebration_rounded, size: 20),
          label: Text(context.s.birthdayGreetingAction),
        ),
      ],
    ),
  );
}
