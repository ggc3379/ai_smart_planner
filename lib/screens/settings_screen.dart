import '../google_services.dart';

import 'package:flutter/material.dart';

import '../models.dart';
import '../store.dart';
import '../widgets.dart';

/// 개인화 설정: 선호 요일 · 시간대 · 공개 범위
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.store,
    this.accountConnection,
  });
  final PlannerStore store;
  final Widget? accountConnection;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final nameController = TextEditingController(text: widget.store.me.name);
  late final statusController = TextEditingController(
    text: widget.store.me.statusMessage,
  );

  PlannerStore get store => widget.store;

  @override
  void dispose() {
    nameController.dispose();
    statusController.dispose();
    super.dispose();
  }

  bool working = false;

  Future<void> runGoogleAction(
    Future<void> Function() action, [
    String? success,
  ]) async {
    setState(() => working = true);
    try {
      await action();
      if (mounted && success != null) showMessage(context, success);
    } catch (error) {
      if (mounted && !googleConnectionCancelled(error)) {
        showMessage(context, googleConnectionMessage(error));
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = store.me;
    return PageBody(
      maxWidth: 760,
      children: [
        const PageHeading(
          title: '개인화 설정',
          subtitle: '여기서 정한 선호 요일과 시간대가 그룹 일정 추천 점수에 반영돼요.',
        ),
        const SectionTitle('Google 계정 및 캘린더'),
        SurfaceCard(
          child:
              widget.accountConnection ??
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (store.supportsPush)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.notifications_outlined),
                      label: const Text('그룹 투표 푸시 알림 켜기'),
                      onPressed: working
                          ? null
                          : () => runGoogleAction(() async {
                              final enabled = await store.enablePush();
                              if (context.mounted) {
                                showMessage(
                                  context,
                                  enabled
                                      ? '투표 알림을 켰어요.'
                                      : '기기의 알림 권한을 확인해 주세요.',
                                );
                              }
                            }),
                    ),
                  const Text('기본 Google 캘린더에서 지난 30일과 앞으로 120일의 바쁜 일정을 가져와요.'),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.sync),
                        label: const Text('Google 캘린더 가져오기'),
                        onPressed: working
                            ? null
                            : () => runGoogleAction(
                                store.syncGoogleCalendar,
                                'Google 캘린더 일정을 가져왔어요.',
                              ),
                      ),
                      TextButton(
                        onPressed: working
                            ? null
                            : () => runGoogleAction(store.signOut),
                        child: const Text('로그아웃'),
                      ),
                    ],
                  ),
                  if (store
                      .eventsOf(PlannerStore.meId)
                      .any(store.isGoogleEvent))
                    TextButton(
                      onPressed: working
                          ? null
                          : () => store.replaceGoogleEvents(const []),
                      child: const Text('가져온 일정 제거'),
                    ),
                ],
              ),
        ),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  PersonAvatar(person: me, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          me.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: appInk,
                            fontSize: 17,
                          ),
                        ),
                        if (store.signedIn && me.code.isNotEmpty)
                          Text(
                            '친구 코드 ${me.code}',
                            style: const TextStyle(
                              color: appPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: nameController,
                decoration: const InputDecoration(labelText: '이름'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: statusController,
                decoration: const InputDecoration(
                  labelText: '상태 메시지',
                  hintText: '예) 평일 저녁이 편해요',
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () {
                    store.updateMyProfile(
                      name: nameController.text,
                      statusMessage: statusController.text,
                    );
                    FocusScope.of(context).unfocus();
                    showMessage(context, '프로필을 저장했어요.');
                  },
                  child: const Text('프로필 저장'),
                ),
              ),
            ],
          ),
        ),
        const SectionTitle('선호 요일'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '모임을 잡기 좋은 요일을 골라 주세요. 선택하지 않은 요일은 추천 점수가 낮아져요.',
                style: TextStyle(color: appMuted, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(weekdayLabel(d)),
                      selected: me.preferredDays.contains(d),
                      onSelected: (on) {
                        final days = {...me.preferredDays};
                        on ? days.add(d) : days.remove(d);
                        store.updateMyProfile(preferredDays: days);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        const SectionTitle('선호 시간대'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatTimeRange(me.preferredStart, me.preferredEnd),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: appPrimary,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '이 시간을 벗어난 추천 후보는 감점돼요.',
                style: TextStyle(color: appMuted, fontSize: 12),
              ),
              RangeSlider(
                min: 360,
                max: 1440,
                divisions: 36,
                values: RangeValues(
                  me.preferredStart.toDouble(),
                  me.preferredEnd.toDouble(),
                ),
                labels: RangeLabels(
                  formatTime(me.preferredStart),
                  formatTime(me.preferredEnd),
                ),
                onChanged: (v) {
                  if (v.end - v.start < 60) return;
                  store.updateMyProfile(
                    preferredStart: v.start.round(),
                    preferredEnd: v.end.round(),
                  );
                },
              ),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '06:00',
                    style: TextStyle(color: appMuted, fontSize: 11),
                  ),
                  Text(
                    '24:00',
                    style: TextStyle(color: appMuted, fontSize: 11),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SectionTitle('공개 범위'),
        SurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('친구에게 일정 제목 공개'),
            subtitle: Text(
              me.shareDetails
                  ? '친구가 내 일정 제목을 볼 수 있어요.'
                  : '친구에게는 시간만 "바쁨"으로 보여요. 그룹 추천은 그대로 동작해요.',
            ),
            value: me.shareDetails,
            onChanged: (v) => store.updateMyProfile(shareDetails: v),
          ),
        ),
        const SectionTitle('AI 입력 엔진'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome, color: appPrimary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    store.assistant.engineName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: appInk,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'AI는 자연어 입력을 일정 데이터로 바꾸고, 일정 제목으로 고정/조정 가능 여부를 판단하는 데만 쓰여요. '
                '그룹 시간 추천은 결과를 설명할 수 있도록 알고리즘으로 계산해요.',
                style: TextStyle(color: appMuted, fontSize: 12, height: 1.5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
