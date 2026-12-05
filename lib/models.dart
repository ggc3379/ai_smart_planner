import 'package:flutter/material.dart';

// ---------------------------------------------------------------------------
// 날짜·시간 유틸
// 시간은 하루 0시부터의 "분"(int)으로 다룬다. 예) 10:30 -> 630
// ---------------------------------------------------------------------------

DateTime justDate(DateTime date) => DateTime(date.year, date.month, date.day);

DateTime startOfWeek(DateTime date) {
  final d = justDate(date);
  return d.subtract(Duration(days: d.weekday - 1));
}

bool sameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

const weekdayLabels = ['월', '화', '수', '목', '금', '토', '일'];

String weekdayLabel(int weekday) => weekdayLabels[weekday - 1];

String twoDigits(int value) => value.toString().padLeft(2, '0');

String formatTime(int minutes) =>
    '${twoDigits(minutes ~/ 60)}:${twoDigits(minutes % 60)}';

String formatTimeRange(int start, int end) =>
    '${formatTime(start)} - ${formatTime(end)}';

String formatDate(DateTime date, {bool weekday = false}) {
  final result = '${date.month}월 ${date.day}일';
  return weekday ? '$result (${weekdayLabel(date.weekday)})' : result;
}

String formatDuration(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m분';
  if (m == 0) return '$h시간';
  return '$h시간 $m분';
}

bool intervalsOverlap(int aStart, int aEnd, int bStart, int bEnd) =>
    aStart < bEnd && bStart < aEnd;

int timeOfDayToMinutes(TimeOfDay time) => time.hour * 60 + time.minute;

TimeOfDay minutesToTimeOfDay(int minutes) =>
    TimeOfDay(hour: (minutes ~/ 60) % 24, minute: minutes % 60);

// ---------------------------------------------------------------------------
// 일정의 성격
// fixed    : 옮길 수 없는 일정 (수업, 예비군, 아르바이트) -> 추천 시 절대 피함
// flexible : 조정 가능한 일정 (운동, 개인 공부)          -> 겹치면 감점
// marker   : 기념일 표시 (생일)                        -> 시간을 막지 않고 약간 감점
// ---------------------------------------------------------------------------

enum ScheduleKind { fixed, flexible, marker }

extension ScheduleKindInfo on ScheduleKind {
  String get label => switch (this) {
    ScheduleKind.fixed => '고정',
    ScheduleKind.flexible => '조정 가능',
    ScheduleKind.marker => '기념일',
  };

  String get description => switch (this) {
    ScheduleKind.fixed => '옮길 수 없는 일정이에요. 추천에서 항상 피합니다.',
    ScheduleKind.flexible => '필요하면 옮길 수 있는 일정이에요.',
    ScheduleKind.marker => '시간을 막지 않고 표시만 해요.',
  };

  Color get color => switch (this) {
    ScheduleKind.fixed => fixedColor,
    ScheduleKind.flexible => flexibleColor,
    ScheduleKind.marker => markerColor,
  };

  /// 색 대신 아이콘으로 성격을 구분한다 (색은 일정마다 다르게 씀)
  IconData get icon => switch (this) {
    ScheduleKind.fixed => Icons.lock_rounded,
    ScheduleKind.flexible => Icons.swap_vert_rounded,
    ScheduleKind.marker => Icons.cake_rounded,
  };
}

/// 일정 블록 색 (연한 배경 + 진한 글씨)
class ToneColor {
  const ToneColor(this.background, this.foreground);
  final Color background;
  final Color foreground;
}

const _tones = [
  ToneColor(Color(0xFFDCE8FF), Color(0xFF1D4ED8)), // 파랑
  ToneColor(Color(0xFFD9F3E3), Color(0xFF15803D)), // 초록
  ToneColor(Color(0xFFEAE2FF), Color(0xFF6D28D9)), // 보라
  ToneColor(Color(0xFFFFE6D1), Color(0xFFC2410C)), // 주황
  ToneColor(Color(0xFFFCE1EF), Color(0xFFBE185D)), // 분홍
  ToneColor(Color(0xFFD3F2F0), Color(0xFF0F766E)), // 청록
  ToneColor(Color(0xFFFFF1C2), Color(0xFF8A5A00)), // 노랑
  ToneColor(Color(0xFFDFE3FF), Color(0xFF3730A3)), // 남색
  ToneColor(Color(0xFFE9F3D2), Color(0xFF4D7C0F)), // 연두
  ToneColor(Color(0xFFF3E1D6), Color(0xFF9A3412)), // 갈색
];

const neutralTone = ToneColor(Color(0xFFE8EBF2), Color(0xFF4B5568));
const markerTone = ToneColor(Color(0xFFFFEFD6), Color(0xFFB45309));

/// 같은 제목은 항상 같은 색이 되도록 제목으로 색을 고른다.
ToneColor toneForTitle(String title) {
  if (title == '바쁨' || title == '일정 있음') return neutralTone;
  var hash = 0;
  for (final unit in title.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return _tones[hash % _tones.length];
}

ToneColor toneForColor(Color color) => ToneColor(
  Color.alphaBlend(color.withAlpha(40), Colors.white),
  Color.lerp(color, Colors.black, 0.25)!,
);

/// 매주 반복되는 시간표 항목 (수업, 아르바이트 등)
class WeeklyBlock {
  WeeklyBlock({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.weekday,
    required this.startMinute,
    required this.endMinute,
    required this.kind,
  });

  final String id;
  final String ownerId;
  final String title;
  final int weekday; // 1(월) ~ 7(일)
  final int startMinute;
  final int endMinute;
  final ScheduleKind kind;
}

/// 특정 날짜의 이벤트 (생일, 예비군, 약속 등)
class CalendarEvent {
  CalendarEvent({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.date,
    required this.kind,
    this.allDay = false,
    this.startMinute = 0,
    this.endMinute = 1440,
    this.repeatYearly = false,
    this.googleEdited = false,
    DateTime? endDate,
  }) : endDate = endDate == null || endDate.isBefore(date) ? date : endDate;

  final String id;
  final String ownerId;
  final String title;
  final DateTime date;

  /// 여러 날에 걸친 이벤트의 마지막 날 (하루짜리면 date와 같음)
  final DateTime endDate;
  final ScheduleKind kind;
  final bool allDay;
  final int startMinute;
  final int endMinute;
  final bool repeatYearly;
  final bool googleEdited;

  bool get multiDay => !sameDate(date, endDate);

  bool occursOn(DateTime day) {
    final d = justDate(day);
    if (repeatYearly) {
      final duration = DateTime.utc(
        endDate.year,
        endDate.month,
        endDate.day,
      ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
      for (var year = d.year; year >= d.year - duration ~/ 365 - 1; year--) {
        final start = DateTime(year, date.month, date.day);
        final end = DateTime(year, date.month, date.day + duration);
        if (!d.isBefore(start) && !d.isAfter(end)) return true;
      }
      return false;
    }
    return !d.isBefore(justDate(date)) && !d.isAfter(justDate(endDate));
  }

  int get effectiveStart => allDay ? 0 : startMinute;
  int get effectiveEnd => allDay ? 1440 : endMinute;

  String get timeLabel =>
      allDay ? '하루 종일' : formatTimeRange(startMinute, endMinute);

  String get dateLabel => multiDay
      ? '${date.month}/${date.day} ~ ${endDate.month}/${endDate.day}'
      : '${date.month}/${date.day}';
}

/// 사용자 (나, 친구 모두 같은 구조)
class Person {
  Person({
    required this.id,
    required this.name,
    required this.code,
    Set<int>? preferredDays,
    this.preferredStart = 600,
    this.preferredEnd = 1260,
    this.shareDetails = true,
    this.statusMessage = '',
  }) : preferredDays = preferredDays ?? {1, 2, 3, 4, 5};

  final String id;
  String name;
  final String code; // 친구 추가용 코드
  Set<int> preferredDays;
  int preferredStart;
  int preferredEnd;

  /// false 이면 친구에게 일정 제목 없이 "바쁨"으로만 보인다.
  bool shareDetails;
  String statusMessage;

  String get initial => name.isEmpty ? '?' : name.substring(0, 1);
}

class GroupMeeting {
  GroupMeeting({
    required this.id,
    required this.groupId,
    required this.title,
    required this.date,
    required this.startMinute,
    required this.endMinute,
  });

  final String id;
  final String groupId;
  final String title;
  final DateTime date;
  final int startMinute;
  final int endMinute;

  DateTime get startDateTime => date.add(Duration(minutes: startMinute));
}

class MeetingPoll {
  MeetingPoll({
    required this.id,
    required this.title,
    required this.options,
    required this.voterIds,
    this.selectedOption,
    this.deadline,
  });

  final String id;
  final String title;
  final List<TimeSuggestion> options;
  final Set<String> voterIds;
  final Map<String, List<int>> ballots = {};
  final DateTime? deadline;
  int? selectedOption;

  bool expiredAt(DateTime now) => deadline != null && !now.isBefore(deadline!);
  bool acceptsVotesAt(DateTime now) => !closed && !expiredAt(now);
  bool readyAt(DateTime now) => deadline == null
      ? allVoted
      : expiredAt(now) && voterIds.any(ballots.containsKey);

  bool get closed => selectedOption != null;
  bool get allVoted =>
      voterIds.isNotEmpty && voterIds.every(ballots.containsKey);

  List<int> get scores {
    final totals = List<int>.filled(options.length, 0);
    for (final id in voterIds) {
      final ballot = ballots[id] ?? const [];
      for (var rank = 0; rank < ballot.length; rank++) {
        totals[ballot[rank]] += 3 - rank;
      }
    }
    return totals;
  }

  List<int> get winners {
    final totals = scores;
    final best = totals.reduce((a, b) => a > b ? a : b);
    return [
      for (var i = 0; i < totals.length; i++)
        if (totals[i] == best) i,
    ];
  }
}

class PlannerGroup {
  PlannerGroup({
    required this.id,
    required this.name,
    required this.description,
    required this.memberIds,
    required this.colorValue,
    this.ownerId = 'me',
  });

  final String id;
  String name;
  String description;
  final List<String> memberIds;
  final int colorValue;
  final String ownerId;
  final List<GroupMeeting> meetings = [];
  final List<MeetingPoll> polls = [];

  Color get color => Color(colorValue);
}

/// 한 사람의 특정 날짜 일정을 하나의 형태로 모은 것
/// (주간 시간표 + 이벤트 + 확정된 그룹 일정)
class BusySlot {
  BusySlot({
    required this.ownerId,
    required this.title,
    required this.date,
    required this.startMinute,
    required this.endMinute,
    required this.kind,
    required this.source,
    this.groupColor,
    this.sourceId,
    this.groupId,
  });

  final String ownerId;
  final String title;
  final DateTime date;
  final int startMinute;
  final int endMinute;
  final ScheduleKind kind;
  final BusySource source;
  final Color? groupColor;
  final String? sourceId;
  final String? groupId;

  bool get allDay => startMinute == 0 && endMinute >= 1440;
}

enum BusySource { weekly, event, meeting }

/// 그룹 일정 추천 요청
enum DayPart { any, morning, afternoon, evening }

extension DayPartInfo on DayPart {
  String get label => switch (this) {
    DayPart.any => '상관없음',
    DayPart.morning => '오전',
    DayPart.afternoon => '오후',
    DayPart.evening => '저녁',
  };

  int get start => switch (this) {
    DayPart.any => 480,
    DayPart.morning => 480,
    DayPart.afternoon => 720,
    DayPart.evening => 1080,
  };

  int get end => switch (this) {
    DayPart.any => 1380,
    DayPart.morning => 720,
    DayPart.afternoon => 1080,
    DayPart.evening => 1380,
  };
}

class MeetingRequest {
  MeetingRequest({
    required this.title,
    required this.durationMinutes,
    required this.rangeStart,
    required this.rangeEnd,
    this.dayPart = DayPart.any,
  });

  final String title;
  final int durationMinutes;
  final DateTime rangeStart;
  final DateTime rangeEnd;
  final DayPart dayPart;
}

class MemberConflict {
  MemberConflict({
    required this.personName,
    required this.title,
    required this.kind,
  });
  final String personName;
  final String title;
  final ScheduleKind kind;
}

class TimeSuggestion {
  TimeSuggestion({
    required this.date,
    required this.startMinute,
    required this.endMinute,
    required this.score,
    required this.availableNames,
    required this.unavailableNames,
    required this.flexibleConflicts,
    required this.outsideTimeNames,
    required this.outsideDayNames,
    required this.markerNames,
  });

  final DateTime date;
  final int startMinute;
  final int endMinute;
  final int score;
  final List<String> availableNames;
  final List<String> unavailableNames;
  final List<MemberConflict> flexibleConflicts;
  final List<String> outsideTimeNames;
  final List<String> outsideDayNames;
  final List<String> markerNames;

  bool get everyoneAvailable => unavailableNames.isEmpty;

  List<String> get reasons {
    final result = <String>[];
    if (everyoneAvailable) {
      result.add('모든 멤버의 고정 일정과 겹치지 않아요');
    } else {
      result.add('${unavailableNames.join(', ')}님은 고정 일정이 있어 참석이 어려워요');
    }
    if (flexibleConflicts.isEmpty) {
      result.add('옮겨야 할 일정이 없어요');
    } else {
      final text = flexibleConflicts
          .map((c) => '${c.personName}(${c.title})')
          .join(', ');
      result.add('조정이 필요한 일정: $text');
    }
    if (outsideTimeNames.isEmpty && outsideDayNames.isEmpty) {
      result.add('모든 멤버의 선호 요일·시간대에 맞아요');
    } else {
      if (outsideDayNames.isNotEmpty) {
        result.add('선호 요일이 아닌 멤버: ${outsideDayNames.join(', ')}');
      }
      if (outsideTimeNames.isNotEmpty) {
        result.add('선호 시간대 밖인 멤버: ${outsideTimeNames.join(', ')}');
      }
    }
    if (markerNames.isNotEmpty) {
      result.add('이날 기념일이 있는 멤버: ${markerNames.join(', ')}');
    }
    return result;
  }
}

// ---------------------------------------------------------------------------
// 색상
// ---------------------------------------------------------------------------

const appPrimary = Color(0xFF4F46E5);
const appInk = Color(0xFF1C2541);
const appMuted = Color(0xFF75809A);
const appBg = Color(0xFFF6F7FC);
const appLine = Color(0xFFE7EAF4);
const fixedColor = Color(0xFFEF6B66);
const flexibleColor = Color(0xFF12A68A);
const markerColor = Color(0xFFF2A33A);
const meetingColor = Color(0xFF4F46E5);

const groupPalette = [
  0xFF4F46E5,
  0xFF0EA5E9,
  0xFFDB2777,
  0xFF16A34A,
  0xFFEA580C,
  0xFF7C3AED,
];
