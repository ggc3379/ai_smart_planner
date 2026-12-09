import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_group_planner/cloud_data.dart';
import 'package:smart_group_planner/components.dart';
import 'package:smart_group_planner/screens/schedule_screen.dart';
import 'package:smart_group_planner/google_services.dart';
import 'package:smart_group_planner/main.dart';
import 'package:smart_group_planner/screens/meeting_poll.dart';
import 'package:smart_group_planner/models.dart';
import 'package:smart_group_planner/store.dart';

void main() {
  final day = DateTime(2026, 12, 10);
  PlannerStore createStore() {
    final store = PlannerStore(
      now: day,
      account: Person(id: PlannerStore.meId, name: 'Test user', code: 'owner'),
    );
    store.people['friend'] = Person(
      id: 'friend',
      name: 'Test friend',
      code: 'friend',
    );
    store.friendIds.add('friend');
    return store;
  }

  List<TimeSuggestion> options() => [
    for (final start in [600, 660, 720])
      readOption(timeData(day, start, start + 45)),
  ];

  testWidgets('short overlapping week blocks fit at enlarged text size', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
            child: SizedBox(
              width: 360,
              child: WeekGrid(
                weekStart: startOfWeek(day),
                endHour: 10,
                blocks: [
                  for (final minutes in [10, 30, 60])
                    GridBlock(
                      dayIndex: 0,
                      startMinute: 510,
                      endMinute: 510 + minutes,
                      label: '긴 제목의 팀 프로젝트 일정',
                      tone: toneForTitle('팀 프로젝트'),
                      icon: Icons.event,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('weekly schedule list shows dates and one-off events', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1150, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = createStore();
    store.addEvent(
      title: '월요일 회의',
      date: startOfWeek(day),
      kind: ScheduleKind.fixed,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MyScheduleScreen(store: store)),
      ),
    );
    expect(find.text('12월 7일 (월)'), findsOneWidget);
    expect(find.text('월요일 회의'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping candidates ranks them without displaying scores', (
    tester,
  ) async {
    final store = createStore();
    final group = store.createGroup('Group', '', {'friend'});
    final candidates = options();
    final poll = store.createPoll(group, 'Meeting', candidates)!;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () =>
                  openMeetingPoll(context, store, group.id, poll.id),
              child: const Text('Open poll'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open poll'));
    await tester.pumpAndSettle();
    for (final index in [2, 0, 1, 0]) {
      await tester.tap(find.text(pollOptionLabel(candidates[index])));
      await tester.pumpAndSettle();
    }
    expect(find.text('1순위'), findsOneWidget);
    expect(find.text('2순위'), findsOneWidget);
    expect(find.text('3순위'), findsNothing);
    expect(find.textContaining(RegExp(r'\d점')), findsNothing);
    final submit = find.text('투표 제출');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(poll.ballots[PlannerStore.meId], [2, 1]);
  });

  testWidgets('opens planner without login and offers connection in settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      GroupPlannerApp(
        store: createStore(),
        accountConnection: const Text('Google 계정 연결'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Google 계정 연결'), findsNothing);
    await tester.tap(find.text('친구'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('설정에서 계정 연결'));
    await tester.pumpAndSettle();
    expect(find.text('Google 계정 연결'), findsOneWidget);
    expect(find.text('Google 캘린더 가져오기'), findsNothing);
  });

  test('ranked vote scores 3, 2, 1 and abstention adds zero', () async {
    final store = createStore();
    final friend = store.friends.first;
    final group = store.createGroup('Group', '', {friend.id});
    final poll = store.createPoll(group, 'Meeting', options())!;
    expect(await store.vote(group, poll, [0, 0]), isFalse);
    expect(await store.vote(group, poll, [3]), isFalse);
    poll.ballots[friend.id] = [2, 0, 1];
    expect(await store.vote(group, poll, [0, 1, 2]), isTrue);
    expect(poll.scores, [5, 3, 4]);
    expect(poll.selectedOption, 0);
    expect(
      store.busyFor(friend.id, day).any((slot) => slot.groupId == group.id),
      isTrue,
    );
    expect(await store.vote(group, poll, []), isFalse);
  });

  test(
    'scheduled polls stay open until their deadline and count partial turnout',
    () async {
      final store = createStore();
      final group = store.createGroup('Group', '', {'friend'});
      final deadline = day.add(const Duration(hours: 1));
      final poll = store.createPoll(
        group,
        'Meeting',
        options(),
        deadline: deadline,
      )!;
      expect(await store.vote(group, poll, [2]), isTrue);
      expect(await store.vote(group, poll, [1]), isTrue);
      expect(group.meetings, isEmpty);
      expect(await store.finishPoll(group, poll, 1), isFalse);
      final finishedStore = PlannerStore(
        now: deadline,
        account: Person(
          id: PlannerStore.meId,
          name: 'Test user',
          code: 'owner',
        ),
      );
      final saved = readGroup(group.id, groupData(group, 'owner'), 'owner');
      finishedStore.groups.add(saved);
      final closedPoll = saved.polls.single;
      expect(closedPoll.deadline!.isAtSameMomentAs(deadline), isTrue);
      expect(await finishedStore.vote(saved, closedPoll, [0]), isFalse);
      await finishedStore.settlePollDeadlines();
      expect(closedPoll.selectedOption, 1);
      expect(saved.meetings.single.startMinute, 660);
      await finishedStore.settlePollDeadlines();
      expect(saved.meetings.length, 1);
    },
  );

  test('deadline without ballots does not select a meeting', () async {
    final store = createStore();
    final group = store.createGroup('Group', '', {});
    final poll = store.createPoll(
      group,
      'Meeting',
      options(),
      deadline: day.add(const Duration(minutes: 1)),
    )!;
    final deadline = poll.deadline!;
    expect(poll.acceptsVotesAt(deadline), isFalse);
    expect(poll.readyAt(deadline), isFalse);
  });

  test('all indifferent creates a tie without confirming a meeting', () async {
    final store = createStore();
    final group = store.createGroup('Group', '', {});
    final poll = store.createPoll(group, '', options())!;
    expect(await store.vote(group, poll, []), isTrue);
    expect(poll.scores, [0, 0, 0]);
    expect(poll.winners, [0, 1, 2]);
    expect(group.meetings, isEmpty);
    expect(await store.finishPoll(group, poll, 1), isTrue);
    expect(group.meetings.single.startMinute, 660);
  });

  test('group codec remaps voters and owner for both accounts', () {
    final store = createStore();
    final friend = store.friends.first;
    final group = store.createGroup('Group', '', {friend.id});
    final poll = store.createPoll(group, 'Meeting', options())!;
    poll.ballots[PlannerStore.meId] = [1];
    final remote = readGroup(group.id, groupData(group, 'owner'), friend.id);
    expect(remote.ownerId, 'owner');
    expect(remote.polls.single.voterIds, {'owner', PlannerStore.meId});
    expect(remote.polls.single.scores, [0, 3, 0]);
  });

  test('edits keep schedule and meeting identity', () {
    final store = createStore();
    store.addEvent(title: 'Before', date: day, kind: ScheduleKind.fixed);
    final original = store
        .eventsOf(PlannerStore.meId)
        .firstWhere((e) => e.title == 'Before');
    store.addEvent(
      title: 'After',
      date: day,
      kind: ScheduleKind.flexible,
      replacing: original,
    );
    final edited = store
        .eventsOf(PlannerStore.meId)
        .singleWhere((e) => e.id == original.id);
    expect(edited.title, 'After');
    expect(edited.kind, ScheduleKind.flexible);
    final group = store.createGroup('Group', '', {});
    final meeting = store.confirmMeeting(group, 'Before', options()[0]);
    store.confirmMeeting(group, 'After', options()[1], replacing: meeting);
    expect(group.meetings.single.id, meeting.id);
    expect(group.meetings.single.startMinute, 660);
  });

  test(
    'Google all-day import honors its exclusive end and can be refreshed',
    () {
      final event = {
        'id': 'source',
        'summary': 'Travel',
        'start': {'date': '2026-12-09'},
        'end': {'date': '2026-12-11'},
      };
      final imported = googleEventSegments(
        event,
        day,
        day.add(const Duration(days: 3)),
      ).toList();
      expect(imported.single.date, day);
      expect(imported.single.effectiveEnd, 1440);
      final store = createStore();
      store.replaceGoogleEvents(imported);
      store.replaceGoogleEvents(imported);
      expect(
        store.eventsOf(PlannerStore.meId).where(store.isGoogleEvent).length,
        1,
      );
      store.replaceGoogleEvents([]);
      expect(
        store.eventsOf(PlannerStore.meId).where(store.isGoogleEvent),
        isEmpty,
      );
    },
  );

  test('edited Google events persist through storage and refresh', () {
    final store = createStore();
    final imported = CalendarEvent(
      id: 'google:meeting',
      ownerId: PlannerStore.meId,
      title: 'Imported',
      date: day,
      kind: ScheduleKind.fixed,
    );
    store.replaceGoogleEvents([imported]);
    final movedDate = day.add(const Duration(days: 1));
    store.addEvent(
      title: 'Edited',
      date: movedDate,
      kind: ScheduleKind.flexible,
      startMinute: 600,
      endMinute: 660,
      replacing: imported,
    );
    final saved = store.events.single;
    final restored = readEvent(
      PlannerStore.meId,
      eventData(saved, saved.title),
    );
    store.events[0] = restored;
    store.replaceGoogleEvents([imported]);
    final result = store.events.single;
    expect(result.id, imported.id);
    expect(result.title, 'Edited');
    expect(result.date, movedDate);
    expect(result.kind, ScheduleKind.flexible);
    expect(result.startMinute, 600);
    expect(result.endMinute, 660);
    store.replaceGoogleEvents([]);
    expect(store.events, isEmpty);
  });

  test(
    'device schedule merge keeps existing and overlapping account events',
    () {
      Data event(String id, String title) => eventData(
        CalendarEvent(
          id: id,
          ownerId: PlannerStore.meId,
          title: title,
          date: day,
          kind: ScheduleKind.fixed,
          startMinute: 600,
          endMinute: 660,
        ),
        title,
      );
      final account = {
        'events': [event('account', 'Existing'), event('same', 'Cloud edit')],
      };
      final local = {
        'events': [
          event('same', 'Old copy'),
          event('local', 'Device'),
          event('blank', '  '),
        ],
      };
      expect(mergeLocalSchedules(account, {}), isNull);
      final merged = mergeLocalSchedules(account, local)!;
      expect(records(merged['events']).map((e) => e['title']), [
        'Existing',
        'Cloud edit',
        'Device',
      ]);
      expect(mergeLocalSchedules(merged, local), isNull);
      final afterDeletion = {
        ...merged,
        'events': [event('account', 'Existing'), event('same', 'Cloud edit')],
      };
      expect(mergeLocalSchedules(afterDeletion, local), isNull);
    },
  );
}
