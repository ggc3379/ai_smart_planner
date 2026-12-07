import 'package:flutter/material.dart';

import '../components.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'input_sheets.dart';

/// 내 일정: 주간 시간표 + 월간 이벤트
class MyScheduleScreen extends StatefulWidget {
  const MyScheduleScreen({super.key, required this.store});
  final PlannerStore store;

  @override
  State<MyScheduleScreen> createState() => _MyScheduleScreenState();
}

class _MyScheduleScreenState extends State<MyScheduleScreen> {
  int tab = 0;
  late DateTime weekStart = startOfWeek(widget.store.today);
  late DateTime month = DateTime(
    widget.store.today.year,
    widget.store.today.month,
  );
  late DateTime selected = widget.store.today;

  PlannerStore get store => widget.store;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      const PageHeading(
        title: '내 일정',
        subtitle: '매주 반복되는 시간표와 날짜가 정해진 이벤트를 나눠 관리해요. 친구와 그룹에는 이 일정이 함께 반영돼요.',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => showQuickInputSheet(context, store),
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('AI로 입력'),
          ),
          OutlinedButton.icon(
            onPressed: () => showWeeklyForm(context, store),
            icon: const Icon(Icons.view_week_outlined, size: 18),
            label: const Text('시간표 추가'),
          ),
          OutlinedButton.icon(
            onPressed: () =>
                showEventForm(context, store, initialDate: selected),
            icon: const Icon(Icons.event_outlined, size: 18),
            label: const Text('이벤트 추가'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      SegmentedButton<int>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: 0,
            icon: Icon(Icons.view_week_outlined),
            label: Text('주간 시간표'),
          ),
          ButtonSegment(
            value: 1,
            icon: Icon(Icons.calendar_month_outlined),
            label: Text('월간 이벤트'),
          ),
        ],
        selected: {tab},
        onSelectionChanged: (s) => setState(() => tab = s.first),
      ),
      const SizedBox(height: 16),
      if (tab == 0) ..._weekly(context) else ..._monthly(context),
    ],
  );

  // -------------------------------------------------------------------------

  List<Widget> _weekly(BuildContext context) {
    final blocks = personWeekBlocks(
      store,
      PlannerStore.meId,
      weekStart,
      onTap: (slot) => showScheduleDetails(context, store, slot),
    );
    final days = {
      for (var offset = 0; offset < 7; offset++)
        DateTime(weekStart.year, weekStart.month, weekStart.day + offset):
            <BusySlot>[],
    };
    for (final entry in days.entries) {
      entry.value.addAll(store.busyFor(PlannerStore.meId, entry.key));
    }

    final grid = SurfaceCard(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
      child: Column(
        children: [
          _navRow(
            label:
                '${formatDate(weekStart)} ~ ${formatDate(weekStart.add(const Duration(days: 6)))}',
            onPrev: () => setState(
              () => weekStart = weekStart.subtract(const Duration(days: 7)),
            ),
            onNext: () => setState(
              () => weekStart = weekStart.add(const Duration(days: 7)),
            ),
            onToday: () => setState(() => weekStart = startOfWeek(store.today)),
          ),
          const SizedBox(height: 10),
          WeekGrid(
            weekStart: weekStart,
            blocks: blocks,
            today: store.today,
            startHour: 7,
            onEmptyTap: (d, minute) => showGridAddSheet(
              context,
              store,
              date: weekStart.add(Duration(days: d)),
              start: minute,
              end: (minute + 60).clamp(0, 1440).toInt(),
            ),
            onRangeSelected: (d, start, end) => showGridAddSheet(
              context,
              store,
              date: weekStart.add(Duration(days: d)),
              start: start,
              end: end,
            ),
            onDayTap: (d) => showEventForm(
              context,
              store,
              initialDate: weekStart.add(Duration(days: d)),
            ),
          ),
          const SizedBox(height: 12),
          const KindLegend(),
          const SizedBox(height: 8),
          const _Hint(
            '빈 칸을 클릭하면 1시간, 드래그하면 원하는 만큼 일정을 추가해요. 휴대폰에서는 길게 누른 채 움직이세요. '
            '요일을 누르면 그날 이벤트를 추가해요.',
          ),
        ],
      ),
    );

    final list = SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '주간 일정 목록',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: appInk,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          if (days.values.every((slots) => slots.isEmpty))
            const EmptyMessage(
              icon: Icons.view_week_outlined,
              message: '이번 주에 표시할 일정이 없어요.',
            ),
          for (final entry in days.entries.where(
            (entry) => entry.value.isNotEmpty,
          )) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                formatDate(entry.key, weekday: true),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: appInk,
                ),
              ),
            ),
            for (final slot in entry.value)
              SlotTile(
                title: slot.title,
                titleMaxLines: 3,
                timeLabel: slotTimeLabel(slot),
                kind: slot.kind,
                isMeeting: slot.source == BusySource.meeting,
                tone: slotTone(slot, slot.title),
                onTap: () => showScheduleDetails(context, store, slot),
              ),
          ],
        ],
      ),
    );

    return [
      LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth < 900) {
            return Column(children: [grid, const SizedBox(height: 14), list]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: grid),
              const SizedBox(width: 14),
              Expanded(flex: 2, child: list),
            ],
          );
        },
      ),
    ];
  }

  // -------------------------------------------------------------------------

  List<Widget> _monthly(BuildContext context) {
    final monthEvents = store.eventsOf(PlannerStore.meId, month: month);
    final daySlots = store.busyFor(PlannerStore.meId, selected);

    final calendar = SurfaceCard(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
      child: Column(
        children: [
          _navRow(
            label: '${month.year}년 ${month.month}월',
            onPrev: () =>
                setState(() => month = DateTime(month.year, month.month - 1)),
            onNext: () =>
                setState(() => month = DateTime(month.year, month.month + 1)),
            onToday: () => setState(() {
              month = DateTime(store.today.year, store.today.month);
              selected = store.today;
            }),
          ),
          const SizedBox(height: 10),
          MonthGrid(
            month: month,
            selected: selected,
            today: store.today,
            cellHeight: MediaQuery.sizeOf(context).width < 600 ? 70 : 86,
            onSelect: (d) => setState(() => selected = d),
            onAddRange: (start, end) {
              setState(() => selected = start);
              showEventForm(context, store, initialDate: start, endDate: end);
            },
            itemsFor: (date) => [
              for (final s in store.busyFor(PlannerStore.meId, date))
                if (s.source != BusySource.weekly)
                  MonthItem(
                    label: s.title,
                    tone: slotTone(s, s.title),
                    icon: slotIcon(s),
                    onTap: () => showScheduleDetails(context, store, s),
                  ),
            ],
          ),
          const SizedBox(height: 10),
          const KindLegend(),
          const SizedBox(height: 8),
          const _Hint(
            '날짜를 한 번 누르면 선택, 선택된 날짜를 다시 누르면 이벤트를 추가해요. '
            '여러 날을 드래그하면 여행처럼 이어지는 일정을 만들 수 있어요. (휴대폰은 길게 누른 채 드래그)',
          ),
        ],
      ),
    );

    final dayCard = SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  formatDate(selected, weekday: true),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: appInk,
                    fontSize: 16,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () =>
                    showEventForm(context, store, initialDate: selected),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('이벤트'),
              ),
            ],
          ),
          if (daySlots.isEmpty)
            const EmptyMessage(
              icon: Icons.event_available_outlined,
              message: '이날은 일정이 없어요.',
            )
          else
            for (final s in daySlots)
              SlotTile(
                title: s.title,
                timeLabel:
                    '${slotTimeLabel(s)} · ${s.source == BusySource.weekly
                        ? '시간표'
                        : s.source == BusySource.meeting
                        ? '그룹'
                        : '이벤트'}',
                kind: s.kind,
                isMeeting: s.source == BusySource.meeting,
                tone: slotTone(s, s.title),
                onTap: () => showScheduleDetails(context, store, s),
              ),
          const Divider(height: 28),
          Text(
            '${month.month}월 이벤트 ${monthEvents.length}개',
            style: const TextStyle(fontWeight: FontWeight.w800, color: appInk),
          ),
          const SizedBox(height: 4),
          if (monthEvents.isEmpty)
            const EmptyMessage(
              icon: Icons.celebration_outlined,
              message: '이번 달 이벤트가 없어요.',
            )
          else
            for (final e in monthEvents)
              SlotTile(
                title: e.title,
                timeLabel:
                    '${e.dateLabel} · ${e.timeLabel}${e.repeatYearly ? ' · 매년' : ''}',
                kind: e.kind,
                onTap: () {
                  final days = DateTime(month.year, month.month + 1, 0).day;
                  final date = List.generate(
                    days,
                    (i) => DateTime(month.year, month.month, i + 1),
                  ).firstWhere(e.occursOn, orElse: () => selected);
                  setState(() => selected = date);
                  final slot = store
                      .busyFor(PlannerStore.meId, date)
                      .where((slot) => slot.sourceId == e.id)
                      .firstOrNull;
                  if (slot != null) showScheduleDetails(context, store, slot);
                },
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '수정',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () =>
                          showEventForm(context, store, editing: e),
                    ),
                    if (!store.isGoogleEvent(e))
                      IconButton(
                        tooltip: '삭제',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () => store.removeEvent(e),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );

    return [
      LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth < 900) {
            return Column(
              children: [calendar, const SizedBox(height: 14), dayCard],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: calendar),
              const SizedBox(width: 14),
              Expanded(flex: 2, child: dayCard),
            ],
          );
        },
      ),
    ];
  }

  // -------------------------------------------------------------------------

  Widget _navRow({
    required String label,
    required VoidCallback onPrev,
    required VoidCallback onNext,
    required VoidCallback onToday,
  }) => Row(
    children: [
      IconButton(onPressed: onPrev, icon: const Icon(Icons.chevron_left)),
      Expanded(
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: appInk,
            fontSize: 15,
          ),
        ),
      ),
      IconButton(onPressed: onNext, icon: const Icon(Icons.chevron_right)),
      TextButton(onPressed: onToday, child: const Text('오늘')),
    ],
  );
}

void showScheduleDetails(
  BuildContext context,
  PlannerStore store,
  BusySlot slot,
) {
  Future<void> confirmDelete(
    BuildContext sheetContext,
    VoidCallback remove, {
    required bool recurring,
  }) async {
    final confirmed = await showDialog<bool>(
      context: sheetContext,
      builder: (dialogContext) => AlertDialog(
        title: const Text('일정을 삭제할까요?'),
        content: Text(recurring ? '반복 일정 전체가 삭제됩니다.' : slot.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !sheetContext.mounted) return;
    remove();
    Navigator.pop(sheetContext);
    if (context.mounted) showMessage(context, '일정을 삭제했어요.');
  }

  final block = store.weeklyBlocks
      .where(
        (b) =>
            slot.source == BusySource.weekly &&
            b.ownerId == PlannerStore.meId &&
            b.id == slot.sourceId,
      )
      .firstOrNull;
  final event = store.events
      .where(
        (e) =>
            slot.source == BusySource.event &&
            e.ownerId == PlannerStore.meId &&
            e.id == slot.sourceId,
      )
      .firstOrNull;
  final imported = event != null && store.isGoogleEvent(event);
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              slot.title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: appInk,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${formatDate(slot.date, weekday: true)} · ${slotTimeLabel(slot)}',
              style: const TextStyle(color: appMuted),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                Pill(
                  slot.source == BusySource.weekly
                      ? '주간 시간표'
                      : slot.source == BusySource.event
                      ? '이벤트'
                      : '그룹 일정',
                ),
                Pill(slot.kind.label, color: slot.kind.color),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              slot.kind.description,
              style: const TextStyle(color: appMuted, fontSize: 12),
            ),
            if (block != null || event != null)
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(block == null ? '이벤트 수정' : '시간표 수정'),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      if (block != null) {
                        showWeeklyForm(context, store, editing: block);
                      } else {
                        showEventForm(context, store, editing: event);
                      }
                    },
                  ),
                  if (!imported)
                    TextButton.icon(
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('일정 삭제'),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(sheetContext)
                            .colorScheme
                            .error,
                      ),
                      onPressed: () => confirmDelete(
                        sheetContext,
                        () {
                          if (block != null) {
                            store.removeWeeklyBlock(block);
                          } else if (event != null) {
                            store.removeEvent(event);
                          }
                        },
                        recurring: block != null || event?.repeatYearly == true,
                      ),
                    ),
                ],
              ),
            if (imported)
              const Text('수정 내용은 플래너에 저장돼요. Google 캘린더 원본은 그대로 유지됩니다.'),
            if (slot.source == BusySource.meeting)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  '그룹 일정은 그룹 화면에서 취소할 수 있어요.',
                  style: TextStyle(color: appMuted, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(Icons.touch_app_outlined, size: 15, color: appMuted),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(color: appMuted, fontSize: 11.5, height: 1.4),
        ),
      ),
    ],
  );
}
