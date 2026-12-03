import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'friends_screen.dart';
import 'meeting_poll.dart';

void openRecommendPage(
  BuildContext context,
  PlannerStore store,
  PlannerGroup group, {
  GroupMeeting? editing,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          RecommendPage(store: store, groupId: group.id, editing: editing),
    ),
  );
}

/// 그룹 일정 추천
/// 1) AI가 한 줄 요청을 조건으로 바꾼다  2) 알고리즘이 후보를 계산한다  3) 사용자가 골라 확정한다
class RecommendPage extends StatefulWidget {
  const RecommendPage({
    super.key,
    required this.store,
    required this.groupId,
    this.editing,
  });
  final GroupMeeting? editing;
  final PlannerStore store;
  final String groupId;

  @override
  State<RecommendPage> createState() => _RecommendPageState();
}

class _RecommendPageState extends State<RecommendPage> {
  final requestController = TextEditingController();
  late final titleController = TextEditingController(
    text: widget.editing?.title ?? '회의',
  );
  late final durationController = TextEditingController(text: '$duration');
  late int duration = widget.editing == null
      ? 60
      : widget.editing!.endMinute - widget.editing!.startMinute;
  late DateTime rangeStart = widget.store.today;
  late DateTime rangeEnd = widget.store.today.add(const Duration(days: 6));
  DayPart dayPart = DayPart.any;

  bool parsing = false;
  bool aiFilled = false;
  List<TimeSuggestion>? results;
  int? selectedIndex;

  PlannerStore get store => widget.store;

  static const durations = [30, 60, 90, 120, 180];
  static const examples = [
    '다음 주에 2시간 회의, 웬만하면 저녁',
    '이번 주 안에 1시간 미팅',
    '주말 오후 스터디 3시간',
  ];

  @override
  void dispose() {
    requestController.dispose();
    titleController.dispose();
    durationController.dispose();
    super.dispose();
  }

  Future<void> parseRequest() async {
    if (requestController.text.trim().isEmpty) return;
    setState(() => parsing = true);
    final parsed = await store.assistant.parseMeetingRequest(
      requestController.text,
    );
    if (!mounted) return;
    setState(() {
      parsing = false;
      aiFilled = true;
      titleController.text = parsed.title;
      duration = parsed.durationMinutes;
      durationController.text = duration.toString();
      rangeStart = parsed.rangeStart;
      rangeEnd = parsed.rangeEnd;
      dayPart = parsed.dayPart;
    });
    if (store.assistant.analysisIssue case final issue?) {
      showMessage(context, issue);
    }
    run();
  }

  void run() {
    final group = store.groupById(widget.groupId);
    if (group == null) return;
    if (duration < 1 || duration > 1440) {
      showMessage(context, '소요 시간을 1~1440분 사이로 입력해 주세요.');
      return;
    }
    setState(() {
      results = store.recommend(
        group,
        MeetingRequest(
          title: titleController.text,
          durationMinutes: duration,
          rangeStart: rangeStart,
          rangeEnd: rangeEnd,
          dayPart: dayPart,
        ),
        replacing: widget.editing,
      );
      selectedIndex = results!.isEmpty ? null : 0;
    });
  }

  void _changeConditions(VoidCallback update) {
    setState(() {
      update();
      results = null;
      selectedIndex = null;
    });
  }

  void confirm(PlannerGroup group) {
    final list = results;
    final index = selectedIndex;
    if (list == null || index == null) return;
    final s = list[index];
    store.confirmMeeting(
      group,
      titleController.text,
      s,
      replacing: widget.editing,
    );
    Navigator.pop(context);
    showMessage(
      context,
      '${formatDate(s.date, weekday: true)} ${formatTimeRange(s.startMinute, s.endMinute)}로 확정했어요. 멤버 모두의 일정에 추가돼요.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final group = store.groupById(widget.groupId);
    if (group == null) {
      return const Scaffold(body: Center(child: Text('그룹을 찾을 수 없어요.')));
    }
    final members = store.membersOf(group);

    final form = SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '어떤 일정을 잡을까요?',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: appInk,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: requestController,
            onSubmitted: (_) => parseRequest(),
            decoration: InputDecoration(
              hintText: '예) 다음 주에 2시간 회의, 웬만하면 저녁',
              prefixIcon: const Icon(Icons.auto_awesome, color: appPrimary),
              suffixIcon: parsing
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.send_rounded),
                      onPressed: parseRequest,
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in examples)
                ActionChip(
                  label: Text(e, style: const TextStyle(fontSize: 12)),
                  onPressed: () {
                    requestController.text = e;
                    parseRequest();
                  },
                ),
            ],
          ),
          const Divider(height: 30),
          Row(
            children: [
              const Text(
                '조건',
                style: TextStyle(fontWeight: FontWeight.w800, color: appInk),
              ),
              const SizedBox(width: 8),
              if (aiFilled) Pill(store.assistant.engineName),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: titleController,
            decoration: const InputDecoration(labelText: '일정 이름'),
          ),
          const SizedBox(height: 14),
          const Text(
            '소요 시간',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: appInk,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in {
                ...durations,
                if (duration > 0 && duration <= 1440) duration,
              }.toList()..sort())
                ChoiceChip(
                  label: Text(formatDuration(d)),
                  selected: duration == d,
                  onSelected: (_) {
                    durationController.text = d.toString();
                    _changeConditions(() => duration = d);
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: durationController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: const InputDecoration(labelText: '직접 입력 (분)'),
            onChanged: (value) =>
                _changeConditions(() => duration = int.tryParse(value) ?? 0),
          ),
          const SizedBox(height: 14),
          const Text(
            '기간',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: appInk,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range, size: 18),
            label: Text(
              '${formatDate(rangeStart, weekday: true)} ~ ${formatDate(rangeEnd, weekday: true)}',
            ),
            onPressed: () async {
              final today = store.today;
              final latest = today.add(const Duration(days: 120));
              final range =
                  rangeStart.isBefore(today) ||
                      rangeEnd.isAfter(latest) ||
                      rangeEnd.isBefore(rangeStart)
                  ? null
                  : DateTimeRange(start: rangeStart, end: rangeEnd);
              final picked = await showDateRangePicker(
                context: context,
                firstDate: today,
                lastDate: latest,
                initialDateRange: range,
              );
              if (mounted && picked != null) {
                _changeConditions(() {
                  rangeStart = picked.start;
                  rangeEnd = picked.end;
                });
              }
            },
          ),
          const SizedBox(height: 14),
          const Text(
            '시간대',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: appInk,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          SegmentedButton<DayPart>(
            showSelectedIcon: false,
            segments: [
              for (final p in DayPart.values)
                ButtonSegment(value: p, label: Text(p.label)),
            ],
            selected: {dayPart},
            onSelectionChanged: (s) =>
                _changeConditions(() => dayPart = s.first),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: run,
            icon: const Icon(Icons.search),
            label: const Text('추천 시간 찾기'),
          ),
          const SizedBox(height: 16),
          const Text(
            '반영되는 멤버 설정',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: appInk,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          for (final m in members)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${store.nameOf(m.id)} · ${preferenceSummary(m)}',
                style: const TextStyle(color: appMuted, fontSize: 12),
              ),
            ),
        ],
      ),
    );

    final list = results;
    final resultPanel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (list == null)
          const SurfaceCard(
            child: EmptyMessage(
              icon: Icons.auto_awesome_outlined,
              message: '조건을 입력하고 추천을 받아보세요.',
            ),
          )
        else if (list.isEmpty)
          const SurfaceCard(
            child: EmptyMessage(
              icon: Icons.search_off,
              message: '조건에 맞는 시간이 없어요.\n기간을 늘리거나 시간대를 "상관없음"으로 바꿔보세요.',
            ),
          )
        else ...[
          Text(
            '추천 후보 ${list.length}개',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: appInk,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '점수가 높을수록 멤버들의 설정에 잘 맞아요. 하나를 골라 확정하세요.',
            style: TextStyle(color: appMuted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < list.length; i++) ...[
            _suggestionCard(list[i], i, members.length),
            const SizedBox(height: 10),
          ],
          if (group.ownerId == PlannerStore.meId &&
              widget.editing == null &&
              list.length > 1)
            OutlinedButton.icon(
              icon: const Icon(Icons.poll_outlined),
              label: const Text('후보로 그룹 투표 만들기'),
              onPressed: () async {
                final picked = <int>{for (var i = 0; i < list.length; i++) i};
                DateTime? deadline;
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => StatefulBuilder(
                    builder: (context, update) => AlertDialog(
                      title: const Text('투표 후보 선택'),
                      content: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.timer_outlined),
                              label: Text(
                                deadline == null
                                    ? '투표 종료 시간 선택'
                                    : pollDeadlineLabel(deadline!),
                              ),
                              onPressed: () async {
                                final today = store.today;
                                final day = await showDatePicker(
                                  context: context,
                                  firstDate: today,
                                  lastDate: DateTime(
                                    today.year + 1,
                                    today.month,
                                    today.day,
                                  ),
                                  initialDate: deadline?.toLocal() ?? today,
                                );
                                if (!context.mounted || day == null) return;
                                final time = await showTimePicker(
                                  context: context,
                                  initialTime: TimeOfDay.fromDateTime(
                                    deadline?.toLocal() ??
                                        store.now.add(const Duration(hours: 1)),
                                  ),
                                );
                                if (!context.mounted || time == null) return;
                                final selected = DateTime(
                                  day.year,
                                  day.month,
                                  day.day,
                                  time.hour,
                                  time.minute,
                                );
                                if (!selected.isAfter(store.now)) {
                                  showMessage(
                                    context,
                                    '현재보다 늦은 종료 시간을 선택해 주세요.',
                                  );
                                  return;
                                }
                                update(() => deadline = selected);
                              },
                            ),
                            for (var i = 0; i < list.length; i++)
                              CheckboxListTile(
                                title: Text(pollOptionLabel(list[i])),
                                value: picked.contains(i),
                                onChanged: (enabled) => update(
                                  () => enabled == true
                                      ? picked.add(i)
                                      : picked.remove(i),
                                ),
                              ),
                          ],
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('취소'),
                        ),
                        FilledButton(
                          onPressed: picked.length < 2 || deadline == null
                              ? null
                              : () => Navigator.pop(dialogContext, true),
                          child: const Text('투표 열기'),
                        ),
                      ],
                    ),
                  ),
                );
                if (!context.mounted || confirmed != true) return;
                final poll = store.createPoll(group, titleController.text, [
                  for (var i = 0; i < list.length; i++)
                    if (picked.contains(i)) list[i],
                ], deadline: deadline);
                if (poll == null) showMessage(context, '종료 시간을 다시 확인해 주세요.');
                if (poll != null) {
                  openMeetingPoll(context, store, group.id, poll.id);
                }
              },
            ),
          FilledButton.icon(
            onPressed:
                selectedIndex == null || group.ownerId != PlannerStore.meId
                ? null
                : () => confirm(group),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('선택한 시간으로 확정'),
          ),
        ],
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text('${group.name} · 시간 추천')),
      body: PageBody(
        children: [
          LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth < 900) {
                return Column(
                  children: [form, const SizedBox(height: 16), resultPanel],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: form),
                  const SizedBox(width: 16),
                  Expanded(child: resultPanel),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _suggestionCard(TimeSuggestion s, int index, int memberCount) {
    final selected = selectedIndex == index;
    final scoreColor = s.score >= 80
        ? flexibleColor
        : (s.score >= 55 ? markerColor : fixedColor);
    return Material(
      color: selected ? const Color(0xFFF0F1FF) : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => selectedIndex = index),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? appPrimary : appLine,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: selected ? appPrimary : appMuted,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          formatDate(s.date, weekday: true),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: appInk,
                            fontSize: 15,
                          ),
                        ),
                        Text(
                          formatTimeRange(s.startMinute, s.endMinute),
                          style: const TextStyle(color: appMuted),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${s.score}점',
                        style: TextStyle(
                          color: scoreColor,
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                      Text(
                        '${s.availableNames.length}/$memberCount명 가능',
                        style: TextStyle(
                          color: s.everyoneAvailable
                              ? flexibleColor
                              : fixedColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final r in s.reasons)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  ', style: TextStyle(color: appMuted)),
                      Expanded(
                        child: Text(
                          r,
                          style: const TextStyle(
                            color: appInk,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
