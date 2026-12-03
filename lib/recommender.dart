import 'models.dart';

/// 그룹 일정 시간 추천 알고리즘.
///
/// AI를 쓰지 않는 결정적(deterministic) 알고리즘이다. 같은 입력에는 항상 같은
/// 결과가 나오고, 점수가 왜 그렇게 나왔는지 [TimeSuggestion.reasons]로 설명할 수 있다.
///
/// 1. 기간 안의 모든 날짜에 대해 30분 간격으로 후보 시간을 만든다.
/// 2. 멤버별로 고정 일정과 겹치면 "참석 불가"로 처리한다.
/// 3. 조정 가능한 일정, 선호 요일·시간대, 기념일은 감점 요소로 반영한다.
/// 4. 모두 참석 가능한 후보를 우선하고, 없으면 참석 인원이 많은 순으로 보여준다.
/// 5. 비슷한 시간대가 몰리지 않도록 하루 최대 2개, 90분 이상 간격으로 고른다.
class MeetingRecommender {
  MeetingRecommender({
    required this.members,
    required this.busyFor,
    required this.displayName,
    required this.now,
    this.stepMinutes = 30,
    this.maxResults = 6,
  });

  final List<Person> members;
  final List<BusySlot> Function(String personId, DateTime date) busyFor;
  final String Function(Person person) displayName;
  final DateTime now;
  final int stepMinutes;
  final int maxResults;

  // 감점 가중치 (발표 때 설명하기 쉽도록 한곳에 모아 둠)
  static const flexiblePenalty = 15;
  static const outsideTimePenalty = 8;
  static const outsideDayPenalty = 6;
  static const markerPenalty = 5;
  static const dayDistancePenalty = 1;
  static const missingMemberPenalty = 30;

  List<TimeSuggestion> recommend(MeetingRequest request) {
    final duration = request.durationMinutes;
    final windowStart = request.dayPart.start;
    final windowEnd = request.dayPart.end;
    final firstDay = justDate(request.rangeStart);
    final lastDay = justDate(request.rangeEnd);
    final candidates = <TimeSuggestion>[];

    var dayIndex = 0;
    for (var date = firstDay;
        !date.isAfter(lastDay);
        date = date.add(const Duration(days: 1))) {
      final slotsByMember = {
        for (final m in members) m.id: busyFor(m.id, date)
      };

      for (var start = windowStart;
          start + duration <= windowEnd;
          start += stepMinutes) {
        final end = start + duration;
        final startTime = date.add(Duration(minutes: start));
        if (startTime.isBefore(now.add(const Duration(minutes: 30)))) continue;

        final available = <String>[];
        final unavailable = <String>[];
        final flexible = <MemberConflict>[];
        final outsideTime = <String>[];
        final outsideDay = <String>[];
        final marker = <String>[];

        for (final member in members) {
          final name = displayName(member);
          var blocked = false;
          for (final slot in slotsByMember[member.id]!) {
            if (slot.kind == ScheduleKind.marker) {
              if (!marker.contains(name)) marker.add(name);
              continue;
            }
            if (!intervalsOverlap(start, end, slot.startMinute, slot.endMinute)) {
              continue;
            }
            if (slot.kind == ScheduleKind.fixed) {
              blocked = true;
            } else {
              flexible.add(MemberConflict(
                  personName: name, title: slot.title, kind: slot.kind));
            }
          }
          if (blocked) {
            unavailable.add(name);
            continue;
          }
          available.add(name);
          if (start < member.preferredStart || end > member.preferredEnd) {
            outsideTime.add(name);
          }
          if (!member.preferredDays.contains(date.weekday)) {
            outsideDay.add(name);
          }
        }

        // 과반 미만이 참석 가능한 후보는 추천하지 않는다.
        if (available.length * 2 < members.length || available.isEmpty) {
          continue;
        }

        final penalty = unavailable.length * missingMemberPenalty +
            flexible.length * flexiblePenalty +
            outsideTime.length * outsideTimePenalty +
            outsideDay.length * outsideDayPenalty +
            marker.length * markerPenalty +
            dayIndex * dayDistancePenalty;

        candidates.add(TimeSuggestion(
          date: date,
          startMinute: start,
          endMinute: end,
          score: (100 - penalty).clamp(0, 100).toInt(),
          availableNames: available,
          unavailableNames: unavailable,
          flexibleConflicts: flexible,
          outsideTimeNames: outsideTime,
          outsideDayNames: outsideDay,
          markerNames: marker,
        ));
      }
      dayIndex++;
    }

    candidates.sort((a, b) {
      final byAll =
          (b.everyoneAvailable ? 1 : 0).compareTo(a.everyoneAvailable ? 1 : 0);
      if (byAll != 0) return byAll;
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      return a.startMinute.compareTo(b.startMinute);
    });

    final chosen = <TimeSuggestion>[];
    for (final option in candidates) {
      final sameDay =
          chosen.where((c) => sameDate(c.date, option.date)).toList();
      final tooClose =
          sameDay.any((c) => (c.startMinute - option.startMinute).abs() < 90);
      if (sameDay.length >= 2 || tooClose) continue;
      chosen.add(option);
      if (chosen.length == maxResults) break;
    }
    return chosen;
  }
}
