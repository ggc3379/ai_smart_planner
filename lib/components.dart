import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'models.dart';

/// 주간 그리드에 그릴 블록
///
/// 색([tone])은 일정마다 다르게, 성격(고정/조정 가능/기념일/그룹)은 [icon]과 [outlined]로 구분한다.
class GridBlock {
  GridBlock({
    required this.dayIndex,
    required this.startMinute,
    required this.endMinute,
    required this.label,
    required this.tone,
    this.icon,
    this.outlined = false,
    this.allDay = false,
    this.onTap,
  });

  final int dayIndex; // 0(월) ~ 6(일)
  final int startMinute;
  final int endMinute;
  final String label;
  final ToneColor tone;
  final IconData? icon;
  final bool outlined;
  final bool allDay;
  final VoidCallback? onTap;
}

Widget _labelWithIcon(
  String label,
  IconData? icon,
  Color color, {
  double size = 10.5,
  int maxLines = 1,
}) => Text.rich(
  TextSpan(
    children: [
      if (icon != null)
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Icon(icon, size: size + 0.5, color: color),
          ),
        ),
      TextSpan(text: label),
    ],
  ),
  maxLines: maxLines,
  overflow: TextOverflow.ellipsis,
  style: TextStyle(
    fontSize: size,
    height: 1.2,
    fontWeight: FontWeight.w700,
    color: color,
  ),
);

// ---------------------------------------------------------------------------
// 주간 그리드
// ---------------------------------------------------------------------------

/// 월~일 7열, 시간 행으로 이루어진 주간 시간표.
///
/// - 빈 칸 클릭: [onEmptyTap] (그룹 현황판에서는 [onCellTap])
/// - 빈 칸에서 드래그(마우스) / 길게 눌러 드래그(터치): [onRangeSelected]
/// - 요일 머리글 클릭: [onDayTap]
class WeekGrid extends StatefulWidget {
  const WeekGrid({
    super.key,
    required this.weekStart,
    this.blocks = const [],
    this.heat,
    this.onCellTap,
    this.onEmptyTap,
    this.onRangeSelected,
    this.onDayTap,
    this.startHour = 8,
    this.endHour = 23,
    this.hourHeight = 44,
    this.today,
  });

  final DateTime weekStart;
  final List<GridBlock> blocks;
  final Color? Function(int dayIndex, int minute)? heat;
  final void Function(int dayIndex, int minute)? onCellTap;
  final void Function(int dayIndex, int minute)? onEmptyTap;
  final void Function(int dayIndex, int startMinute, int endMinute)?
  onRangeSelected;
  final ValueChanged<int>? onDayTap;
  final int startHour;
  final int endHour;
  final double hourHeight;
  final DateTime? today;

  @override
  State<WeekGrid> createState() => _WeekGridState();
}

class _WeekGridState extends State<WeekGrid> {
  static const _labelWidth = 38.0;

  int? _dragDay;
  int _dragFrom = 0;
  int _dragTo = 0;
  bool _mouseDown = false;
  bool _suppressTap = false;
  PointerDeviceKind? _lastKind;

  int get _minMinute => widget.startHour * 60;
  int get _maxMinute => widget.endHour * 60;

  int _minuteAt(double dy) {
    final raw = _minMinute + dy / widget.hourHeight * 60;
    final snapped = (raw / 30).floor() * 30;
    return snapped.clamp(_minMinute, _maxMinute - 30).toInt();
  }

  void _startDrag(int day, double dy) => setState(() {
    _dragDay = day;
    _dragFrom = _minuteAt(dy);
    _dragTo = _dragFrom;
  });

  void _updateDrag(double dy) {
    final m = _minuteAt(dy);
    if (m != _dragTo) setState(() => _dragTo = m);
  }

  void _finishDrag({required bool force}) {
    final day = _dragDay;
    if (day == null) return;
    final start = math.min(_dragFrom, _dragTo);
    var end = math.max(_dragFrom, _dragTo) + 30;
    final moved = _dragFrom != _dragTo;
    setState(() => _dragDay = null);
    if (!moved && !force) return; // 움직이지 않았으면 클릭으로 처리
    if (!moved) end = math.min(start + 60, _maxMinute);
    _suppressTap = true;
    widget.onRangeSelected?.call(day, start, end);
  }

  @override
  Widget build(BuildContext context) {
    final allDay = widget.blocks.where((b) => b.allDay).toList();
    final timed = widget.blocks.where((b) => !b.allDay).toList();
    final totalHeight = (widget.endHour - widget.startHour) * widget.hourHeight;

    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: _labelWidth),
            for (var d = 0; d < 7; d++) Expanded(child: _dayHeader(d)),
          ],
        ),
        const SizedBox(height: 6),
        if (allDay.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(
                  width: _labelWidth,
                  child: Padding(
                    padding: EdgeInsets.only(top: 3),
                    child: Text(
                      '종일',
                      style: TextStyle(fontSize: 10, color: appMuted),
                    ),
                  ),
                ),
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: Column(
                      children: [
                        for (final b in allDay.where((b) => b.dayIndex == d))
                          GestureDetector(
                            onTap: b.onTap,
                            child: Container(
                              width: double.infinity,
                              margin: const EdgeInsets.fromLTRB(1, 0, 1, 2),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: b.tone.background,
                                borderRadius: BorderRadius.circular(5),
                                border: b.outlined
                                    ? Border.all(
                                        color: b.tone.foreground.withAlpha(120),
                                      )
                                    : null,
                              ),
                              child: _labelWithIcon(
                                b.label,
                                b.icon,
                                b.tone.foreground,
                                size: 10,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        SizedBox(
          height: totalHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _labelWidth,
                child: Stack(
                  children: [
                    for (var h = widget.startHour; h < widget.endHour; h++)
                      Positioned(
                        top: h == widget.startHour
                            ? 0
                            : (h - widget.startHour) * widget.hourHeight - 6,
                        left: 0,
                        child: Text(
                          '${twoDigits(h)}시',
                          style: const TextStyle(fontSize: 10, color: appMuted),
                        ),
                      ),
                  ],
                ),
              ),
              for (var d = 0; d < 7; d++)
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) =>
                        _column(d, constraints.maxWidth, timed),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _column(int d, double width, List<GridBlock> timed) {
    final dayBlocks = timed.where((b) => b.dayIndex == d).toList()
      ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
    final lanes = _assignLanes(dayBlocks);
    final laneCount = lanes.isEmpty ? 1 : lanes.reduce(math.max) + 1;
    final dragEnabled = widget.onRangeSelected != null;
    final tapHandler = widget.onEmptyTap ?? widget.onCellTap;

    Widget background = Column(
      children: [
        for (var h = widget.startHour; h < widget.endHour; h++)
          for (var half = 0; half < 2; half++)
            _cell(d, h * 60 + half * 30, half == 0),
      ],
    );

    background = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: tapHandler == null
          ? null
          : (details) {
              if (_suppressTap) {
                _suppressTap = false;
                return;
              }
              tapHandler(d, _minuteAt(details.localPosition.dy));
            },
      onLongPressStart: !dragEnabled
          ? null
          : (details) {
              if (_lastKind == PointerDeviceKind.mouse) return;
              _startDrag(d, details.localPosition.dy);
            },
      onLongPressMoveUpdate: !dragEnabled
          ? null
          : (details) {
              if (_lastKind == PointerDeviceKind.mouse) return;
              _updateDrag(details.localPosition.dy);
            },
      onLongPressEnd: !dragEnabled
          ? null
          : (_) {
              if (_lastKind == PointerDeviceKind.mouse) return;
              _finishDrag(force: true);
            },
      child: background,
    );

    background = Listener(
      onPointerDown: (e) {
        _lastKind = e.kind;
        _suppressTap = false;
        if (dragEnabled &&
            e.kind == PointerDeviceKind.mouse &&
            e.buttons == kPrimaryMouseButton) {
          _mouseDown = true;
          _startDrag(d, e.localPosition.dy);
        }
      },
      onPointerMove: (e) {
        if (_mouseDown) _updateDrag(e.localPosition.dy);
      },
      onPointerUp: (e) {
        if (_mouseDown) {
          _mouseDown = false;
          _finishDrag(force: false);
        }
      },
      onPointerCancel: (_) {
        _mouseDown = false;
        setState(() => _dragDay = null);
      },
      child: MouseRegion(
        cursor: (tapHandler != null || dragEnabled)
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        child: background,
      ),
    );

    return Stack(
      children: [
        background,
        for (var i = 0; i < dayBlocks.length; i++)
          _block(dayBlocks[i], width, lanes[i], laneCount),
        if (_dragDay == d && (_dragFrom != _dragTo || !_mouseDown))
          _dragPreview(),
      ],
    );
  }

  Widget _dragPreview() {
    final start = math.min(_dragFrom, _dragTo);
    final end = math.max(_dragFrom, _dragTo) + 30;
    return Positioned(
      top: (start - _minMinute) / 60 * widget.hourHeight,
      left: 1,
      right: 1,
      height: (end - start) / 60 * widget.hourHeight - 1,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: appPrimary.withAlpha(40),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: appPrimary, width: 1.5),
          ),
          child: Text(
            '${formatTime(start)}\n~${formatTime(end)}',
            style: const TextStyle(
              fontSize: 9.5,
              color: appPrimary,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayHeader(int d) {
    final date = widget.weekStart.add(Duration(days: d));
    final isToday = widget.today != null && sameDate(date, widget.today!);
    final weekendColor = d == 6
        ? fixedColor
        : (d == 5 ? const Color(0xFF3B82F6) : appMuted);
    final header = Column(
      children: [
        Text(
          weekdayLabels[d],
          style: TextStyle(
            fontSize: 11,
            color: weekendColor,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 3),
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isToday ? appPrimary : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Text(
            '${date.day}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: isToday ? Colors.white : appInk,
            ),
          ),
        ),
      ],
    );
    if (widget.onDayTap == null) return header;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => widget.onDayTap!(d),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: header,
      ),
    );
  }

  Widget _cell(int dayIndex, int minute, bool hourLine) {
    final color = widget.heat?.call(dayIndex, minute);
    return Container(
      height: widget.hourHeight / 2,
      decoration: BoxDecoration(
        color: color,
        border: Border(
          top: BorderSide(color: hourLine ? appLine : const Color(0xFFF3F4F8)),
          left: const BorderSide(color: Color(0xFFF1F3F9)),
        ),
      ),
    );
  }

  Widget _block(GridBlock b, double columnWidth, int lane, int laneCount) {
    final start = b.startMinute.clamp(_minMinute, _maxMinute).toInt();
    final end = b.endMinute.clamp(_minMinute, _maxMinute).toInt();
    if (end <= start) return const SizedBox.shrink();
    final top = (start - _minMinute) / 60 * widget.hourHeight;
    final height = (end - start) / 60 * widget.hourHeight;
    final laneWidth = columnWidth / laneCount;
    final fg = b.tone.foreground;
    final width = math.max(0.0, laneWidth - 2);
    final blockHeight = math.max(0.0, height - 1.5);

    return Positioned(
      top: top + 0.5,
      left: lane * laneWidth + 1,
      width: width,
      height: blockHeight,
      child: GestureDetector(
        onTap: b.onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: width < 26 ? 1 : 3,
            vertical: blockHeight < 18 ? 0 : 2,
          ),
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: b.outlined
                ? b.tone.background.withAlpha(150)
                : b.tone.background,
            borderRadius: BorderRadius.circular(6),
            border: b.outlined
                ? Border.all(color: fg.withAlpha(140), width: 1.2)
                : Border(left: BorderSide(color: fg, width: 3)),
          ),
          child: Tooltip(
            message:
                '${b.label} · ${formatTimeRange(b.startMinute, b.endMinute)}',
            child: LayoutBuilder(
              builder: (context, bounds) {
                if (bounds.maxWidth < 6 || bounds.maxHeight < 5) {
                  return const SizedBox.shrink();
                }
                final scaler = MediaQuery.textScalerOf(context);
                final lineHeight = scaler.scale(10.5) * 1.2 + 1;
                final timeHeight = scaler.scale(9) * 1.2 + 1;
                final showTime =
                    bounds.maxWidth >= 50 &&
                    bounds.maxHeight >= lineHeight * 2 + timeHeight;
                final lines =
                    ((bounds.maxHeight - (showTime ? timeHeight : 0)) /
                            lineHeight)
                        .floor()
                        .clamp(1, 3)
                        .toInt();
                final title = _labelWithIcon(
                  b.label,
                  bounds.maxWidth >= 48 && bounds.maxHeight >= lineHeight
                      ? b.icon
                      : null,
                  fg,
                  maxLines: lines,
                );
                if (bounds.maxHeight < lineHeight) {
                  return FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SizedBox(width: bounds.maxWidth, child: title),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(child: ClipRect(child: title)),
                    if (showTime)
                      Text(
                        formatTime(b.startMinute),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9,
                          height: 1.2,
                          color: fg.withAlpha(190),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// 겹치는 블록을 옆으로 나란히 배치하기 위한 간단한 레인 배정
  List<int> _assignLanes(List<GridBlock> sorted) {
    final laneEnds = <int>[];
    final result = <int>[];
    for (final b in sorted) {
      var lane = laneEnds.indexWhere((end) => end <= b.startMinute);
      if (lane == -1) {
        laneEnds.add(b.endMinute);
        lane = laneEnds.length - 1;
      } else {
        laneEnds[lane] = b.endMinute;
      }
      result.add(lane);
    }
    return result;
  }
}

// ---------------------------------------------------------------------------
// 월간 달력
// ---------------------------------------------------------------------------

class MonthItem {
  const MonthItem({
    required this.label,
    required this.tone,
    this.icon,
    this.onTap,
  });
  final VoidCallback? onTap;
  final String label;
  final ToneColor tone;
  final IconData? icon;
}

/// 월간 달력. 날짜 칸에 일정 이름을 바로 보여준다.
///
/// - 날짜 클릭: 선택 / 이미 선택된 날짜를 다시 클릭: [onAddRange] (하루)
/// - 드래그(마우스) / 길게 눌러 드래그(터치): 여러 날 선택 후 [onAddRange]
class MonthGrid extends StatefulWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.selected,
    required this.onSelect,
    required this.itemsFor,
    this.onAddRange,
    this.today,
    this.cellHeight = 82,
  });

  final DateTime month;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;
  final List<MonthItem> Function(DateTime date) itemsFor;
  final void Function(DateTime start, DateTime end)? onAddRange;
  final DateTime? today;
  final double cellHeight;

  @override
  State<MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends State<MonthGrid> {
  DateTime? _dragFrom;
  DateTime? _dragTo;
  bool _mouseDown = false;
  bool _suppressTap = false;
  PointerDeviceKind? _lastKind;

  DateTime get _gridStart =>
      startOfWeek(DateTime(widget.month.year, widget.month.month, 1));

  int get _rows {
    final first = DateTime(widget.month.year, widget.month.month, 1);
    final days = DateTime(widget.month.year, widget.month.month + 1, 0).day;
    return ((first.weekday - 1 + days) / 7).ceil();
  }

  DateTime _dateAt(Offset local, double width) {
    final col = (local.dx / (width / 7)).floor().clamp(0, 6).toInt();
    final row = (local.dy / (widget.cellHeight + 2))
        .floor()
        .clamp(0, _rows - 1)
        .toInt();
    return _gridStart.add(Duration(days: row * 7 + col));
  }

  bool _inDrag(DateTime d) {
    final a = _dragFrom;
    final b = _dragTo;
    if (a == null || b == null) return false;
    if (_mouseDown && sameDate(a, b)) return false; // 단순 클릭 중에는 표시하지 않음
    final s = a.isBefore(b) ? a : b;
    final e = a.isBefore(b) ? b : a;
    return !d.isBefore(s) && !d.isAfter(e);
  }

  void _finish({required bool force}) {
    final a = _dragFrom;
    final b = _dragTo;
    setState(() {
      _dragFrom = null;
      _dragTo = null;
    });
    if (a == null || b == null || widget.onAddRange == null) return;
    final moved = !sameDate(a, b);
    if (!moved && !force) return;
    _suppressTap = true;
    widget.onAddRange!(a.isBefore(b) ? a : b, a.isBefore(b) ? b : a);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          for (var d = 0; d < 7; d++)
            Expanded(
              child: Center(
                child: Text(
                  weekdayLabels[d],
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: d == 6
                        ? fixedColor
                        : (d == 5 ? const Color(0xFF3B82F6) : appMuted),
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final dragEnabled = widget.onAddRange != null;
          final grid = Column(
            children: [
              for (var r = 0; r < _rows; r++)
                Row(
                  children: [
                    for (var d = 0; d < 7; d++)
                      Expanded(
                        child: _day(
                          _gridStart.add(Duration(days: r * 7 + d)),
                          width / 7,
                        ),
                      ),
                  ],
                ),
            ],
          );

          return Listener(
            onPointerDown: (e) {
              _lastKind = e.kind;
              _suppressTap = false;
              if (dragEnabled &&
                  e.kind == PointerDeviceKind.mouse &&
                  e.buttons == kPrimaryMouseButton) {
                _mouseDown = true;
                final d = _dateAt(e.localPosition, width);
                setState(() {
                  _dragFrom = d;
                  _dragTo = d;
                });
              }
            },
            onPointerMove: (e) {
              if (!_mouseDown) return;
              final d = _dateAt(e.localPosition, width);
              if (_dragTo == null || !sameDate(d, _dragTo!)) {
                setState(() => _dragTo = d);
              }
            },
            onPointerUp: (_) {
              if (_mouseDown) {
                _mouseDown = false;
                _finish(force: false);
              }
            },
            onPointerCancel: (_) => _mouseDown = false,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                if (_suppressTap) {
                  _suppressTap = false;
                  return;
                }
                final date = _dateAt(details.localPosition, width);
                if (sameDate(date, widget.selected) &&
                    widget.onAddRange != null) {
                  widget.onAddRange!(date, date);
                } else {
                  widget.onSelect(date);
                }
              },
              onLongPressStart: !dragEnabled
                  ? null
                  : (details) {
                      if (_lastKind == PointerDeviceKind.mouse) return;
                      final d = _dateAt(details.localPosition, width);
                      setState(() {
                        _dragFrom = d;
                        _dragTo = d;
                      });
                    },
              onLongPressMoveUpdate: !dragEnabled
                  ? null
                  : (details) {
                      if (_lastKind == PointerDeviceKind.mouse) return;
                      final d = _dateAt(details.localPosition, width);
                      if (_dragTo == null || !sameDate(d, _dragTo!)) {
                        setState(() => _dragTo = d);
                      }
                    },
              onLongPressEnd: !dragEnabled
                  ? null
                  : (_) {
                      if (_lastKind == PointerDeviceKind.mouse) return;
                      _finish(force: true);
                    },
              child: MouseRegion(cursor: SystemMouseCursors.click, child: grid),
            ),
          );
        },
      ),
    ],
  );

  Widget _day(DateTime date, double cellWidth) {
    final inMonth = date.month == widget.month.month;
    final isSelected = sameDate(date, widget.selected);
    final isToday = widget.today != null && sameDate(date, widget.today!);
    final dragging = _inDrag(date);
    final items = inMonth ? widget.itemsFor(date) : const <MonthItem>[];
    final maxItems = math.max(1, ((widget.cellHeight - 26) / 16).floor());
    final visible = items.length > maxItems
        ? items.take(maxItems - 1).toList()
        : items;
    final hidden = items.length - visible.length;
    final showIcon = cellWidth >= 70;
    final weekday = date.weekday;
    final dayColor = !inMonth
        ? const Color(0xFFC3C8D6)
        : (weekday == 7
              ? fixedColor
              : (weekday == 6 ? const Color(0xFF3B82F6) : appInk));

    return Container(
      height: widget.cellHeight,
      margin: const EdgeInsets.all(1),
      padding: const EdgeInsets.fromLTRB(3, 3, 3, 2),
      decoration: BoxDecoration(
        color: dragging
            ? appPrimary.withAlpha(45)
            : (isSelected
                  ? appPrimary.withAlpha(18)
                  : (inMonth ? Colors.white : const Color(0xFFFAFBFD))),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: dragging || isSelected ? appPrimary : const Color(0xFFEEF0F6),
          width: dragging || isSelected ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: isToday ? appPrimary : Colors.transparent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${date.day}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: isToday ? Colors.white : dayColor,
                  ),
                ),
              ),
              const Spacer(),
              if (isSelected && widget.onAddRange != null)
                const Icon(
                  Icons.add_circle_rounded,
                  size: 14,
                  color: appPrimary,
                ),
            ],
          ),
          const SizedBox(height: 3),
          for (final item in visible)
            GestureDetector(
              onTap: item.onTap,
              child: Container(
                height: 14,
                margin: const EdgeInsets.only(bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 3),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: item.tone.background,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: _labelWithIcon(
                  item.label,
                  showIcon ? item.icon : null,
                  item.tone.foreground,
                  size: 9,
                ),
              ),
            ),
          if (hidden > 0)
            Text(
              '+$hidden',
              style: const TextStyle(
                fontSize: 9,
                color: appMuted,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}
