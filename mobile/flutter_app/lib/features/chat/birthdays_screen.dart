import 'package:material_ui/material_ui.dart';

import '../../app.dart';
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
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom),
            children: birthdays.isEmpty
                ? [
                    const SizedBox(height: 88),
                    Icon(Icons.cake_outlined, size: 54, color: ZColors.primary.withValues(alpha: 0.8)),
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
      },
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
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const CircleAvatar(
              backgroundColor: ZColors.primarySoft,
              child: Icon(Icons.cake_rounded, color: ZColors.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(person.displayName, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 3),
                  Text(context.s.birthdayToday(person.displayName), style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onSend,
          icon: const Icon(Icons.celebration_outlined),
          label: Text(context.s.birthdayGreetingAction),
        ),
      ],
    ),
  );
}
