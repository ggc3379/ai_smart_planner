import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'group_screen.dart';
import 'input_sheets.dart';
import 'recommend_page.dart';
import 'schedule_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.store, required this.goTo});
  final PlannerStore store;
  final ValueChanged<int> goTo;

  @override
  Widget build(BuildContext context) {
    final todaySlots = store.busyFor(PlannerStore.meId, store.today);
    final upcoming = store.upcomingMeetings();
    final requests = store.incomingRequests
        .map(store.person)
        .whereType<Person>()
        .toList();

    final todayCard = SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '오늘 내 일정',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: appInk,
                    fontSize: 16,
                  ),
                ),
              ),
              TextButton(onPressed: () => goTo(1), child: const Text('전체 보기')),
            ],
          ),
          if (todaySlots.isEmpty)
            const EmptyMessage(
              icon: Icons.wb_sunny_outlined,
              message: '오늘은 등록된 일정이 없어요.',
            )
          else
            for (final s in todaySlots)
              SlotTile(
                title: s.title,
                timeLabel: slotTimeLabel(s),
                kind: s.kind,
                isMeeting: s.source == BusySource.meeting,
                tone: slotTone(s, s.title),
                onTap: () => showScheduleDetails(context, store, s),
              ),
        ],
      ),
    );

    final meetingCard = SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '다가오는 그룹 일정',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: appInk,
                    fontSize: 16,
                  ),
                ),
              ),
              TextButton(onPressed: () => goTo(3), child: const Text('그룹 보기')),
            ],
          ),
          if (upcoming.isEmpty)
            const EmptyMessage(
              icon: Icons.groups_outlined,
              message: '확정된 그룹 일정이 없어요.\n그룹에서 시간 추천을 받아보세요.',
            )
          else
            for (final (group, meeting) in upcoming)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: group.color.withAlpha(26),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          Text(
                            weekdayLabel(meeting.date.weekday),
                            style: TextStyle(
                              fontSize: 11,
                              color: group.color,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${meeting.date.day}',
                            style: TextStyle(
                              fontSize: 17,
                              color: group.color,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            meeting.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: appInk,
                            ),
                          ),
                          Text(
                            '${group.name} · ${formatTimeRange(meeting.startMinute, meeting.endMinute)}',
                            style: const TextStyle(
                              color: appMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );

    return PageBody(
      children: [
        PageHeading(
          title: '안녕하세요, ${store.me.name}님',
          subtitle:
              '${formatDate(store.today, weekday: true)} · 친구 ${store.friendIds.length}명 · 그룹 ${store.myGroups.length}개',
        ),
        AiBanner(
          title: '말하듯 입력하면 일정이 정리돼요',
          message: '"월수 10:30-12 자료구조", "다음 주 화요일 예비군"처럼 한 줄로 적어보세요.',
          action: FilledButton(
            onPressed: () => showQuickInputSheet(context, store),
            child: const Text('입력'),
          ),
        ),
        if (requests.isNotEmpty) ...[
          const SizedBox(height: 14),
          SurfaceCard(
            color: const Color(0xFFFFFBF2),
            child: Row(
              children: [
                const Icon(Icons.person_add_alt_1, color: markerColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${requests.map((p) => p.name).join(', ')}님이 친구 요청을 보냈어요.',
                    style: const TextStyle(
                      color: appInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(onPressed: () => goTo(2), child: const Text('확인')),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth < 760) {
              return Column(
                children: [todayCard, const SizedBox(height: 14), meetingCard],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: todayCard),
                const SizedBox(width: 14),
                Expanded(child: meetingCard),
              ],
            );
          },
        ),
        const SectionTitle('내 그룹'),
        if (store.myGroups.isEmpty)
          SurfaceCard(
            child: EmptyMessage(
              icon: Icons.group_add_outlined,
              message: '아직 그룹이 없어요. 그룹 탭에서 만들어보세요.',
            ),
          )
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final g in store.myGroups)
                SizedBox(
                  width: 320,
                  child: SurfaceCard(
                    onTap: () => openGroupDetail(context, store, g),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: g.color.withAlpha(30),
                          child: Icon(Icons.groups_rounded, color: g.color),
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
                                ),
                              ),
                              Text(
                                '멤버 ${g.memberIds.length}명 · 일정 ${g.meetings.length}개',
                                style: const TextStyle(
                                  color: appMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '시간 추천',
                          onPressed: () => openRecommendPage(context, store, g),
                          icon: const Icon(
                            Icons.auto_awesome,
                            color: appPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
