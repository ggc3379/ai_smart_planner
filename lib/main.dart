import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import 'app_check_browser_stub.dart'
    if (dart.library.js_interop) 'app_check_browser_web.dart';

import 'cloud_store.dart';
import 'google_services.dart';
import 'local_store.dart';
import 'remote_assistant.dart';
import 'widgets.dart';
import 'screens/meeting_poll.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'models.dart';
import 'screens.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final local = await LocalPlannerStore.open();
  runApp(_AccountRoot(local: local));
}

class _AccountRoot extends StatefulWidget {
  const _AccountRoot({required this.local});
  final LocalPlannerStore local;

  @override
  State<_AccountRoot> createState() => _AccountRootState();
}

class _AccountRootState extends State<_AccountRoot> {
  final services = GoogleServices();
  StreamSubscription<User?>? auth;
  CloudPlannerStore? account;
  User? currentUser;
  bool loading = true;
  String? error;
  int generation = 0;
  int page = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (kIsWeb &&
          kDebugMode &&
          const String.fromEnvironment('APP_CHECK_DEBUG_TOKEN') != '') {
        try {
          resetStoredAppCheckProvider();
        } catch (_) {
          // Browser storage can be disabled by policy.
        }
      }
      await services.initialize();
      if (const bool.fromEnvironment('ENABLE_GEMINI_ASSISTANT')) {
        try {
          await RemoteScheduleAssistant.prepareAppCheck();
        } catch (_) {
          // A missing App Check provider should not block local planner access.
        }
      }
      if (!mounted) return;
      auth = FirebaseAuth.instance.authStateChanges().listen(
        _switchAccount,
        onError: _showError,
      );
    } catch (failure) {
      _showError(failure);
    }
  }

  void _showError(Object failure) {
    if (!mounted) return;
    setState(() {
      loading = false;
      error = googleConnectionMessage(failure);
    });
  }

  Future<void> _signIn() async {
    setState(() {
      loading = true;
      error = null;
    });
    final attempt = generation;
    try {
      await services.signIn();
    } catch (failure) {
      if (!mounted || attempt != generation) return;
      if (googleConnectionCancelled(failure)) {
        setState(() {
          loading = false;
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
            error = 'Google 로그인이 중단됐어요. 계정을 선택한 뒤 계속 중단되면 앱의 서명 SHA 지문과 웹 OAuth 클라이언트를 확인해 주세요.';
          }
        });
      } else {
        _showError(failure);
      }
    }
  }

  Future<void> _signOut() async {
    setState(() => loading = true);
    try {
      await services.signOut();
    } catch (failure) {
      _showError(failure);
    }
  }

  Future<void> _switchAccount(User? user) async {
    final attempt = ++generation;
    final previous = account;
    setState(() {
      currentUser = user;
      account = null;
      loading = user != null;
      error = null;
    });
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
    if (user == null) return;
    CloudPlannerStore? next;
    try {
      next = CloudPlannerStore(
        user,
        services.importCalendar,
        signOutAccount: services.signOut,
      );
      await next
          .connect(local: widget.local)
          .timeout(const Duration(seconds: 20));
      if (!mounted || attempt != generation) {
        next.dispose();
        return;
      }
      setState(() {
        account = next;
        loading = false;
      });
    } catch (failure) {
      next?.dispose();
      if (attempt == generation) _showError(failure);
    }
  }

  @override
  void dispose() {
    unawaited(auth?.cancel());
    account?.dispose();
    widget.local.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = account ?? widget.local;
    return GroupPlannerApp(
      key: ObjectKey(store),
      store: store,
      initialPage: page,
      onPageChanged: (value) => page = value,
      accountConnection: account == null ? _connectionPanel() : null,
    );
  }

  Widget _connectionPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Google 계정을 연결하면 기기에 작성한 일정을 계정의 기존 일정에 추가할 수 있어요.'),
      const SizedBox(height: 12),
      if (error case final message?)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SelectableText(message),
        ),
      if (loading)
        const LinearProgressIndicator()
      else if (auth == null)
        OutlinedButton(onPressed: _initialize, child: const Text('연결 다시 확인'))
      else if (currentUser == null)
        FilledButton(onPressed: _signIn, child: const Text('Google 계정 연결'))
      else
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () => _switchAccount(currentUser),
              child: const Text('일정 연결 다시 시도'),
            ),
            TextButton(onPressed: _signOut, child: const Text('다른 계정으로 연결')),
          ],
        ),
    ],
  );
}

class GroupPlannerApp extends StatelessWidget {
  const GroupPlannerApp({
    super.key,
    required this.store,
    this.initialPage = 0,
    this.onPageChanged,
    this.accountConnection,
  });
  final PlannerStore store;
  final int initialPage;
  final ValueChanged<int>? onPageChanged;
  final Widget? accountConnection;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AI 그룹 플래너',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ko', 'KR'),
    supportedLocales: const [Locale('ko', 'KR'), Locale('en', 'US')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: appPrimary),
      scaffoldBackgroundColor: appBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: appBg,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDDE2EF)),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: appPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
    home: PlannerShell(
      store: store,
      initialPage: initialPage,
      onPageChanged: onPageChanged,
      accountConnection: accountConnection,
    ),
  );
}

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const _destinations = [
  _Destination('홈', Icons.home_outlined, Icons.home_rounded),
  _Destination('내 일정', Icons.event_note_outlined, Icons.event_note_rounded),
  _Destination('친구', Icons.people_outline, Icons.people_rounded),
  _Destination('그룹', Icons.groups_outlined, Icons.groups_rounded),
  _Destination('설정', Icons.tune_outlined, Icons.tune_rounded),
];

/// 화면 폭에 따라 모바일(하단 탭) / 데스크톱·웹(사이드 메뉴) 레이아웃을 전환한다.
class PlannerShell extends StatefulWidget {
  const PlannerShell({
    super.key,
    required this.store,
    this.initialPage = 0,
    this.onPageChanged,
    this.accountConnection,
  });
  final PlannerStore store;
  final int initialPage;
  final ValueChanged<int>? onPageChanged;
  final Widget? accountConnection;

  @override
  State<PlannerShell> createState() => _PlannerShellState();
}

class _PlannerShellState extends State<PlannerShell> {
  late int index = widget.initialPage;

  Timer? _pollDeadlineTimer;
  bool _disposed = false;

  final announcedPolls = <String>{};
  String? announcedSyncError;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_notifyPolls);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _notifyPolls();
        unawaited(_settlePolls());
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _pollDeadlineTimer?.cancel();
    widget.store.removeListener(_notifyPolls);
    super.dispose();
  }

  Future<void> _settlePolls() async {
    final store = widget.store;
    store.refreshPollStatus();
    try {
      await store.settlePollDeadlines();
    } catch (_) {
      if (mounted && !_disposed) showMessage(context, '투표 결과를 저장하지 못했어요.');
    }
  }

  void _notifyPolls() {
    final store = widget.store;
    _pollDeadlineTimer?.cancel();
    final upcoming = [
      for (final group in store.myGroups)
        for (final poll in group.polls)
          if (poll.deadline case final deadline?)
            if (!poll.closed && deadline.isAfter(store.now)) deadline,
    ]..sort();
    if (upcoming.isNotEmpty) {
      _pollDeadlineTimer = Timer(
        upcoming.first.difference(store.now),
        () => unawaited(_settlePolls()),
      );
    }
    final error = widget.store.syncError;
    if (error != null && error != announcedSyncError) {
      announcedSyncError = error;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
      });
    }
    for (final group in widget.store.myGroups) {
      for (final poll in group.polls) {
        if (!poll.acceptsVotesAt(store.now) ||
            !poll.voterIds.contains(PlannerStore.meId) ||
            poll.ballots.containsKey(PlannerStore.meId) ||
            !announcedPolls.add(poll.id)) {
          continue;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${group.name} · 새 투표: ${poll.title}'),
              action: SnackBarAction(
                label: '투표 보기',
                onPressed: () {
                  openMeetingPoll(context, widget.store, group.id, poll.id);
                },
              ),
            ),
          );
        });
      }
    }
  }

  void goTo(int page) {
    setState(() => index = page);
    widget.onPageChanged?.call(page);
  }

  Widget _page() {
    final store = widget.store;
    return switch (index) {
      0 => HomeScreen(store: store, goTo: goTo),
      1 => MyScheduleScreen(store: store),
      2 =>
        store.signedIn
            ? FriendsScreen(store: store)
            : PageBody(
                children: [
                  const PageHeading(
                    title: '친구',
                    subtitle: 'Google 계정을 연결하면 친구 코드를 사용해 초대할 수 있어요.',
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(
                      onPressed: () => goTo(4),
                      child: const Text('설정에서 계정 연결'),
                    ),
                  ),
                ],
              ),
      3 => GroupsScreen(store: store),
      _ => SettingsScreen(
        store: store,
        accountConnection: widget.accountConnection,
      ),
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      final extended = constraints.maxWidth >= 1200;
      return ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) => Scaffold(
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: index,
                  onDestinationSelected: goTo,
                  destinations: [
                    for (var i = 0; i < _destinations.length; i++)
                      NavigationDestination(
                        icon: _withBadge(
                          Icon(_destinations[i].icon),
                          i == 2
                              ? widget.store.incomingRequests.length
                              : i == 3
                              ? widget.store.pendingPollCount
                              : 0,
                        ),
                        selectedIcon: Icon(_destinations[i].selectedIcon),
                        label: _destinations[i].label,
                      ),
                  ],
                ),
          body: SafeArea(
            child: Row(
              children: [
                if (wide) ...[
                  NavigationRail(
                    backgroundColor: Colors.white,
                    extended: extended,
                    selectedIndex: index,
                    onDestinationSelected: goTo,
                    labelType: extended
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    leading: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.hub_rounded,
                            color: appPrimary,
                            size: 28,
                          ),
                          if (extended) ...[
                            const SizedBox(width: 10),
                            const Text(
                              'AI 그룹 플래너',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: appInk,
                                fontSize: 17,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    destinations: [
                      for (var i = 0; i < _destinations.length; i++)
                        NavigationRailDestination(
                          icon: _withBadge(
                            Icon(_destinations[i].icon),
                            i == 2
                                ? widget.store.incomingRequests.length
                                : i == 3
                                ? widget.store.pendingPollCount
                                : 0,
                          ),
                          selectedIcon: Icon(_destinations[i].selectedIcon),
                          label: Text(_destinations[i].label),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                ],
                Expanded(child: _page()),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _withBadge(Widget icon, int count) =>
      count == 0 ? icon : Badge(label: Text('$count'), child: icon);
}
