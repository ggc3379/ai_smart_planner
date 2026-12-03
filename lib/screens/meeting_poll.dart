import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../widgets.dart';

String pollOptionLabel(TimeSuggestion option) =>
    '${formatDate(option.date, weekday: true)} · ${formatTimeRange(option.startMinute, option.endMinute)}';

String pollDeadlineLabel(DateTime deadline) {
  final local = deadline.toLocal();
  return '${local.year}. ${local.month}. ${local.day}. ${formatTime(local.hour * 60 + local.minute)} 마감';
}

void openMeetingPoll(
  BuildContext context,
  PlannerStore store,
  String groupId,
  String pollId,
) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _PollPage(store: store, groupId: groupId, pollId: pollId),
    ),
  );
}

class _PollPage extends StatefulWidget {
  const _PollPage({
    required this.store,
    required this.groupId,
    required this.pollId,
  });
  final PlannerStore store;
  final String groupId;
  final String pollId;

  @override
  State<_PollPage> createState() => _PollPageState();
}

class _PollPageState extends State<_PollPage> {
  List<int>? draft;
  bool? draftIndifferent;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final store = widget.store;
      final group = store.myGroups
          .where((group) => group.id == widget.groupId)
          .firstOrNull;
      final poll = group?.polls
          .where((poll) => poll.id == widget.pollId)
          .firstOrNull;
      if (group == null || poll == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('투표를 찾을 수 없어요.')),
        );
      }
      final saved = poll.ballots[PlannerStore.meId];
      final ranks = draft ??= [...?saved];

      final indifferent = draftIndifferent ?? (saved?.isEmpty == true);
      final canVote =
          poll.acceptsVotesAt(store.now) &&
          poll.voterIds.contains(PlannerStore.meId);
      final displayedRanks = canVote ? ranks : (saved ?? const <int>[]);

      return Scaffold(
        appBar: AppBar(title: Text(poll.title)),
        body: PageBody(
          children: [
            Text('${poll.ballots.length}/${poll.voterIds.length}명 투표'),
            if (poll.deadline case final deadline?)
              Text(pollDeadlineLabel(deadline)),
            if (!poll.closed && poll.expiredAt(store.now))
              Text(poll.readyAt(store.now) ? '투표 마감' : '제출된 투표 없이 마감됐어요.'),
            if (poll.selectedOption case final selected?)
              Text('확정 · ${pollOptionLabel(poll.options[selected])}'),
            if (canVote) const Text('원하는 날짜와 시간을 순서대로 누르세요. 다시 누르면 선택이 해제됩니다.'),
            for (var i = 0; i < poll.options.length; i++)
              ListTile(
                title: Text(pollOptionLabel(poll.options[i])),
                selected: displayedRanks.contains(i),
                trailing: displayedRanks.contains(i)
                    ? Pill('${displayedRanks.indexOf(i) + 1}순위')
                    : canVote
                    ? const Icon(Icons.radio_button_unchecked)
                    : null,
                onTap: canVote
                    ? () {
                        if (!ranks.contains(i) && ranks.length >= 3) {
                          showMessage(context, '후보는 최대 3개까지 선택할 수 있어요.');
                          return;
                        }
                        setState(() {
                          draftIndifferent = false;
                          if (!ranks.remove(i)) ranks.add(i);
                        });
                      }
                    : null,
              ),
            if (canVote) ...[
              SwitchListTile(
                title: const Text('상관없음'),
                value: indifferent,
                onChanged: (value) => setState(() {
                  draftIndifferent = value;
                  if (value) ranks.clear();
                }),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: !indifferent && ranks.isEmpty
                    ? null
                    : () async {
                        try {
                          final accepted = await store.vote(
                            group,
                            poll,
                            indifferent ? const [] : List.of(ranks),
                          );
                          if (context.mounted) {
                            showMessage(
                              context,
                              accepted ? '투표를 제출했어요.' : '투표 접수가 종료됐어요.',
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            showMessage(context, '투표를 저장하지 못했어요. 다시 시도해 주세요.');
                          }
                        }
                      },
                child: const Text('투표 제출'),
              ),
            ],
            if (group.ownerId == PlannerStore.meId &&
                poll.readyAt(store.now) &&
                !poll.closed &&
                poll.winners.length > 1) ...[
              const SizedBox(height: 16),
              const Text('공동 1위입니다. 아래 후보 중 하나를 확정해 주세요.'),
              for (final option in poll.winners)
                OutlinedButton(
                  onPressed: () async {
                    try {
                      await store.finishPoll(group, poll, option);
                    } catch (_) {
                      if (context.mounted) {
                        showMessage(context, '모임을 확정하지 못했어요. 다시 시도해 주세요.');
                      }
                    }
                  },
                  child: Text(pollOptionLabel(poll.options[option])),
                ),
            ],
          ],
        ),
      );
    },
  );
}
