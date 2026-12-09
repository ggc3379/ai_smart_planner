import 'models.dart';
import 'store.dart';

typedef Data = Map<String, dynamic>;

Data personData(Person p) => {
  'name': p.name,
  'code': p.code,
  'days': p.preferredDays.toList(),
  'start': p.preferredStart,
  'end': p.preferredEnd,
  'share': p.shareDetails,
  'status': p.statusMessage,
};

Person readPerson(String id, Data d) => Person(
  id: id,
  name: d['name'] as String,
  code: d['code'] as String,
  preferredDays: (d['days'] as List).cast<int>().toSet(),
  preferredStart: d['start'] as int,
  preferredEnd: d['end'] as int,
  shareDetails: d['share'] as bool,
  statusMessage: d['status'] as String,
);

Data weeklyData(WeeklyBlock b, String title) => {
  'id': b.id,
  'title': title,
  'weekday': b.weekday,
  'start': b.startMinute,
  'end': b.endMinute,
  'kind': b.kind.name,
};

WeeklyBlock readWeekly(String owner, Data d) => WeeklyBlock(
  id: d['id'] as String,
  ownerId: owner,
  title: d['title'] as String,
  weekday: d['weekday'] as int,
  startMinute: d['start'] as int,
  endMinute: d['end'] as int,
  kind: ScheduleKind.values.byName(d['kind'] as String),
);

Data eventData(CalendarEvent e, String title) => {
  'id': e.id,
  'title': title,
  'date': e.date.toIso8601String(),
  'last': e.endDate.toIso8601String(),
  'allDay': e.allDay,
  'yearly': e.repeatYearly,
  if (e.googleEdited) 'googleEdited': true,
  'start': e.startMinute,
  'end': e.endMinute,
  'kind': e.kind.name,
};

CalendarEvent readEvent(String owner, Data d) => CalendarEvent(
  id: d['id'] as String,
  ownerId: owner,
  title: d['title'] as String,
  date: DateTime.parse(d['date'] as String),
  endDate: DateTime.parse(d['last'] as String),
  allDay: d['allDay'] as bool,
  repeatYearly: d['yearly'] as bool,
  googleEdited: d['googleEdited'] == true,
  startMinute: d['start'] as int,
  endMinute: d['end'] as int,
  kind: ScheduleKind.values.byName(d['kind'] as String),
);

List<Data> records(dynamic value) => (value as List? ?? const [])
    .map((record) => Data.from(record as Map))
    .toList();

/// Appends device schedules once per account. The account copy wins by ID.
Data? mergeLocalSchedules(Data account, Data local) {
  final importedIds = (account['importedLocalScheduleIds'] as List? ?? const [])
      .whereType<String>()
      .toSet();
  final updated = <String, dynamic>{...account};
  var changed = false;
  for (final field in ['weekly', 'events']) {
    final entries = records(account[field]);
    final knownIds = entries.map((entry) => entry['id']).toSet();
    for (final entry in records(local[field])) {
      final id = entry['id'] as String;
      final title = entry['title'] as String;
      if (title.trim().isEmpty || !importedIds.add(id)) continue;
      changed = true;
      if (knownIds.add(id)) entries.add(entry);
    }
    updated[field] = entries;
  }
  if (!changed) return null;
  updated['importedLocalScheduleIds'] = importedIds.toList();
  return updated;
}

Data timeData(DateTime date, int start, int end) => {
  'date': date.toIso8601String(),
  'start': start,
  'end': end,
};

TimeSuggestion readOption(Data d) => TimeSuggestion(
  date: DateTime.parse(d['date'] as String),
  startMinute: d['start'] as int,
  endMinute: d['end'] as int,
  score: 0,
  availableNames: const [],
  unavailableNames: const [],
  flexibleConflicts: const [],
  outsideTimeNames: const [],
  outsideDayNames: const [],
  markerNames: const [],
);

String accountId(String id, String uid) => id == PlannerStore.meId ? uid : id;
String localId(String id, String uid) => id == uid ? PlannerStore.meId : id;

Data groupData(PlannerGroup group, String uid) => {
  'owner': accountId(group.ownerId, uid),
  'name': group.name,
  'description': group.description,
  'color': group.colorValue,
  'members': group.memberIds.map((id) => accountId(id, uid)).toList(),
  'meetings': [
    for (final meeting in group.meetings)
      {
        'id': meeting.id,
        'title': meeting.title,
        ...timeData(meeting.date, meeting.startMinute, meeting.endMinute),
      },
  ],
  'polls': {
    for (final poll in group.polls)
      poll.id: {
        'title': poll.title,
        'voters': poll.voterIds.map((id) => accountId(id, uid)).toList(),
        'options': [
          for (final o in poll.options)
            timeData(o.date, o.startMinute, o.endMinute),
        ],
        'ballots': {
          for (final b in poll.ballots.entries) accountId(b.key, uid): b.value,
        },
        'selected': poll.selectedOption,
        if (poll.deadline case final deadline?)
          'deadlineMs': deadline.millisecondsSinceEpoch,
      },
  },
};

PlannerGroup readGroup(String id, Data d, String uid) {
  final group = PlannerGroup(
    id: id,
    name: d['name'] as String,
    description: d['description'] as String,
    ownerId: localId(d['owner'] as String, uid),
    memberIds: (d['members'] as List)
        .cast<String>()
        .map((id) => localId(id, uid))
        .toList(),
    colorValue: d['color'] as int,
  );
  for (final m in records(d['meetings'])) {
    group.meetings.add(
      GroupMeeting(
        id: m['id'] as String,
        groupId: id,
        title: m['title'] as String,
        date: DateTime.parse(m['date'] as String),
        startMinute: m['start'] as int,
        endMinute: m['end'] as int,
      ),
    );
  }
  for (final entry in Data.from(d['polls'] as Map? ?? {}).entries) {
    final p = Data.from(entry.value as Map);
    final poll = MeetingPoll(
      id: entry.key,
      title: p['title'] as String,
      options: records(p['options']).map(readOption).toList(),
      voterIds: (p['voters'] as List)
          .cast<String>()
          .map((id) => localId(id, uid))
          .toSet(),
      selectedOption: p['selected'] as int?,
      deadline: p['deadlineMs'] is int
          ? DateTime.fromMillisecondsSinceEpoch(
              p['deadlineMs'] as int,
              isUtc: true,
            )
          : null,
    );
    for (final b in Data.from(p['ballots'] as Map).entries) {
      poll.ballots[localId(b.key, uid)] = (b.value as List).cast<int>();
    }
    group.polls.add(poll);
  }
  return group;
}
