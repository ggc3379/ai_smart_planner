import 'package:flutter/foundation.dart';

import 'ai_assistant.dart';
import 'models.dart';
import 'recommender.dart';

/// 앱 전체 데이터를 관리하는 저장소.
///
/// 개인 일정과 그룹 추천에 사용하는 상태와 로직을 관리한다.
class PlannerStore extends ChangeNotifier {
  PlannerStore({
    DateTime? now,
    ScheduleAssistant? assistant,
    required Person account,
  }) : _fixedTime = now {
    this.assistant = assistant ?? LocalScheduleAssistant(clock: () => this.now);
    people[meId] = account;
  }

  String? get syncError => null;
  bool get signedIn => false;
  bool get supportsPush => false;
  Future<bool> enablePush() async => false;
  Future<void> signOut() async {}
  Future<void> syncGoogleCalendar() async {}

  static const meId = 'me';

  final DateTime? _fixedTime;

  /// 자연어 입력 해석 담당 (AI 교체 지점)
  late final ScheduleAssistant assistant;
  final Map<String, Person> people = {};
  final List<WeeklyBlock> weeklyBlocks = [];
  final List<CalendarEvent> events = [];
  final List<PlannerGroup> groups = [];
  final Set<String> friendIds = {};
  final List<String> incomingRequests = [];
  final Set<String> outgoingRequests = {};

  int _counter = 0;
  final _sessionId = DateTime.now().microsecondsSinceEpoch;
  String _id(String prefix) => '${prefix}_${_sessionId}_${_counter++}';

  DateTime get now => _fixedTime ?? DateTime.now();
  DateTime get today => justDate(now);
  Person get me => people[meId]!;

  Person? person(String id) => people[id];
  String nameOf(String id) => id == meId ? '나' : (people[id]?.name ?? '알 수 없음');

  // -------------------------------------------------------------------------
  // 내 정보 · 개인화 설정
  // -------------------------------------------------------------------------

  void savePersonalData() {}
  void saveGroup(PlannerGroup group) {}
  void removeCloudGroup(PlannerGroup group) {}

  void updateMyProfile({
    String? name,
    Set<int>? preferredDays,
    int? preferredStart,
    int? preferredEnd,
    bool? shareDetails,
    String? statusMessage,
  }) {
    final p = me;
    if (name != null && name.trim().isNotEmpty) p.name = name.trim();
    if (preferredDays != null) p.preferredDays = {...preferredDays};
    if (preferredStart != null) p.preferredStart = preferredStart;
    if (preferredEnd != null) p.preferredEnd = preferredEnd;
    if (shareDetails != null) p.shareDetails = shareDetails;
    if (statusMessage != null) p.statusMessage = statusMessage.trim();
    savePersonalData();
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // 주간 시간표 · 월간 이벤트 (Create / Delete)
  // -------------------------------------------------------------------------

  void addWeeklyBlocks({
    required String title,
    required Set<int> weekdays,
    required int startMinute,
    required int endMinute,
    required ScheduleKind kind,
    WeeklyBlock? replacing,
  }) {
    if (replacing != null) {
      weeklyBlocks.removeWhere(
        (b) => b.id == replacing.id && b.ownerId == meId,
      );
    }
    for (final day in weekdays) {
      weeklyBlocks.add(
        WeeklyBlock(
          id:
              replacing != null &&
                  day ==
                      (weekdays.contains(replacing.weekday)
                          ? replacing.weekday
                          : weekdays.first)
              ? replacing.id
              : _id('weekly'),
          ownerId: meId,
          title: title.trim(),
          weekday: day,
          startMinute: startMinute,
          endMinute: endMinute,
          kind: kind,
        ),
      );
    }
    savePersonalData();
    notifyListeners();
  }

  void removeWeeklyBlock(WeeklyBlock block) {
    weeklyBlocks.removeWhere((b) => b.id == block.id);
    savePersonalData();
    notifyListeners();
  }

  void addEvent({
    required String title,
    required DateTime date,
    required ScheduleKind kind,
    bool allDay = false,
    int startMinute = 0,
    int endMinute = 1440,
    bool repeatYearly = false,
    DateTime? endDate,
    CalendarEvent? replacing,
  }) {
    final event = CalendarEvent(
      id: replacing?.id ?? _id('event'),
      googleEdited: replacing != null && isGoogleEvent(replacing),
      ownerId: meId,
      title: title.trim(),
      date: justDate(date),
      kind: kind,
      allDay: allDay,
      startMinute: startMinute,
      endMinute: endMinute,
      repeatYearly: repeatYearly,
      endDate: endDate == null ? null : justDate(endDate),
    );
    final index = events.indexWhere(
      (e) => e.id == replacing?.id && e.ownerId == meId,
    );
    if (index < 0) {
      events.add(event);
    } else {
      events[index] = event;
    }
    savePersonalData();
    notifyListeners();
  }

  void replaceGoogleEvents(Iterable<CalendarEvent> imported) {
    final edits = {
      for (final event in events)
        if (event.ownerId == meId && isGoogleEvent(event) && event.googleEdited)
          event.id: event,
    };
    final updated = imported.map((event) => edits[event.id] ?? event).toList();
    events.removeWhere(
      (event) => event.ownerId == meId && event.id.startsWith('google:'),
    );
    events.addAll(updated);
    savePersonalData();
    notifyListeners();
  }

  bool isGoogleEvent(CalendarEvent event) => event.id.startsWith('google:');

  void removeEvent(CalendarEvent event) {
    if (isGoogleEvent(event)) return;
    events.removeWhere((e) => e.id == event.id);
    savePersonalData();
    notifyListeners();
  }

  List<WeeklyBlock> weeklyBlocksOf(String personId) =>
      weeklyBlocks.where((b) => b.ownerId == personId).toList()..sort((a, b) {
        final byDay = a.weekday.compareTo(b.weekday);
        return byDay != 0 ? byDay : a.startMinute.compareTo(b.startMinute);
      });

  List<CalendarEvent> eventsOf(String personId, {DateTime? month}) {
    final list = events.where((e) => e.ownerId == personId).where((e) {
      if (month == null) return true;
      final first = DateTime(month.year, month.month, 1);
      final last = DateTime(month.year, month.month + 1, 0);
      if (e.repeatYearly) {
        return List.generate(
          last.day,
          (i) => DateTime(first.year, first.month, i + 1),
        ).any(e.occursOn);
      }
      return !e.endDate.isBefore(first) && !e.date.isAfter(last);
    }).toList();
    list.sort((a, b) {
      final byDay = a.date.day.compareTo(b.date.day);
      return byDay != 0 ? byDay : a.effectiveStart.compareTo(b.effectiveStart);
    });
    return list;
  }

  /// 한 사람의 특정 날짜 일정을 모두 모은다. 추천 알고리즘과 화면이 함께 사용한다.
  List<BusySlot> busyFor(
    String personId,
    DateTime date, {
    String? excludingMeetingId,
  }) {
    final day = justDate(date);
    final result = <BusySlot>[];
    for (final b in weeklyBlocks) {
      if (b.ownerId == personId && b.weekday == day.weekday) {
        result.add(
          BusySlot(
            ownerId: personId,
            title: b.title,
            date: day,
            startMinute: b.startMinute,
            endMinute: b.endMinute,
            kind: b.kind,
            source: BusySource.weekly,
            sourceId: b.id,
          ),
        );
      }
    }
    for (final e in events) {
      if (e.ownerId == personId && e.occursOn(day)) {
        result.add(
          BusySlot(
            ownerId: personId,
            title: e.title,
            date: day,
            startMinute: e.effectiveStart,
            endMinute: e.effectiveEnd,
            kind: e.kind,
            source: BusySource.event,
            sourceId: e.id,
          ),
        );
      }
    }
    for (final g in groups) {
      if (!g.memberIds.contains(personId)) continue;
      for (final m in g.meetings) {
        if (m.id != excludingMeetingId && sameDate(m.date, day)) {
          result.add(
            BusySlot(
              ownerId: personId,
              title: '${g.name} · ${m.title}',
              date: day,
              startMinute: m.startMinute,
              endMinute: m.endMinute,
              kind: ScheduleKind.fixed,
              source: BusySource.meeting,
              sourceId: m.id,
              groupId: g.id,
              groupColor: g.color,
            ),
          );
        }
      }
    }
    result.sort((a, b) => a.startMinute.compareTo(b.startMinute));
    return result;
  }

  /// 공개 설정을 반영한 일정 제목. 비공개 친구의 일정은 "바쁨"으로 보인다.
  String visibleTitle(BusySlot slot) {
    if (slot.ownerId == meId) return slot.title;
    if (slot.source == BusySource.meeting &&
        (groupById(slot.groupId ?? '')?.memberIds.contains(meId) ?? false)) {
      return slot.title;
    }
    final owner = people[slot.ownerId];
    if (owner == null || owner.shareDetails) return slot.title;
    return slot.kind == ScheduleKind.marker ? '일정 있음' : '바쁨';
  }

  // -------------------------------------------------------------------------
  // 친구
  // -------------------------------------------------------------------------

  List<Person> get friends {
    final list = friendIds.map((id) => people[id]).whereType<Person>().toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  Future<void> ensureFriendCode() async {}

  Future<List<Person>> findUsers(String query) async => searchUsers(query);

  bool isFriend(String id) => friendIds.contains(id);

  /// 이름 또는 친구 코드로 사용자 검색 (나와 이미 친구인 사람 제외)
  List<Person> searchUsers(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    return people.values
        .where(
          (p) =>
              p.id != meId &&
              !friendIds.contains(p.id) &&
              (p.name.toLowerCase().contains(q) ||
                  p.code.toLowerCase().contains(q)),
        )
        .toList();
  }

  Future<void> sendFriendRequest(String id) async {
    outgoingRequests.add(id);
    notifyListeners();
  }

  Future<void> acceptRequest(String id) async {
    incomingRequests.remove(id);
    friendIds.add(id);
    notifyListeners();
  }

  Future<void> declineRequest(String id) async {
    incomingRequests.remove(id);
    notifyListeners();
  }

  Future<void> removeFriend(String id) async {
    friendIds.remove(id);
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // 그룹
  // -------------------------------------------------------------------------

  List<PlannerGroup> get myGroups =>
      groups.where((g) => g.memberIds.contains(meId)).toList();

  PlannerGroup? groupById(String id) {
    for (final g in groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  PlannerGroup createGroup(
    String name,
    String description,
    Set<String> memberIds,
  ) {
    final group = PlannerGroup(
      id: _id('group'),
      name: name.trim(),
      description: description.trim(),
      memberIds: [meId, ...memberIds.where((id) => id != meId)],
      colorValue: groupPalette[groups.length % groupPalette.length],
    );
    groups.add(group);
    saveGroup(group);
    notifyListeners();
    return group;
  }

  void addMembers(PlannerGroup group, Iterable<String> ids) {
    group = groupById(group.id) ?? group;
    for (final id in ids) {
      if (!group.memberIds.contains(id)) group.memberIds.add(id);
    }
    saveGroup(group);
    notifyListeners();
  }

  void updateGroup(PlannerGroup group, String name, String description) {
    group = groupById(group.id) ?? group;
    group.name = name.trim();
    group.description = description.trim();
    saveGroup(group);
    notifyListeners();
  }

  void removeMember(PlannerGroup group, String id) {
    group = groupById(group.id) ?? group;
    if (group.ownerId == meId && id != meId && group.memberIds.remove(id)) {
      for (final poll in group.polls.where((poll) => !poll.closed)) {
        poll.voterIds.remove(id);
        poll.ballots.remove(id);
        if (!signedIn && poll.readyAt(now) && poll.winners.length == 1) {
          finishPoll(group, poll, poll.winners.single);
        }
      }
      saveGroup(group);
      notifyListeners();
    }
  }

  void leaveGroup(PlannerGroup group) {
    group = groupById(group.id) ?? group;
    if (group.ownerId == meId && group.memberIds.length > 1) return;
    group.memberIds.remove(meId);
    if (group.memberIds.isEmpty) {
      deleteGroup(group);
      return;
    }
    saveGroup(group);
    notifyListeners();
  }

  void deleteGroup(PlannerGroup group) {
    removeCloudGroup(group);
    groups.removeWhere((g) => g.id == group.id);
    notifyListeners();
  }

  List<Person> membersOf(PlannerGroup group) =>
      group.memberIds.map((id) => people[id]).whereType<Person>().toList();

  /// 그룹 멤버 중 해당 시간에 고정 일정이 있는 사람 수 (그룹 주간 현황판용)
  List<BusySlot> groupBusyAt(
    PlannerGroup group,
    DateTime date,
    int start,
    int end,
  ) {
    final result = <BusySlot>[];
    for (final id in group.memberIds) {
      for (final slot in busyFor(id, date)) {
        if (slot.kind == ScheduleKind.marker) continue;
        if (intervalsOverlap(start, end, slot.startMinute, slot.endMinute)) {
          result.add(slot);
        }
      }
    }
    return result;
  }

  List<TimeSuggestion> recommend(
    PlannerGroup group,
    MeetingRequest request, {
    GroupMeeting? replacing,
  }) {
    final recommender = MeetingRecommender(
      members: membersOf(group),
      busyFor: (id, date) =>
          busyFor(id, date, excludingMeetingId: replacing?.id),
      displayName: (p) => p.id == meId ? '나' : p.name,
      now: now,
    );
    return recommender.recommend(request);
  }

  GroupMeeting confirmMeeting(
    PlannerGroup group,
    String title,
    TimeSuggestion s, {
    GroupMeeting? replacing,
  }) {
    group = groupById(group.id) ?? group;
    final meeting = GroupMeeting(
      id: replacing?.id ?? _id('meeting'),
      groupId: group.id,
      title: title.trim().isEmpty ? '그룹 일정' : title.trim(),
      date: s.date,
      startMinute: s.startMinute,
      endMinute: s.endMinute,
    );
    group.meetings.removeWhere((m) => m.id == meeting.id);
    group.meetings.add(meeting);
    group.meetings.sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
    saveGroup(group);
    notifyListeners();
    return meeting;
  }

  MeetingPoll? createPoll(
    PlannerGroup group,
    String title,
    List<TimeSuggestion> options, {
    DateTime? deadline,
  }) {
    group = groupById(group.id) ?? group;
    if (options.length < 2 ||
        !group.memberIds.contains(meId) ||
        (deadline != null && !deadline.isAfter(now))) {
      return null;
    }
    final poll = MeetingPoll(
      id: _id('poll'),
      title: title.trim().isEmpty ? '그룹 모임' : title.trim(),
      options: List.unmodifiable(options),
      voterIds: group.memberIds.toSet(),
      deadline: deadline,
    );
    group.polls.add(poll);
    saveGroup(group);
    notifyListeners();
    return poll;
  }

  Future<bool> vote(
    PlannerGroup group,
    MeetingPoll poll,
    List<int> rankings,
  ) async {
    if (!poll.acceptsVotesAt(now) ||
        !group.polls.contains(poll) ||
        !group.memberIds.contains(meId) ||
        !poll.voterIds.contains(meId) ||
        rankings.length > 3 ||
        rankings.toSet().length != rankings.length ||
        rankings.any((option) => option < 0 || option >= poll.options.length)) {
      return false;
    }
    poll.ballots[meId] = List.unmodifiable(rankings);
    if (poll.readyAt(now) && poll.winners.length == 1) {
      await finishPoll(group, poll, poll.winners.single);
    } else {
      notifyListeners();
    }
    return true;
  }

  Future<bool> finishPoll(
    PlannerGroup group,
    MeetingPoll poll,
    int option,
  ) async {
    if (poll.closed ||
        !group.polls.contains(poll) ||
        !group.memberIds.contains(meId) ||
        !poll.readyAt(now) ||
        !poll.winners.contains(option)) {
      return false;
    }
    poll.selectedOption = option;
    confirmMeeting(group, poll.title, poll.options[option]);
    return true;
  }

  Future<void> settlePollDeadlines() async {
    for (final group in myGroups) {
      if (group.ownerId != meId) continue;
      for (final poll in List.of(group.polls)) {
        if (poll.deadline != null &&
            !poll.closed &&
            poll.readyAt(now) &&
            poll.winners.length == 1) {
          await finishPoll(group, poll, poll.winners.single);
        }
      }
    }
  }

  void refreshPollStatus() => notifyListeners();

  int get pendingPollCount => myGroups
      .expand((group) => group.polls)
      .where(
        (poll) =>
            poll.acceptsVotesAt(now) &&
            poll.voterIds.contains(meId) &&
            !poll.ballots.containsKey(meId),
      )
      .length;

  void cancelMeeting(PlannerGroup group, GroupMeeting meeting) {
    group = groupById(group.id) ?? group;
    group.meetings.removeWhere((m) => m.id == meeting.id);
    saveGroup(group);
    notifyListeners();
  }

  List<(PlannerGroup, GroupMeeting)> upcomingMeetings({int limit = 5}) {
    final list = <(PlannerGroup, GroupMeeting)>[];
    for (final g in myGroups) {
      for (final m in g.meetings) {
        if (!m.date.add(Duration(minutes: m.endMinute)).isBefore(now)) {
          list.add((g, m));
        }
      }
    }
    list.sort((a, b) => a.$2.startDateTime.compareTo(b.$2.startDateTime));
    return list.take(limit).toList();
  }
}
