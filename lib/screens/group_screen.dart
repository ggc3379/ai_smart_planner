import 'package:flutter/material.dart';

import '../components.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'friends_screen.dart';
import 'meeting_poll.dart';
import 'recommend_page.dart';

void openGroupDetail(
  BuildContext context,
  PlannerStore store,
  PlannerGroup group,
) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => GroupDetailPage(store: store, groupId: group.id),
    ),
  );
}

Future<void> showCreateGroupDialog(
  BuildContext context,
  PlannerStore store, {
  Set<String> preselected = const {},
  PlannerGroup? editing,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _CreateGroupDialog(
      store: store,
      preselected: preselected,
      editing: editing,
    ),
  );
}

class _CreateGroupDialog extends StatefulWidget {
  const _CreateGroupDialog({
    required this.store,
    required this.preselected,
    this.editing,
  });
  final PlannerGroup? editing;
  final PlannerStore store;
  final Set<String> preselected;

  @override
  State<_CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends State<_CreateGroupDialog> {
  late final nameController = TextEditingController(text: widget.editing?.name);
  late final descController = TextEditingController(
    text: widget.editing?.description,
  );
  late final Set<String> selected = {...widget.preselected};

  @override
  void dispose() {
    nameController.dispose();
    descController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final friends = widget.store.friends;
    return AlertDialog(
      title: Text(widget.editing == null ? '새 그룹 만들기' : '그룹 정보 수정'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: '그룹 이름',
                  hintText: '예) 캡스톤 3조',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descController,
                decoration: const InputDecoration(labelText: '설명 (선택)'),
              ),
              if (widget.editing == null) ...[
                const SizedBox(height: 16),
                const Text(
                  '친구 초대',
                  style: TextStyle(fontWeight: FontWeight.w700, color: appInk),
                ),
                const SizedBox(height: 8),
                if (friends.isEmpty)
                  const Text(
                    '먼저 친구를 추가해 주세요.',
                    style: TextStyle(color: appMuted),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in friends)
                        FilterChip(
                          avatar: CircleAvatar(
                            child: Text(
                              f.initial,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                          label: Text(f.name),
                          selected: selected.contains(f.id),
                          onSelected: (on) => setState(
                            () =>
                                on ? selected.add(f.id) : selected.remove(f.id),
                          ),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            if (nameController.text.trim().isEmpty) {
              showMessage(context, '그룹 이름을 입력해 주세요.');
              return;
            }
            final editing = widget.editing;
            if (editing != null) {
              widget.store.updateGroup(
                editing,
                nameController.text,
                descController.text,
              );
              Navigator.pop(context);
              return;
            }
            final group = widget.store.createGroup(
              nameController.text,
              descController.text,
              selected,
            );
            final navContext = Navigator.of(context).context;
            Navigator.pop(context);
            openGroupDetail(navContext, widget.store, group);
          },
          child: Text(widget.editing == null ? '만들기' : '저장'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 그룹 목록
// ---------------------------------------------------------------------------

class GroupsScreen extends StatelessWidget {
  const GroupsScreen({super.key, required this.store});
  final PlannerStore store;

  @override
  Widget build(BuildContext context) {
    final groups = store.myGroups;
    return PageBody(
      children: [
        PageHeading(
          title: '그룹',
          subtitle: '멤버들의 일정을 모아 한눈에 보고, 새 일정을 넣으면 모두에게 맞는 시간을 추천해요.',
          trailing: FilledButton.icon(
            onPressed: () => showCreateGroupDialog(context, store),
            icon: const Icon(Icons.add),
            label: const Text('새 그룹'),
          ),
        ),
        if (groups.isEmpty)
          SurfaceCard(
            child: EmptyMessage(
              icon: Icons.groups_outlined,
              message: '아직 그룹이 없어요.',
            ),
          )
        else
          LayoutBuilder(
            builder: (context, c) {
              final columns = c.maxWidth >= 760 ? 2 : 1;
              final width = (c.maxWidth - (columns - 1) * 14) / columns;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (final g in groups)
                    SizedBox(width: width, child: _groupCard(context, g)),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _groupCard(BuildContext context, PlannerGroup g) {
    final members = store.membersOf(g);
    final next = g.meetings
        .where((m) => !m.startDateTime.isBefore(store.now))
        .toList();
    return SurfaceCard(
      onTap: () => openGroupDetail(context, store, g),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 38,
                decoration: BoxDecoration(
                  color: g.color,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: appInk,
                        fontSize: 16,
                      ),
                    ),
                    if (g.description.isNotEmpty)
                      Text(
                        g.description,
                        style: const TextStyle(color: appMuted, fontSize: 12),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final m in members.take(6))
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: PersonAvatar(person: m, size: 30, color: g.color),
                ),
              const SizedBox(width: 6),
              Text(
                '${members.length}명',
                style: const TextStyle(color: appMuted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            next.isEmpty
                ? '예정된 그룹 일정 없음'
                : '다음 일정: ${next.first.title} · ${formatDate(next.first.date, weekday: true)} ${formatTime(next.first.startMinute)}',
            style: const TextStyle(
              color: appInk,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => openGroupDetail(context, store, g),
                  child: const Text('일정 현황'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => openRecommendPage(context, store, g),
                  icon: const Icon(Icons.auto_awesome, size: 18),
                  label: const Text('시간 추천'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 그룹 상세: 멤버 일정 현황판
// ---------------------------------------------------------------------------

class GroupDetailPage extends StatefulWidget {
  const GroupDetailPage({
    super.key,
    required this.store,
    required this.groupId,
  });
  final PlannerStore store;
  final String groupId;

  @override
  State<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends State<GroupDetailPage> {
  late DateTime weekStart = startOfWeek(widget.store.today);

  PlannerStore get store => widget.store;

  late DateTime selectedDate = store.today;
  bool monthly = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final group = store.groupById(widget.groupId);
      if (group == null) {
        return const Scaffold(body: Center(child: Text('그룹을 찾을 수 없어요.')));
      }
      final members = store.membersOf(group);

      // 요일별로 멤버 일정을 미리 모아 둔다 (이 그룹의 확정 일정은 블록으로 따로 그림)
      final perDay = <List<BusySlot>>[
        for (var d = 0; d < 7; d++)
          [
            for (final m in members)
              ...store
                  .busyFor(m.id, weekStart.add(Duration(days: d)))
                  .where(
                    (s) =>
                        s.kind != ScheduleKind.marker && s.groupId != group.id,
                  ),
          ],
      ];

      Color? heat(int d, int minute) {
        final fixed = <String>{};
        final flexible = <String>{};
        for (final s in perDay[d]) {
          if (!intervalsOverlap(
            minute,
            minute + 30,
            s.startMinute,
            s.endMinute,
          )) {
            continue;
          }
          (s.kind == ScheduleKind.fixed ? fixed : flexible).add(s.ownerId);
        }
        if (fixed.isEmpty && flexible.isEmpty) {
          return flexibleColor.withAlpha(22);
        }
        if (fixed.isEmpty) return markerColor.withAlpha(45);
        final ratio = fixed.length / members.length;
        return fixedColor.withAlpha((40 + 170 * ratio).round());
      }

      final meetingBlocks = <GridBlock>[
        for (final m in group.meetings)
          if (!m.date.isBefore(weekStart) &&
              m.date.isBefore(weekStart.add(const Duration(days: 7))))
            GridBlock(
              dayIndex: m.date.difference(weekStart).inDays,
              startMinute: m.startMinute,
              endMinute: m.endMinute,
              label: m.title,
              tone: toneForColor(group.color),
              icon: Icons.groups_rounded,
              onTap: () => _meetingSheet(context, group, m),
            ),
      ];

      final board = monthly
          ? _monthBoard(group, members)
          : SurfaceCard(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => setState(
                          () => weekStart = weekStart.subtract(
                            const Duration(days: 7),
                          ),
                        ),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Text(
                          '${formatDate(weekStart)} ~ ${formatDate(weekStart.add(const Duration(days: 6)))}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: appInk,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(
                          () => weekStart = weekStart.add(
                            const Duration(days: 7),
                          ),
                        ),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  WeekGrid(
                    weekStart: weekStart,
                    today: store.today,
                    heat: heat,
                    blocks: meetingBlocks,
                    onCellTap: (d, minute) => _cellSheet(
                      context,
                      group,
                      members,
                      weekStart.add(Duration(days: d)),
                      minute,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      _legend(flexibleColor.withAlpha(60), '모두 가능'),
                      _legend(markerColor.withAlpha(90), '조정 가능한 일정만 있음'),
                      _legend(fixedColor.withAlpha(120), '고정 일정 (진할수록 많은 인원)'),
                      _legend(meetingColor, '확정된 그룹 일정'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '칸을 누르면 누가 바쁜지 볼 수 있어요.',
                    style: TextStyle(color: appMuted, fontSize: 11),
                  ),
                ],
              ),
            );

      final side = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AiBanner(
            title: '새 일정 시간 추천',
            message: '"다음 주 2시간 회의, 저녁이면 좋겠어"처럼 입력하면 멤버 설정에 맞춰 후보를 골라 드려요.',
            action: FilledButton(
              onPressed: () => openRecommendPage(context, store, group),
              child: const Text('추천'),
            ),
          ),
          const SectionTitle('멤버'),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (final m in members)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: PersonAvatar(person: m, color: group.color),
                    title: Text(
                      m.id == PlannerStore.meId ? '${m.name} (나)' : m.name,
                    ),
                    subtitle: Text(
                      preferenceSummary(m),
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!m.shareDetails)
                          const Icon(
                            Icons.lock_outline,
                            size: 16,
                            color: appMuted,
                          ),
                        if (group.ownerId == PlannerStore.meId &&
                            m.id != PlannerStore.meId)
                          IconButton(
                            tooltip: '멤버 제거',
                            icon: const Icon(Icons.person_remove_outlined),
                            onPressed: () async {
                              if (await _confirmAction(
                                    context,
                                    '${m.name}님을 그룹에서 제거할까요?',
                                  ) &&
                                  mounted) {
                                store.removeMember(group, m.id);
                              }
                            },
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (group.polls.isNotEmpty) ...[
            const SectionTitle('모임 시간 투표'),
            SurfaceCard(
              child: Column(
                children: [
                  for (final poll in group.polls.reversed)
                    ListTile(
                      leading: const Icon(Icons.poll_outlined),
                      title: Text(poll.title),
                      subtitle: Text(
                        poll.closed
                            ? '확정됨'
                            : poll.expiredAt(store.now)
                            ? '투표 마감'
                            : '${poll.ballots.length}/${poll.voterIds.length}명 투표',
                      ),
                      onTap: () =>
                          openMeetingPoll(context, store, group.id, poll.id),
                    ),
                ],
              ),
            ),
          ],
          const SectionTitle('확정된 일정'),
          SurfaceCard(
            child: group.meetings.isEmpty
                ? const EmptyMessage(
                    icon: Icons.event_busy_outlined,
                    message: '아직 확정된 일정이 없어요.',
                  )
                : Column(
                    children: [
                      for (final m in group.meetings)
                        SlotTile(
                          title: m.title,
                          timeLabel:
                              '${formatDate(m.date, weekday: true)} · ${formatTimeRange(m.startMinute, m.endMinute)}',
                          kind: ScheduleKind.fixed,
                          isMeeting: true,
                          tone: toneForColor(group.color),
                          onTap: () => _meetingSheet(context, group, m),
                        ),
                    ],
                  ),
          ),
        ],
      );

      return Scaffold(
        appBar: AppBar(
          title: Text(group.name),
          actions: [
            if (group.ownerId == PlannerStore.meId)
              IconButton(
                tooltip: '멤버 초대',
                icon: const Icon(Icons.person_add_alt_1_outlined),
                onPressed: () => _inviteDialog(context, group),
              ),
            PopupMenuButton<String>(
              onSelected: (action) async {
                if (action == 'edit') {
                  await showCreateGroupDialog(context, store, editing: group);
                  return;
                }
                final deleting = action == 'delete';
                if (!await _confirmAction(
                      context,
                      deleting ? '그룹과 확정 일정을 삭제할까요?' : '그룹에서 나갈까요?',
                    ) ||
                    !context.mounted) {
                  return;
                }
                Navigator.pop(context);
                if (deleting) {
                  store.deleteGroup(group);
                } else {
                  store.leaveGroup(group);
                }
              },
              itemBuilder: (_) => [
                if (group.ownerId == PlannerStore.meId) ...[
                  const PopupMenuItem(value: 'edit', child: Text('그룹 정보 수정')),
                  const PopupMenuItem(value: 'delete', child: Text('그룹 삭제')),
                ] else
                  const PopupMenuItem(value: 'leave', child: Text('그룹 나가기')),
              ],
            ),
          ],
        ),
        body: PageBody(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('주간 현황')),
                  ButtonSegment(value: true, label: Text('월간 캘린더')),
                ],
                selected: {monthly},
                onSelectionChanged: (value) =>
                    setState(() => monthly = value.single),
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, c) {
                if (c.maxWidth < 900) {
                  return Column(
                    children: [board, const SizedBox(height: 14), side],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: board),
                    const SizedBox(width: 14),
                    Expanded(flex: 2, child: side),
                  ],
                );
              },
            ),
          ],
        ),
      );
    },
  );

  Future<bool> _confirmAction(BuildContext context, String title) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('확인'),
            ),
          ],
        ),
      ) ??
      false;

  Widget _monthBoard(PlannerGroup group, List<Person> members) {
    final month = DateTime(selectedDate.year, selectedDate.month);
    final meetings = group.meetings.where(
      (meeting) => sameDate(meeting.date, selectedDate),
    );
    final slotsByMember = {
      for (final member in members)
        member: store
            .busyFor(member.id, selectedDate)
            .where((slot) => slot.groupId != group.id)
            .toList(),
    };
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '이전 달',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => selectedDate = DateTime(month.year, month.month - 1),
                ),
              ),
              Expanded(
                child: Text(
                  '${month.year}년 ${month.month}월',
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: '다음 달',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(
                  () => selectedDate = DateTime(month.year, month.month + 1),
                ),
              ),
            ],
          ),
          MonthGrid(
            month: month,
            selected: selectedDate,
            today: store.today,
            onSelect: (date) => setState(() => selectedDate = date),
            itemsFor: (date) => [
              for (final meeting in group.meetings)
                if (sameDate(meeting.date, date))
                  MonthItem(
                    label: meeting.title,
                    tone: toneForColor(group.color),
                  ),
              for (final member in members)
                if (store
                    .busyFor(member.id, date)
                    .any((slot) => slot.groupId != group.id))
                  MonthItem(
                    label: store.nameOf(member.id),
                    tone: toneForColor(appMuted),
                  ),
            ],
          ),
          SectionTitle('${formatDate(selectedDate, weekday: true)} 일정'),
          for (final meeting in meetings)
            SlotTile(
              title: meeting.title,
              timeLabel: formatTimeRange(
                meeting.startMinute,
                meeting.endMinute,
              ),
              kind: ScheduleKind.fixed,
              isMeeting: true,
              onTap: () => _meetingSheet(context, group, meeting),
            ),
          for (final entry in slotsByMember.entries)
            for (final slot in entry.value)
              SlotTile(
                title:
                    '${store.nameOf(entry.key.id)} · ${store.visibleTitle(slot)}',
                timeLabel: slotTimeLabel(slot),
                kind: slot.kind,
              ),
          if (meetings.isEmpty &&
              slotsByMember.values.every((slots) => slots.isEmpty))
            const Text('등록된 일정이 없어요.'),
        ],
      ),
    );
  }

  Widget _legend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(color: appMuted, fontSize: 11)),
    ],
  );

  void _cellSheet(
    BuildContext context,
    PlannerGroup group,
    List<Person> members,
    DateTime date,
    int minute,
  ) {
    final busy = store.groupBusyAt(group, date, minute, minute + 30);
    final busyIds = busy.map((s) => s.ownerId).toSet();
    final free = members.where((m) => !busyIds.contains(m.id)).toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${formatDate(date, weekday: true)} ${formatTimeRange(minute, minute + 30)}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: appInk,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '가능 ${free.length}명',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: flexibleColor,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in free) Chip(label: Text(store.nameOf(m.id))),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '일정 있음 ${busyIds.length}명',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: fixedColor,
                ),
              ),
              for (final s in busy)
                SlotTile(
                  title:
                      '${store.nameOf(s.ownerId)} · ${store.visibleTitle(s)}',
                  timeLabel: slotTimeLabel(s),
                  kind: s.kind,
                  isMeeting: s.source == BusySource.meeting,
                  tone: slotTone(s, store.visibleTitle(s)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _meetingSheet(
    BuildContext context,
    PlannerGroup group,
    GroupMeeting meeting,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                meeting.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: appInk,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${group.name} · ${formatDate(meeting.date, weekday: true)} ${formatTimeRange(meeting.startMinute, meeting.endMinute)}',
                style: const TextStyle(color: appMuted),
              ),
              const SizedBox(height: 18),
              if (group.ownerId == PlannerStore.meId)
                OutlinedButton.icon(
                  icon: const Icon(Icons.edit_calendar_outlined),
                  label: const Text('모임 시간 다시 추천'),
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    openRecommendPage(context, store, group, editing: meeting);
                  },
                ),
              if (group.ownerId == PlannerStore.meId)
                OutlinedButton.icon(
                  icon: const Icon(Icons.event_busy_outlined),
                  label: const Text('일정 취소'),
                  onPressed: () {
                    store.cancelMeeting(group, meeting);
                    Navigator.pop(sheetContext);
                    showMessage(context, '그룹 일정을 취소했어요.');
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _inviteDialog(BuildContext context, PlannerGroup group) {
    final candidates = store.friends
        .where((f) => !group.memberIds.contains(f.id))
        .toList();
    final picked = <String>{};
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('멤버 초대'),
          content: candidates.isEmpty
              ? const Text('초대할 수 있는 친구가 없어요.')
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in candidates)
                      FilterChip(
                        label: Text(f.name),
                        selected: picked.contains(f.id),
                        onSelected: (on) => setDialogState(
                          () => on ? picked.add(f.id) : picked.remove(f.id),
                        ),
                      ),
                  ],
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('닫기'),
            ),
            if (candidates.isNotEmpty)
              FilledButton(
                onPressed: () {
                  store.addMembers(group, picked);
                  Navigator.pop(dialogContext);
                },
                child: const Text('초대'),
              ),
          ],
        ),
      ),
    );
  }
}
