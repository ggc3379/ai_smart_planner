import 'models.dart';

/// AI가 맡는 역할: "형식이 정해지지 않은 입력"을 구조화된 데이터로 바꾸고,
/// 일정 제목을 보고 성격(고정 / 조정 가능 / 기념일)을 판단한다.
///
/// 추천 계산은 AI에 맡기지 않는다. (recommender.dart 참고)
///
/// 실제 서비스에서는 [ScheduleAssistant]를 구현한 LLM 버전을 만들어
/// Cloud Functions 등 서버를 통해 호출하고, 결과는 반드시
/// "미리보기 → 사용자 확인 → 저장" 단계를 거친다.
abstract class ScheduleAssistant {
  String get engineName;
  String? get analysisIssue;

  /// "월수 10:30-12 자료구조", "12/3 예비군", "엄마 생일 3월 15일" 같은 한 줄 입력 해석
  Future<ParsedSchedule?> parseSchedule(String text);

  /// "다음 주에 2시간 회의, 웬만하면 저녁" 같은 그룹 일정 요청 해석
  Future<ParsedMeeting> parseMeetingRequest(String text);

  /// 일정 제목으로 성격 판단
  ScheduleKind classify(String title);
}

enum ParsedType { weekly, event }

class ParsedSchedule {
  ParsedSchedule({
    required this.type,
    required this.title,
    required this.kind,
    this.weekdays = const {},
    this.date,
    this.allDay = false,
    this.startMinute = 0,
    this.endMinute = 1440,
    this.repeatYearly = false,
    this.notes = const [],
  });

  final ParsedType type;
  final String title;
  final ScheduleKind kind;
  final Set<int> weekdays;
  final DateTime? date;
  final bool allDay;
  final int startMinute;
  final int endMinute;
  final bool repeatYearly;
  final List<String> notes;

  ParsedSchedule copyWith({
    String? title,
    ScheduleKind? kind,
    bool? repeatYearly,
  }) => ParsedSchedule(
    type: type,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    weekdays: weekdays,
    date: date,
    allDay: allDay,
    startMinute: startMinute,
    endMinute: endMinute,
    repeatYearly: repeatYearly ?? this.repeatYearly,
    notes: notes,
  );
}

class ParsedMeeting {
  ParsedMeeting({
    required this.title,
    required this.durationMinutes,
    required this.rangeStart,
    required this.rangeEnd,
    required this.dayPart,
  });

  final String title;
  final int durationMinutes;
  final DateTime rangeStart;
  final DateTime rangeEnd;
  final DayPart dayPart;
}

/// 기기에서 실행되는 규칙 기반 구현.
///
/// LLM API 연동 전까지 같은 인터페이스로 동작하도록 만든 대체 구현이다.
/// 표현이 조금만 달라도 놓칠 수 있다는 한계가 바로 LLM이 필요한 이유이다.
class LocalScheduleAssistant implements ScheduleAssistant {
  LocalScheduleAssistant({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  @override
  String get engineName => '기기 내 자연어 분석';

  @override
  String? get analysisIssue => null;

  DateTime get _today => justDate(_clock());

  static const _fixedWords = [
    '수업',
    '강의',
    '예비군',
    '민방위',
    '알바',
    '아르바이트',
    '근무',
    '출근',
    '시험',
    '면접',
    '병원',
    '치과',
    '진료',
    '실험',
    '연구실',
    '과외',
    '레슨',
    '여행',
    '결혼식',
    '장례',
    '발표',
    '회의',
  ];
  static const _markerWords = ['생일', '생신', '기념일', '제사', '명절'];
  static const _allDayWords = [
    '예비군',
    '민방위',
    '여행',
    '생일',
    '생신',
    '기념일',
    '제사',
    '명절',
    'MT',
    '엠티',
  ];

  static final _weekdayToken = RegExp(
    r'(?<![가-힣0-9])([월화수목금토일]+)(요일)?(?![가-힣])',
  );
  static final _timeToken = RegExp(
    r'(오전|오후|아침|점심|저녁|밤|새벽)?\s*(\d{1,2})\s*(?::\s*(\d{2})|시(?!간)\s*(?:(반)|(\d{1,2})\s*분)?)',
  );
  static final _periodOnly = RegExp(r'(오전|오후|아침|점심|저녁|밤)');

  @override
  ScheduleKind classify(String title) {
    if (_markerWords.any(title.contains)) return ScheduleKind.marker;
    if (_fixedWords.any(title.contains)) return ScheduleKind.fixed;
    return ScheduleKind.flexible;
  }

  @override
  Future<ParsedSchedule?> parseSchedule(String input) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final text = input.replaceAll('～', '~').replaceAll('〜', '~').trim();
    if (text.isEmpty) return null;

    final removed = <(int, int)>[];
    final notes = <String>[];

    // 1) 날짜
    DateTime? date;
    void markRemoved(Match m) => removed.add((m.start, m.end));

    final relative = {'오늘': 0, '내일': 1, '모레': 2, '글피': 3};
    for (final entry in relative.entries) {
      final idx = text.indexOf(entry.key);
      if (idx >= 0) {
        date = _today.add(Duration(days: entry.value));
        removed.add((idx, idx + entry.key.length));
        break;
      }
    }

    final monthDay =
        RegExp(r'(\d{1,2})\s*월\s*(\d{1,2})\s*일').firstMatch(text) ??
        RegExp(r'(?<![\d:])(\d{1,2})\s*[/.]\s*(\d{1,2})(?![\d:])')
            .firstMatch(text);
    if (date == null && monthDay != null) {
      final month = int.parse(monthDay.group(1)!);
      final day = int.parse(monthDay.group(2)!);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        date = _nextOccurrence(month, day);
        markRemoved(monthDay);
      }
    }

    final weekWord = RegExp(r'(이번\s*주|다음\s*주|담주|다다음\s*주)\s*([월화수목금토일])(?:요일)?')
        .firstMatch(text);
    if (date == null && weekWord != null) {
      final w = weekWord.group(1)!.replaceAll(' ', '');
      final weekday = weekdayLabels.indexOf(weekWord.group(2)!) + 1;
      final weeks = w == '이번주' ? 0 : (w == '다다음주' ? 2 : 1);
      date = startOfWeek(_today).add(Duration(days: weeks * 7 + weekday - 1));
      markRemoved(weekWord);
    }

    final dayOnly = RegExp(r'(?<![\d월/.])(\d{1,2})\s*일(?![가-힣])')
        .firstMatch(text);
    if (date == null && dayOnly != null) {
      final day = int.parse(dayOnly.group(1)!);
      if (day >= 1 && day <= 31) {
        var candidate = DateTime(_today.year, _today.month, day);
        if (candidate.isBefore(_today)) {
          candidate = DateTime(_today.year, _today.month + 1, day);
        }
        date = candidate;
        markRemoved(dayOnly);
      }
    }

    // 2) 요일 (주간 시간표 여부 판단)
    final weekdays = <int>{};
    var singleWeekdayWithYoil = false;
    if (date == null) {
      for (final m in _weekdayToken.allMatches(text)) {
        final token = m.group(1)!;
        if (token.length > 7) continue;
        for (final ch in token.split('')) {
          weekdays.add(weekdayLabels.indexOf(ch) + 1);
        }
        if (token.length == 1 && m.group(2) != null) {
          singleWeekdayWithYoil = true;
        }
        markRemoved(m);
      }
    }
    final isWeekly =
        date == null &&
        weekdays.isNotEmpty &&
        (text.contains('매주') || weekdays.length > 1 || !singleWeekdayWithYoil);

    if (date == null && weekdays.length == 1 && !isWeekly) {
      // "금요일 저녁 약속" -> 다가오는 금요일
      final target = weekdays.first;
      var diff = target - _today.weekday;
      if (diff < 0) diff += 7;
      date = _today.add(Duration(days: diff));
      weekdays.clear();
    }

    // 3) 시간
    final times = <int>[];
    final periods = <String?>[];
    for (final m in _timeToken.allMatches(text)) {
      final hour = int.parse(m.group(2)!);
      if (hour > 24) continue;
      var minute = 0;
      if (m.group(3) != null) minute = int.parse(m.group(3)!);
      if (m.group(4) != null) minute = 30;
      if (m.group(5) != null) minute = int.parse(m.group(5)!);
      times.add(hour * 60 + minute.clamp(0, 59).toInt());
      periods.add(m.group(1));
      markRemoved(m);
    }
    if (times.length == 1) {
      // "10:30-12", "3시~5" 처럼 끝 시간에 "시"가 생략된 경우
      final bare = RegExp(r'[~\-]\s*(\d{1,2})(?![\d:/.월일시])').firstMatch(text);
      if (bare != null) {
        times.add(int.parse(bare.group(1)!) * 60);
        periods.add(null);
        markRemoved(bare);
      }
    }
    var allDay = false;
    var start = 0;
    var end = 1440;
    if (times.isNotEmpty) {
      start = _applyPeriod(times[0], periods[0]);
      if (times.length > 1) {
        end = _applyPeriod(times[1], periods[1] ?? periods[0]);
        if (end <= start && end + 720 > start) end += 720;
      } else {
        final dur = RegExp(r'(\d+(?:\.\d+)?)\s*시간').firstMatch(text);
        if (dur != null) {
          end = start + (double.parse(dur.group(1)!) * 60).round();
          markRemoved(dur);
        } else {
          end = start + 60;
          notes.add('끝나는 시간이 없어 1시간으로 잡았어요.');
        }
      }
      if (end > 1440) end = 1440;
    } else {
      final period = _periodOnly.firstMatch(text);
      if (period != null) {
        final (s, e) = switch (period.group(1)!) {
          '오전' || '아침' => (540, 660),
          '점심' => (720, 810),
          '오후' => (840, 960),
          _ => (1140, 1260),
        };
        start = s;
        end = e;
        markRemoved(period);
        notes.add('"${period.group(1)}"을 ${formatTimeRange(s, e)}로 해석했어요.');
      } else {
        allDay = true;
      }
    }

    // 4) 제목
    final title = _cleanTitle(text, removed);
    final kind = classify(title);
    final repeatYearly =
        _markerWords.any(title.contains) || text.contains('매년');
    if (_allDayWords.any(title.contains) && times.isEmpty) allDay = true;
    if (text.contains('음력')) notes.add('음력 날짜는 양력으로 변환해서 확인해 주세요.');

    if (isWeekly) {
      if (allDay) {
        notes.add('시간을 찾지 못해 09:00 - 10:00으로 잡았어요.');
        start = 540;
        end = 600;
      }
      return ParsedSchedule(
        type: ParsedType.weekly,
        title: title,
        kind: kind == ScheduleKind.marker ? ScheduleKind.fixed : kind,
        weekdays: weekdays,
        startMinute: start,
        endMinute: end,
        notes: notes,
      );
    }

    if (date == null) {
      date = _today;
      notes.add('날짜를 찾지 못해 오늘로 잡았어요.');
    }
    return ParsedSchedule(
      type: ParsedType.event,
      title: title,
      kind: kind,
      date: date,
      allDay: allDay,
      startMinute: allDay ? 0 : start,
      endMinute: allDay ? 1440 : end,
      repeatYearly: repeatYearly,
      notes: notes,
    );
  }

  @override
  Future<ParsedMeeting> parseMeetingRequest(String input) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final text = input.trim();
    final today = _today;

    // 제목
    const keywords = [
      '회의',
      '미팅',
      '스터디',
      '회식',
      '모임',
      '식사',
      '발표 연습',
      '리허설',
      '면담',
      '뒤풀이',
    ];
    var title = '그룹 일정';
    for (final k in keywords) {
      if (text.contains(k)) {
        final m = RegExp(r'([가-힣A-Za-z0-9]+\s*)?' + k).firstMatch(text);
        final prefix = m?.group(1)?.trim() ?? '';
        const skip = {
          '시간',
          '정도',
          '주',
          '다음',
          '이번',
          '주말',
          '오전',
          '오후',
          '저녁',
          '점심',
          '밤',
          '짜리',
          '시간짜리',
        };
        final useful =
            prefix.isNotEmpty &&
            !skip.any(prefix.endsWith) &&
            !RegExp(r'\d').hasMatch(prefix);
        title = useful ? '$prefix $k' : k;
        break;
      }
    }

    // 소요 시간
    int? duration;
    final hourNum = RegExp(r'(\d+(?:\.\d+)?)\s*시간(\s*반)?').firstMatch(text);
    final hourWord = RegExp(r'(한|두|세|네)\s*시간(\s*반)?').firstMatch(text);
    final minuteNum = RegExp(r'(\d+)\s*분').firstMatch(text);
    if (hourNum != null) {
      duration =
          (double.parse(hourNum.group(1)!) * 60).round() +
          (hourNum.group(2) != null ? 30 : 0);
    } else if (hourWord != null) {
      const words = {'한': 1, '두': 2, '세': 3, '네': 4};
      duration =
          words[hourWord.group(1)]! * 60 + (hourWord.group(2) != null ? 30 : 0);
    } else if (minuteNum != null) {
      duration = int.parse(minuteNum.group(1)!);
    }
    final defaultDuration = switch (title) {
      final t when t.contains('스터디') || t.contains('회식') || t.contains('모임') =>
        120,
      final t when t.contains('식사') => 90,
      _ => 60,
    };
    final rawDuration = duration ?? defaultDuration;
    final rounded = ((rawDuration / 30).round() * 30).clamp(30, 600).toInt();

    // 기간
    var rangeStart = today;
    var rangeEnd = today.add(const Duration(days: 6));
    final compact = text.replaceAll(' ', '');
    final within = RegExp(r'(\d+)일(안|내|이내)').firstMatch(compact);
    if (compact.contains('다음주주말') || compact.contains('담주주말')) {
      rangeStart = startOfWeek(today).add(const Duration(days: 12));
      rangeEnd = rangeStart.add(const Duration(days: 1));
    } else if (compact.contains('주말')) {
      rangeStart = startOfWeek(today).add(const Duration(days: 5));
      if (rangeStart.isBefore(today)) rangeStart = today;
      rangeEnd = startOfWeek(today).add(const Duration(days: 6));
    } else if (compact.contains('다음주') || compact.contains('담주')) {
      rangeStart = startOfWeek(today).add(const Duration(days: 7));
      rangeEnd = rangeStart.add(const Duration(days: 6));
    } else if (compact.contains('이번주')) {
      rangeEnd = startOfWeek(today).add(const Duration(days: 6));
    } else if (compact.contains('이번달')) {
      rangeEnd = DateTime(today.year, today.month + 1, 0);
    } else if (compact.contains('2주')) {
      rangeEnd = today.add(const Duration(days: 13));
    } else if (within != null) {
      final n = int.parse(within.group(1)!).clamp(1, 31).toInt();
      rangeEnd = today.add(Duration(days: n - 1));
    }

    // 시간대
    var dayPart = DayPart.any;
    if (text.contains('오전') || text.contains('아침')) {
      dayPart = DayPart.morning;
    } else if (text.contains('오후') || text.contains('점심')) {
      dayPart = DayPart.afternoon;
    } else if (text.contains('저녁') || text.contains('밤')) {
      dayPart = DayPart.evening;
    }

    return ParsedMeeting(
      title: title,
      durationMinutes: rounded,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
      dayPart: dayPart,
    );
  }

  DateTime _nextOccurrence(int month, int day) {
    var candidate = DateTime(_today.year, month, day);
    if (candidate.isBefore(_today)) {
      candidate = DateTime(_today.year + 1, month, day);
    }
    return candidate;
  }

  int _applyPeriod(int minutes, String? period) {
    var hour = minutes ~/ 60;
    final minute = minutes % 60;
    switch (period) {
      case '오후':
      case '저녁':
      case '밤':
        if (hour < 12) hour += 12;
      case '점심':
        if (hour < 5) hour += 12;
      case '오전':
      case '아침':
      case '새벽':
        if (hour == 12) hour = 0;
      default:
        if (hour >= 1 && hour <= 7) hour += 12; // "3시 수업" -> 15시로 해석
    }
    return (hour * 60 + minute).clamp(0, 1440).toInt();
  }

  String _cleanTitle(String text, List<(int, int)> removed) {
    final chars = text.split('');
    for (final (s, e) in removed) {
      for (var i = s; i < e && i < chars.length; i++) {
        chars[i] = ' ';
      }
    }
    var title = chars.join();
    for (final word in [
      '매주',
      '매년',
      '이번 주',
      '다음 주',
      '이번주',
      '다음주',
      '부터',
      '까지',
      '음력',
      '양력',
      '하루 종일',
      '종일',
      '반복',
    ]) {
      title = title.replaceAll(word, ' ');
    }
    title = title
        .replaceAll(RegExp(r'[~\-–,·:]'), ' ')
        .replaceAll(RegExp(r'(^|\s)(에|에는|은|는|이|가|을|를)(?=\s|$)'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return title.isEmpty ? '새 일정' : title;
  }
}
