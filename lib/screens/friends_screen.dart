import '../google_services.dart';

import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../components.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'group_screen.dart';
import 'input_sheets.dart';

String preferenceSummary(Person p) {
  final days = (p.preferredDays.toList()..sort()).map(weekdayLabel).join('');
  return '선호 ${days.isEmpty ? '없음' : days} · ${formatTimeRange(p.preferredStart, p.preferredEnd)}';
}

class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key, required this.store});
  final PlannerStore store;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final searchController = TextEditingController();
  String query = '';
  List<Person> cloudResults = const [];
  bool searching = false;
  bool registeringCode = false;

  PlannerStore get store => widget.store;

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> search(String value) async {
    setState(() {
      query = value;
      cloudResults = const [];
      searching = value.trim().isNotEmpty;
    });
    if (!searching) return;
    try {
      final found = await store.findUsers(value);
      if (mounted && query == value) {
        setState(() {
          cloudResults = found;
          searching = false;
        });
      }
    } catch (_) {
      if (mounted && query == value) {
        setState(() => searching = false);
        showMessage(context, '친구 코드를 조회하지 못했어요.');
      }
    }
  }

  Future<void> request(
    Future<void> Function() action, [
    String? success,
  ]) async {
    try {
      await action();
      if (mounted && success != null) showMessage(context, success);
    } catch (_) {
      if (mounted) showMessage(context, '친구 요청을 처리하지 못했어요. 다시 시도해 주세요.');
    }
  }

  Future<void> retryFriendCode() async {
    setState(() => registeringCode = true);
    try {
      await store.ensureFriendCode();
    } catch (error) {
      if (mounted) showMessage(context, googleConnectionMessage(error));
    } finally {
      if (mounted) setState(() => registeringCode = false);
    }
  }

  Future<void> copyFriendCode(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: store.me.code));
      if (context.mounted) showMessage(context, '친구 코드를 복사했어요.');
    } catch (_) {
      if (context.mounted) showMessage(context, '화면에서 친구 코드를 선택해 복사해 주세요.');
    }
  }

  Future<void> shareFriendCode(BuildContext context) async {
    try {
      final box = context.findRenderObject() as RenderBox?;
      final result = await SharePlus.instance.share(
        ShareParams(
          text: store.me.code,
          subject: '스마트 그룹 플래너 친구 코드',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
          downloadFallbackEnabled: false,
          mailToFallbackEnabled: false,
        ),
      );
      if (result.status != ShareResultStatus.unavailable) return;
    } catch (_) {
      // Browsers without a share sheet can still copy the code.
    }
    if (context.mounted) await copyFriendCode(context);
  }

  @override
  Widget build(BuildContext context) {
    final requests = store.incomingRequests
        .map(store.person)
        .whereType<Person>()
        .toList();
    final results = cloudResults.where((p) => !store.isFriend(p.id)).toList();
    final friends = store.friends;

    return PageBody(
      children: [
        const PageHeading(
          title: '친구',
          subtitle: '친구의 주간 일정을 볼 수 있어요. 일정 제목을 비공개로 설정한 친구는 "바쁨"으로만 보여요.',
        ),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '친구 추가',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: appInk,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '내 친구 코드 복사',
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: store.me.code.isEmpty
                        ? null
                        : () => copyFriendCode(context),
                  ),
                  Builder(
                    builder: (buttonContext) => IconButton(
                      tooltip: '내 친구 코드 공유',
                      icon: const Icon(Icons.share_outlined),
                      onPressed: store.me.code.isEmpty
                          ? null
                          : () => shareFriendCode(buttonContext),
                    ),
                  ),
                ],
              ),
              if (store.me.code.isNotEmpty)
                SelectableText('내 친구 코드: ${store.me.code}')
              else
                OutlinedButton(
                  onPressed: registeringCode ? null : retryFriendCode,
                  child: Text(
                    registeringCode ? '친구 코드 등록 중…' : '친구 코드 등록 다시 시도',
                  ),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: searchController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(12),
                ],
                onChanged: (_) => setState(() {
                  query = '';
                  cloudResults = const [];
                  searching = false;
                }),
                onSubmitted: search,
                decoration: InputDecoration(
                  hintText: '12자리 친구 코드 입력',
                  suffixIcon: IconButton(
                    tooltip: '검색',
                    onPressed: () => search(searchController.text),
                    icon: const Icon(Icons.search),
                  ),
                ),
              ),
              if (query.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                if (searching)
                  const LinearProgressIndicator()
                else if (results.isEmpty)
                  const EmptyMessage(
                    icon: Icons.person_search_outlined,
                    message: '검색 결과가 없어요.',
                  )
                else
                  for (final p in results)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: PersonAvatar(person: p),
                      title: Text(p.name),
                      subtitle: Text(p.code),
                      trailing: store.outgoingRequests.contains(p.id)
                          ? const Text('요청됨')
                          : store.incomingRequests.contains(p.id)
                          ? FilledButton(
                              onPressed: () =>
                                  request(() => store.acceptRequest(p.id)),
                              child: const Text('수락'),
                            )
                          : FilledButton.tonal(
                              onPressed: () => request(
                                () => store.sendFriendRequest(p.id),
                                '${p.name}님에게 친구 요청을 보냈어요.',
                              ),
                              child: const Text('친구 요청'),
                            ),
                    ),
              ],
            ],
          ),
        ),
        if (requests.isNotEmpty) ...[
          const SectionTitle('받은 친구 요청'),
          SurfaceCard(
            child: Column(
              children: [
                for (final p in requests)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: PersonAvatar(person: p, color: markerColor),
                    title: Text(p.name),
                    subtitle: Text(p.code),
                    trailing: Wrap(
                      spacing: 6,
                      children: [
                        OutlinedButton(
                          onPressed: () =>
                              request(() => store.declineRequest(p.id)),
                          child: const Text('거절'),
                        ),
                        FilledButton(
                          onPressed: () =>
                              request(() => store.acceptRequest(p.id)),
                          child: const Text('수락'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        SectionTitle('내 친구 ${friends.length}명'),
        if (friends.isEmpty)
          SurfaceCard(
            child: EmptyMessage(
              icon: Icons.people_outline,
              message: '아직 친구가 없어요. 친구 코드로 찾아보세요.',
            ),
          )
        else
          LayoutBuilder(
            builder: (context, c) {
              final columns = c.maxWidth >= 900
                  ? 3
                  : (c.maxWidth >= 560 ? 2 : 1);
              final width = (c.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final p in friends)
                    SizedBox(width: width, child: _friendCard(context, p)),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _friendCard(BuildContext context, Person p) {
    final todayCount = store
        .busyFor(p.id, store.today)
        .where((s) => s.kind != ScheduleKind.marker)
        .length;
    return SurfaceCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FriendDetailPage(store: store, personId: p.id),
        ),
      ),
      child: Row(
        children: [
          PersonAvatar(person: p, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        p.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: appInk,
                        ),
                      ),
                    ),
                    if (!p.shareDetails) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.lock_outline, size: 14, color: appMuted),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  preferenceSummary(p),
                  style: const TextStyle(color: appMuted, fontSize: 12),
                ),
                Text(
                  '오늘 일정 $todayCount개',
                  style: const TextStyle(color: appMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: appMuted),
        ],
      ),
    );
  }
}

/// 친구 한 명의 주간 일정
class FriendDetailPage extends StatefulWidget {
  const FriendDetailPage({
    super.key,
    required this.store,
    required this.personId,
  });
  final PlannerStore store;
  final String personId;

  @override
  State<FriendDetailPage> createState() => _FriendDetailPageState();
}

class _FriendDetailPageState extends State<FriendDetailPage> {
  late DateTime weekStart = startOfWeek(widget.store.today);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final store = widget.store;
      final p = store.person(widget.personId);
      if (p == null) {
        return const Scaffold(body: Center(child: Text('사용자를 찾을 수 없어요.')));
      }
      final common = store.myGroups
          .where((g) => g.memberIds.contains(p.id))
          .toList();

      return Scaffold(
        appBar: AppBar(title: Text(p.name)),
        body: PageBody(
          children: [
            SurfaceCard(
              child: Row(
                children: [
                  PersonAvatar(person: p, size: 54),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: appInk,
                          ),
                        ),
                        if (p.statusMessage.isNotEmpty)
                          Text(
                            p.statusMessage,
                            style: const TextStyle(
                              color: appMuted,
                              fontSize: 13,
                            ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          preferenceSummary(p),
                          style: const TextStyle(
                            color: appPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!p.shareDetails) ...[
              const SizedBox(height: 12),
              const AiBanner(
                title: '일정 제목 비공개',
                message: '이 친구는 일정 제목을 공개하지 않아 시간만 "바쁨"으로 표시돼요.',
              ),
            ],
            const SizedBox(height: 14),
            SurfaceCard(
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
                    blocks: personWeekBlocks(store, p.id, weekStart),
                    today: store.today,
                  ),
                  const SizedBox(height: 12),
                  const KindLegend(),
                ],
              ),
            ),
            SectionTitle('함께하는 그룹 ${common.length}개'),
            if (common.isEmpty)
              const Text('아직 함께하는 그룹이 없어요.', style: TextStyle(color: appMuted))
            else
              for (final g in common)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: g.color.withAlpha(30),
                    child: Icon(Icons.groups_rounded, color: g.color),
                  ),
                  title: Text(g.name),
                  subtitle: Text(g.description),
                  onTap: () => openGroupDetail(context, store, g),
                ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => showCreateGroupDialog(
                    context,
                    store,
                    preselected: {p.id},
                  ),
                  icon: const Icon(Icons.group_add_outlined),
                  label: Text('${p.name}님과 그룹 만들기'),
                ),
                OutlinedButton(
                  onPressed: () async {
                    try {
                      await store.removeFriend(p.id);
                      if (!context.mounted) return;
                      showMessage(context, '친구 목록에서 삭제했어요.');
                      Navigator.pop(context);
                    } catch (_) {
                      if (context.mounted) {
                        showMessage(context, '친구를 삭제하지 못했어요. 다시 시도해 주세요.');
                      }
                    }
                  },
                  child: const Text('친구 삭제'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
