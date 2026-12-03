import 'package:flutter/material.dart';

import '../ai_assistant.dart';
import '../components.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// 한 사람의 한 주 일정을 주간 그리드 블록으로 변환
List<GridBlock> personWeekBlocks(
  PlannerStore store,
  String personId,
  DateTime weekStart, {
  void Function(BusySlot slot)? onTap,
}) {
  final result = <GridBlock>[];
  for (var d = 0; d < 7; d++) {
    final date = weekStart.add(Duration(days: d));
    for (final slot in store.busyFor(personId, date)) {
      final isMeeting = slot.source == BusySource.meeting;
      final title = store.visibleTitle(slot);
      result.add(
        GridBlock(
          dayIndex: d,
          startMinute: slot.startMinute,
          endMinute: slot.endMinute,
          label: title,
          tone: slotTone(slot, title),
          icon: slotIcon(slot),
          outlined: slot.kind == ScheduleKind.flexible && !isMeeting,
          allDay: slot.allDay || slot.kind == ScheduleKind.marker,
          onTap: onTap == null ? null : () => onTap(slot),
        ),
      );
    }
  }
  return result;
}

Future<int?> pickTime(BuildContext context, int initialMinutes) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: minutesToTimeOfDay(initialMinutes),
  );
  return picked == null ? null : timeOfDayToMinutes(picked);
}

Widget _sheetFrame(
  BuildContext context, {
  required String title,
  required List<Widget> children,
}) {
  return Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: appInk,
                  ),
                ),
                const SizedBox(height: 16),
                ...children,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _openSheet(BuildContext context, Widget child) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => child,
    );

class _KindSelector extends StatelessWidget {
  const _KindSelector({
    required this.value,
    required this.onChanged,
    this.aiPicked = false,
  });
  final ScheduleKind value;
  final ValueChanged<ScheduleKind> onChanged;
  final bool aiPicked;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Text(
            '일정 성격',
            style: TextStyle(fontWeight: FontWeight.w700, color: appInk),
          ),
          const SizedBox(width: 8),
          if (aiPicked) const Pill('제목으로 자동 판단', color: appPrimary),
        ],
      ),
      const SizedBox(height: 8),
      SegmentedButton<ScheduleKind>(
        showSelectedIcon: false,
        segments: [
          for (final k in ScheduleKind.values)
            ButtonSegment(value: k, label: Text(k.label)),
        ],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      ),
      const SizedBox(height: 6),
      Text(
        value.description,
        style: const TextStyle(color: appMuted, fontSize: 12),
      ),
    ],
  );
}

class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.start,
    required this.end,
    required this.onStart,
    required this.onEnd,
  });
  final int start;
  final int end;
  final ValueChanged<int> onStart;
  final ValueChanged<int> onEnd;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          icon: const Icon(Icons.schedule, size: 18),
          label: Text('시작 ${formatTime(start)}'),
          onPressed: () async {
            final v = await pickTime(context, start);
            if (v != null) onStart(v);
          },
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: OutlinedButton.icon(
          icon: const Icon(Icons.schedule, size: 18),
          label: Text('종료 ${formatTime(end)}'),
          onPressed: () async {
            final v = await pickTime(context, end);
            if (v != null) onEnd(v);
          },
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// AI 빠른 입력
// ---------------------------------------------------------------------------

Future<void> showQuickInputSheet(BuildContext context, PlannerStore store) =>
    _openSheet(context, _QuickInputSheet(store: store));

class _QuickInputSheet extends StatefulWidget {
  const _QuickInputSheet({required this.store});
  final PlannerStore store;

  @override
  State<_QuickInputSheet> createState() => _QuickInputSheetState();
}

class _QuickInputSheetState extends State<_QuickInputSheet> {
  final controller = TextEditingController();
  final titleController = TextEditingController();
  ParsedSchedule? result;
  bool loading = false;

  static const examples = [
    '월수 10:30-12:00 자료구조',
    '매주 금 저녁 6시~10시 편의점 알바',
    '다음 주 화요일 예비군',
    '3월 15일 엄마 생일',
    '내일 오후 3시 치과',
  ];

  @override
  void dispose() {
    controller.dispose();
    titleController.dispose();
    super.dispose();
  }

  Future<void> analyze() async {
    if (controller.text.trim().isEmpty) return;
    setState(() => loading = true);
    final parsed = await widget.store.assistant.parseSchedule(controller.text);
    if (!mounted) return;
    setState(() {
      loading = false;
      result = parsed;
      titleController.text = parsed?.title ?? '';
    });
  }

  void save() {
    final r = result;
    if (r == null) return;
    final title = titleController.text.trim().isEmpty
        ? r.title
        : titleController.text.trim();
    if (r.type == ParsedType.weekly) {
      widget.store.addWeeklyBlocks(
        title: title,
        weekdays: r.weekdays,
        startMinute: r.startMinute,
        endMinute: r.endMinute,
        kind: r.kind,
      );
    } else {
      widget.store.addEvent(
        title: title,
        date: r.date!,
        kind: r.kind,
        allDay: r.allDay,
        startMinute: r.startMinute,
        endMinute: r.endMinute,
        repeatYearly: r.repeatYearly,
      );
    }
    Navigator.pop(context);
    showMessage(
      context,
      r.type == ParsedType.weekly ? '주간 시간표에 추가했어요.' : '이벤트를 추가했어요.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    return _sheetFrame(
      context,
      title: 'AI로 빠르게 입력',
      children: [
        const Text(
          '평소 말하듯 한 줄로 적으면 시간표인지 이벤트인지, 날짜·시간·성격까지 정리해 드려요.',
          style: TextStyle(color: appMuted, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => analyze(),
          decoration: const InputDecoration(hintText: '예) 화목 오후 1시~2시 반 운영체제'),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in examples)
              ActionChip(
                label: Text(e, style: const TextStyle(fontSize: 12)),
                onPressed: () {
                  controller.text = e;
                  analyze();
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: loading ? null : analyze,
          icon: loading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.auto_awesome),
          label: Text(loading ? '해석 중...' : '해석하기'),
        ),
        if (!loading && widget.store.assistant.analysisIssue != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(widget.store.assistant.analysisIssue!),
          ),
        if (r != null) ...[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: appBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: appLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Pill(r.type == ParsedType.weekly ? '주간 시간표' : '월간 이벤트'),
                    if (r.repeatYearly) const Pill('매년 반복', color: markerColor),
                    Text(
                      widget.store.assistant.engineName,
                      style: const TextStyle(fontSize: 11, color: appMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: '제목'),
                ),
                const SizedBox(height: 12),
                _infoRow(
                  Icons.event,
                  r.type == ParsedType.weekly
                      ? '매주 ${(r.weekdays.toList()..sort()).map(weekdayLabel).join(', ')}요일'
                      : formatDate(r.date!, weekday: true),
                ),
                _infoRow(
                  Icons.schedule,
                  r.allDay
                      ? '하루 종일'
                      : formatTimeRange(r.startMinute, r.endMinute),
                ),
                const SizedBox(height: 10),
                _KindSelector(
                  value: r.kind,
                  aiPicked: true,
                  onChanged: (k) =>
                      setState(() => result = r.copyWith(kind: k)),
                ),
                for (final note in r.notes)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline,
                          size: 15,
                          color: markerColor,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            note,
                            style: const TextStyle(
                              fontSize: 12,
                              color: appMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    // 시트가 닫힌 뒤에도 유효한 Navigator의 context로 새 시트를 연다.
                    final navContext = Navigator.of(context).context;
                    Navigator.pop(context);
                    final draft = r.copyWith(
                      title: titleController.text.trim(),
                    );
                    if (r.type == ParsedType.weekly) {
                      showWeeklyForm(navContext, widget.store, draft: draft);
                    } else {
                      showEventForm(navContext, widget.store, draft: draft);
                    }
                  },
                  child: const Text('해석 결과 수정'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: save,
                  child: const Text('확인 후 저장'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _infoRow(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Icon(icon, size: 17, color: appMuted),
        const SizedBox(width: 8),
        Text(
          text,
          style: const TextStyle(color: appInk, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// 주간 시간표 직접 입력
// ---------------------------------------------------------------------------

Future<void> showWeeklyForm(
  BuildContext context,
  PlannerStore store, {
  Set<int>? weekdays,
  int? start,
  int? end,
  WeeklyBlock? editing,
  ParsedSchedule? draft,
}) => _openSheet(
  context,
  _WeeklyForm(
    store: store,
    initialDays: editing == null
        ? draft?.weekdays ?? weekdays
        : {editing.weekday},
    initialStart: editing?.startMinute ?? draft?.startMinute ?? start,
    initialEnd: editing?.endMinute ?? draft?.endMinute ?? end,
    editing: editing,
    draft: draft,
  ),
);

class _WeeklyForm extends StatefulWidget {
  const _WeeklyForm({
    required this.store,
    this.initialDays,
    this.initialStart,
    this.initialEnd,
    this.editing,
    this.draft,
  });
  final WeeklyBlock? editing;
  final ParsedSchedule? draft;
  final PlannerStore store;
  final Set<int>? initialDays;
  final int? initialStart;
  final int? initialEnd;

  @override
  State<_WeeklyForm> createState() => _WeeklyFormState();
}

class _WeeklyFormState extends State<_WeeklyForm> {
  late final titleController = TextEditingController(
    text: widget.editing?.title ?? widget.draft?.title,
  );
  late final days = <int>{
    ...(widget.initialDays ?? {1}),
  };
  late int start = widget.initialStart ?? 600;
  late int end = widget.initialEnd ?? 690;
  late ScheduleKind kind =
      widget.editing?.kind ?? widget.draft?.kind ?? ScheduleKind.fixed;
  late bool kindTouched = widget.editing != null || widget.draft != null;

  @override
  void dispose() {
    titleController.dispose();
    super.dispose();
  }

  void save() {
    if (titleController.text.trim().isEmpty || days.isEmpty || end <= start) {
      showMessage(context, '제목, 요일, 시간을 확인해 주세요.');
      return;
    }
    widget.store.addWeeklyBlocks(
      title: titleController.text,
      weekdays: days,
      startMinute: start,
      endMinute: end,
      kind: kind,
      replacing: widget.editing,
    );
    Navigator.pop(context);
    showMessage(
      context,
      widget.editing == null ? '주간 시간표에 추가했어요.' : '시간표를 수정했어요.',
    );
  }

  @override
  Widget build(BuildContext context) => _sheetFrame(
    context,
    title: widget.editing == null ? '시간표 추가' : '시간표 수정',
    children: [
      TextField(
        controller: titleController,
        decoration: const InputDecoration(
          labelText: '제목',
          hintText: '예) 자료구조, 아르바이트',
        ),
        onChanged: (text) {
          if (!kindTouched && text.trim().isNotEmpty) {
            final guess = widget.store.assistant.classify(text);
            setState(
              () => kind = guess == ScheduleKind.marker
                  ? ScheduleKind.fixed
                  : guess,
            );
          }
        },
      ),
      const SizedBox(height: 16),
      const Text(
        '요일',
        style: TextStyle(fontWeight: FontWeight.w700, color: appInk),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        children: [
          for (var d = 1; d <= 7; d++)
            FilterChip(
              label: Text(weekdayLabel(d)),
              selected: days.contains(d),
              onSelected: (on) =>
                  setState(() => on ? days.add(d) : days.remove(d)),
            ),
        ],
      ),
      const SizedBox(height: 16),
      _TimeRow(
        start: start,
        end: end,
        onStart: (v) => setState(() {
          start = v;
          if (end <= start) end = start + 60;
        }),
        onEnd: (v) => setState(() => end = v),
      ),
      const SizedBox(height: 16),
      _KindSelector(
        value: kind,
        aiPicked: !kindTouched && titleController.text.isNotEmpty,
        onChanged: (k) => setState(() {
          kind = k;
          kindTouched = true;
        }),
      ),
      const SizedBox(height: 20),
      FilledButton(onPressed: save, child: const Text('저장')),
    ],
  );
}

// ---------------------------------------------------------------------------
// 이벤트 직접 입력
// ---------------------------------------------------------------------------

Future<void> showEventForm(
  BuildContext context,
  PlannerStore store, {
  DateTime? initialDate,
  DateTime? endDate,
  int? start,
  int? end,
  bool? allDay,
  CalendarEvent? editing,
  ParsedSchedule? draft,
}) {
  final first = editing?.date ?? draft?.date ?? initialDate ?? store.today;
  return _openSheet(
    context,
    _EventForm(
      store: store,
      initialDate: first,
      initialEndDate: editing?.endDate ?? endDate ?? first,
      initialStart: editing?.startMinute ?? draft?.startMinute ?? start,
      initialEnd: editing?.endMinute ?? draft?.endMinute ?? end,
      editing: editing,
      draft: draft,
      initialAllDay:
          editing?.allDay ??
          draft?.allDay ??
          allDay ??
          (endDate != null && !sameDate(endDate, first)),
    ),
  );
}

class _EventForm extends StatefulWidget {
  const _EventForm({
    required this.store,
    required this.initialDate,
    required this.initialEndDate,
    required this.initialAllDay,
    this.initialStart,
    this.initialEnd,
    this.editing,
    this.draft,
  });
  final CalendarEvent? editing;
  final ParsedSchedule? draft;
  final PlannerStore store;
  final DateTime initialDate;
  final DateTime initialEndDate;
  final bool initialAllDay;
  final int? initialStart;
  final int? initialEnd;

  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  late final titleController = TextEditingController(
    text: widget.editing?.title ?? widget.draft?.title,
  );
  late DateTime date = widget.initialDate;
  late DateTime endDate = widget.initialEndDate;
  late bool allDay = widget.initialAllDay;
  late int start = widget.initialStart ?? 1080;
  late int end = widget.initialEnd ?? 1200;
  late bool yearly =
      widget.editing?.repeatYearly ?? widget.draft?.repeatYearly ?? false;
  late ScheduleKind kind =
      widget.editing?.kind ?? widget.draft?.kind ?? ScheduleKind.flexible;
  late bool kindTouched = widget.editing != null || widget.draft != null;

  @override
  void dispose() {
    titleController.dispose();
    super.dispose();
  }

  void save() {
    if (titleController.text.trim().isEmpty || (!allDay && end <= start)) {
      showMessage(context, '제목과 시간을 확인해 주세요.');
      return;
    }
    widget.store.addEvent(
      title: titleController.text,
      date: date,
      kind: kind,
      allDay: allDay,
      startMinute: allDay ? 0 : start,
      endMinute: allDay ? 1440 : end,
      repeatYearly: yearly,
      endDate: endDate,
      replacing: widget.editing,
    );
    Navigator.pop(context);
    showMessage(
      context,
      widget.editing == null ? '이벤트를 추가했어요.' : '이벤트를 수정했어요.',
    );
  }

  @override
  Widget build(BuildContext context) => _sheetFrame(
    context,
    title: widget.editing == null ? '이벤트 추가' : '이벤트 수정',
    children: [
      TextField(
        controller: titleController,
        decoration: const InputDecoration(
          labelText: '제목',
          hintText: '예) 예비군, 친구 생일, 동아리 회식',
        ),
        onChanged: (text) {
          if (kindTouched || text.trim().isEmpty) return;
          final guess = widget.store.assistant.classify(text);
          setState(() {
            kind = guess;
            if (guess == ScheduleKind.marker) {
              allDay = true;
              yearly = true;
            }
          });
        },
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text('시작 ${formatDate(date, weekday: true)}'),
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(date.year - 1),
                  lastDate: DateTime(date.year + 2),
                );
                if (picked != null) {
                  setState(() {
                    date = picked;
                    if (endDate.isBefore(date)) endDate = date;
                  });
                }
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.event, size: 18),
              label: Text('종료 ${formatDate(endDate, weekday: true)}'),
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: endDate,
                  firstDate: date,
                  lastDate: DateTime(date.year + 2),
                );
                if (picked != null) setState(() => endDate = picked);
              },
            ),
          ),
        ],
      ),
      if (!sameDate(date, endDate))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '${endDate.difference(date).inDays + 1}일 동안 이어지는 일정이에요.',
            style: const TextStyle(color: appMuted, fontSize: 12),
          ),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('하루 종일'),
        value: allDay,
        onChanged: (v) => setState(() => allDay = v),
      ),
      if (!allDay)
        _TimeRow(
          start: start,
          end: end,
          onStart: (v) => setState(() {
            start = v;
            if (end <= start) end = start + 60;
          }),
          onEnd: (v) => setState(() => end = v),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('매년 반복'),
        subtitle: const Text('생일, 기념일처럼 매년 같은 날짜'),
        value: yearly,
        onChanged: (v) => setState(() => yearly = v),
      ),
      const SizedBox(height: 8),
      _KindSelector(
        value: kind,
        aiPicked: !kindTouched && titleController.text.isNotEmpty,
        onChanged: (k) => setState(() {
          kind = k;
          kindTouched = true;
        }),
      ),
      const SizedBox(height: 20),
      FilledButton(onPressed: save, child: const Text('저장')),
    ],
  );
}

// ---------------------------------------------------------------------------
// 주간 그리드에서 클릭·드래그로 바로 추가
// ---------------------------------------------------------------------------

/// 주간 시간표의 빈 칸을 클릭하거나 드래그했을 때 열리는 빠른 추가 시트
Future<void> showGridAddSheet(
  BuildContext context,
  PlannerStore store, {
  required DateTime date,
  required int start,
  required int end,
}) => _openSheet(
  context,
  _GridAddSheet(store: store, date: date, start: start, end: end),
);

class _GridAddSheet extends StatefulWidget {
  const _GridAddSheet({
    required this.store,
    required this.date,
    required this.start,
    required this.end,
  });
  final PlannerStore store;
  final DateTime date;
  final int start;
  final int end;

  @override
  State<_GridAddSheet> createState() => _GridAddSheetState();
}

class _GridAddSheetState extends State<_GridAddSheet> {
  final titleController = TextEditingController();
  bool weekly = true;
  late int start = widget.start;
  late int end = widget.end;
  ScheduleKind kind = ScheduleKind.fixed;
  bool kindTouched = false;

  @override
  void dispose() {
    titleController.dispose();
    super.dispose();
  }

  void save() {
    final title = titleController.text.trim();
    if (title.isEmpty || end <= start) {
      showMessage(context, '제목과 시간을 확인해 주세요.');
      return;
    }
    if (weekly) {
      widget.store.addWeeklyBlocks(
        title: title,
        weekdays: {widget.date.weekday},
        startMinute: start,
        endMinute: end,
        kind: kind == ScheduleKind.marker ? ScheduleKind.fixed : kind,
      );
    } else {
      widget.store.addEvent(
        title: title,
        date: widget.date,
        kind: kind,
        startMinute: start,
        endMinute: end,
      );
    }
    Navigator.pop(context);
    showMessage(
      context,
      weekly
          ? '매주 ${weekdayLabel(widget.date.weekday)}요일 시간표에 추가했어요.'
          : '이벤트를 추가했어요.',
    );
  }

  @override
  Widget build(BuildContext context) => _sheetFrame(
    context,
    title: '일정 추가',
    children: [
      Text(
        weekly
            ? '매주 ${weekdayLabel(widget.date.weekday)}요일 · ${formatTimeRange(start, end)}'
            : '${formatDate(widget.date, weekday: true)} · ${formatTimeRange(start, end)}',
        style: const TextStyle(color: appPrimary, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 14),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: true,
            icon: const Icon(Icons.repeat),
            label: Text('매주 ${weekdayLabel(widget.date.weekday)}요일'),
          ),
          ButtonSegment(
            value: false,
            icon: const Icon(Icons.event),
            label: Text('${widget.date.month}/${widget.date.day}만'),
          ),
        ],
        selected: {weekly},
        onSelectionChanged: (s) => setState(() => weekly = s.first),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: titleController,
        autofocus: true,
        onSubmitted: (_) => save(),
        decoration: const InputDecoration(
          labelText: '제목',
          hintText: '예) 자료구조 수업, 헬스, 치과',
        ),
        onChanged: (text) {
          if (kindTouched || text.trim().isEmpty) return;
          setState(() => kind = widget.store.assistant.classify(text));
        },
      ),
      const SizedBox(height: 14),
      _TimeRow(
        start: start,
        end: end,
        onStart: (v) => setState(() {
          start = v;
          if (end <= start) end = start + 60;
        }),
        onEnd: (v) => setState(() => end = v),
      ),
      const SizedBox(height: 14),
      _KindSelector(
        value: kind,
        aiPicked: !kindTouched && titleController.text.isNotEmpty,
        onChanged: (k) => setState(() {
          kind = k;
          kindTouched = true;
        }),
      ),
      const SizedBox(height: 20),
      FilledButton(onPressed: save, child: const Text('저장')),
    ],
  );
}
