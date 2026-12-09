import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_data.dart';
import 'models.dart';
import 'google_services.dart';
import 'remote_assistant.dart';
import 'store.dart';

class CloudPlannerStore extends PlannerStore {
  CloudPlannerStore(
    this.user,
    this.calendarSync, {
    required this.signOutAccount,
  }) : super(
         assistant: const bool.fromEnvironment('ENABLE_GEMINI_ASSISTANT')
             ? RemoteScheduleAssistant()
             : null,
         account: Person(
           id: PlannerStore.meId,
           name: user.displayName ?? '사용자',
           code: '',
         ),
       );

  final User user;
  final Future<void> Function() signOutAccount;
  final Future<List<CalendarEvent>> Function(User, DateTime) calendarSync;
  final _db = FirebaseFirestore.instance;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _peopleSubscriptions =
      <String, StreamSubscription<DocumentSnapshot<Data>>>{};
  final _profileSubscriptions =
      <String, StreamSubscription<DocumentSnapshot<Data>>>{};
  final _scheduleSources = <String, String>{};
  final _publishedGroups = <String>{};
  final _finalizing = <String>{};
  final _cloudGroups = <String, Data>{};
  static const _vapidKey = String.fromEnvironment('FIREBASE_WEB_VAPID_KEY');
  final _preferences = SharedPreferencesAsync();
  String get _tokenKey => 'planner.push.$uid';
  String? _pushToken;
  StreamSubscription<String>? _pushRefresh;
  bool _disposed = false;
  String? cloudError;

  @override
  String? get syncError => cloudError;

  String get uid => user.uid;
  CollectionReference<Data> get _friendCodes => _db.collection('friendCodes');
  final _random = Random.secure();
  static final _friendCodePattern = RegExp(r'^[0-9]{12}$');

  CollectionReference<Data> get _profiles => _db.collection('profiles');
  CollectionReference<Data> get _schedules => _db.collection('schedules');
  CollectionReference<Data> get _private => _db.collection('privateSchedules');
  CollectionReference<Data> get _links => _db.collection('friendLinks');
  CollectionReference<Data> get _groups => _db.collection('plannerGroups');
  static const meId = PlannerStore.meId;

  @override
  bool get signedIn => true;

  @override
  Future<void> signOut() async {
    await _pushRefresh?.cancel();
    _pushRefresh = null;
    final token = _pushToken ?? await _preferences.getString(_tokenKey);
    if (token != null) {
      await _pushDevice(token).delete();
      _pushToken = null;
      await _preferences.remove(_tokenKey);
    }
    await signOutAccount();
  }

  @override
  bool get supportsPush => !kIsWeb || _vapidKey.isNotEmpty;

  DocumentReference<Data> _pushDevice(String token) =>
      _db.collection('pushDevices').doc(uid).collection('tokens').doc(token);

  @override
  Future<bool> enablePush() async {
    final messaging = FirebaseMessaging.instance;
    if (!supportsPush || !await messaging.isSupported()) return false;
    final settings = await messaging.requestPermission();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        !kIsWeb &&
        await messaging.getAPNSToken() == null) {
      return false;
    }
    // The server sends to registration tokens through Admin SDK multicast.
    // ignore: deprecated_member_use
    final token = await messaging.getToken(vapidKey: kIsWeb ? _vapidKey : null);
    if (token == null || _disposed) return false;
    await _savePushToken(token);
    // ignore: deprecated_member_use
    _pushRefresh ??= messaging.onTokenRefresh.listen((token) {
      unawaited(_savePushToken(token).catchError(_error));
    }, onError: _error);
    return true;
  }

  Future<void> _savePushToken(String token) async {
    if (_disposed || token == _pushToken) return;
    final batch = _db.batch();
    if (_pushToken case final old?) batch.delete(_pushDevice(old));
    batch.set(_pushDevice(token), {'createdAt': FieldValue.serverTimestamp()});
    await batch.commit();
    _pushToken = token;
    await _preferences.setString(_tokenKey, token);
  }

  @override
  Future<void> syncGoogleCalendar() async {
    final items = await calendarSync(user, today);
    if (!_disposed) replaceGoogleEvents(items);
  }

  Future<void> connect({required PlannerStore local}) async {
    final profile = _private.doc(uid);
    final localSchedules = {
      'weekly': [
        for (final block in local.weeklyBlocksOf(meId))
          if (block.title.trim().isNotEmpty) weeklyData(block, block.title),
      ],
      'events': [
        for (final event in local.eventsOf(meId))
          if (event.title.trim().isNotEmpty) eventData(event, event.title),
      ],
    };
    final data = await _connectionStep('계정 일정 불러오기', () async {
      if (localSchedules.values.every((items) => items.isEmpty)) {
        return (await profile.get()).data();
      }
      Data? result;
      await _db.runTransaction<void>((transaction) async {
        final saved = (await transaction.get(profile)).data();
        result = saved;
        if (_disposed) return;
        final merged = mergeLocalSchedules(saved ?? {}, localSchedules);
        if (merged == null) return;
        final person =
            merged.putIfAbsent('person', () => personData(me)) as Map;
        final share = person['share'] == true;
        transaction.set(profile, merged);
        transaction.set(_schedules.doc(uid), {
          'share': share,
          'weekly': [
            for (final block in records(merged['weekly']))
              {...block, if (!share) 'title': '바쁨'},
          ],
          'events': [
            for (final event in records(merged['events']))
              {
                ...event,
                if (!share)
                  'title': event['kind'] == ScheduleKind.marker.name
                      ? '일정 있음'
                      : '바쁨',
              },
          ],
        });
        result = merged;
      });
      return result;
    });
    if (_disposed) return;
    if (data != null) {
      await _connectionStep('저장된 일정 읽기', () async => _loadProfile(data));
    }
    if (_disposed) return;
    _subscriptions.add(
      _private.doc(uid).snapshots().listen((snapshot) {
        if (snapshot.data() case final d?) {
          _loadProfile(d);
          notifyListeners();
        }
      }, onError: _error),
    );
    _subscriptions.add(
      _links
          .where('users', arrayContains: uid)
          .snapshots()
          .listen(_onLinks, onError: _error),
    );
    _subscriptions.add(
      _groups
          .where('members', arrayContains: uid)
          .snapshots(includeMetadataChanges: true)
          .listen(_onGroups, onError: _error),
    );
    if (supportsPush) unawaited(_restorePushRegistration());
    if (!_hasFriendCode(data)) unawaited(_registerAfterConnection());
    notifyListeners();
  }

  void _loadProfile(Data data) {
    final person = Data.from(data['person'] as Map);
    if (!_hasFriendCode(data)) person['code'] = '';
    people[meId] = readPerson(meId, person);
    _readSchedules(meId, data);
  }

  Future<void> _registerAfterConnection() async {
    try {
      await ensureFriendCode();
    } catch (error) {
      if (_disposed) return;
      cloudError = googleConnectionMessage(error);
      notifyListeners();
    }
  }

  Future<void>? _friendCodeRegistration;

  @override
  Future<void> ensureFriendCode() async {
    if (_disposed || _friendCodePattern.hasMatch(me.code)) return;
    final registration = _friendCodeRegistration ??= _connectionStep(
      '12자리 친구 코드 등록',
      () async {
        final profile = _private.doc(uid);
        await _registerFriendCode(profile);
        if (_disposed) return;
        final data = (await profile.get(
          const GetOptions(source: Source.server),
        )).data();
        if (_disposed) return;
        if (data == null || !_hasFriendCode(data)) {
          throw const GoogleConnectionException('서버에서 발급된 친구 코드를 확인하지 못했어요.');
        }
        _loadProfile(data);
        cloudError = null;
        notifyListeners();
      },
    );
    try {
      await registration;
    } finally {
      if (identical(_friendCodeRegistration, registration)) {
        _friendCodeRegistration = null;
      }
    }
  }

  Future<T> _connectionStep<T>(
    String stage,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } catch (error) {
      final detail = error is FirebaseException || error is TimeoutException
          ? googleConnectionMessage(error)
          : error is GoogleConnectionException
          ? error.message
          : _friendCodeError(error, stage);
      throw GoogleConnectionException('$stage 단계에서 멈췄어요. $detail');
    }
  }

  String _friendCodeError(Object error, String stage) {
    final message = error.toString().toLowerCase();
    if (message.contains('permission-denied') ||
        message.contains('missing or insufficient permissions')) {
      return 'Firestore 접근이 거부됐어요. 같은 프로젝트에 최신 firestore.rules를 게시해 주세요.';
    }
    if (stage == '12자리 친구 코드 등록') {
      return '친구 탭에서 다시 시도해 주세요. 오류 유형 ${error.runtimeType}';
    }
    return '오류 유형 ${error.runtimeType}';
  }

  Future<void> _restorePushRegistration() async {
    try {
      _pushToken = await _preferences.getString(_tokenKey);
      if (!_disposed && _pushToken != null) await enablePush();
    } catch (_) {
      // Push preferences are optional when opening schedules.
    }
  }

  bool _hasFriendCode(Data? data) {
    final person = data?['person'];
    final code = person is Map ? person['code'] : null;
    return code is String && _friendCodePattern.hasMatch(code);
  }

  Future<void> _registerFriendCode(DocumentReference<Data> profile) async {
    for (var attempt = 0; attempt < 10; attempt++) {
      final code = List.generate(
        2,
        (_) => _random.nextInt(1000000).toString().padLeft(6, '0'),
      ).join();
      final codeRef = _friendCodes.doc(code);
      final registered = await _db.runTransaction<bool>((transaction) async {
        final existing = (await transaction.get(profile)).data();
        if (_hasFriendCode(existing)) return true;
        final publicProfile = (await transaction.get(_profiles.doc(uid)))
            .data();
        final registeredCode = publicProfile?['code'];
        final hasRegisteredCode =
            registeredCode is String &&
            _friendCodePattern.hasMatch(registeredCode);
        if (!hasRegisteredCode && (await transaction.get(codeRef)).exists) {
          return false;
        }

        final person = existing == null
            ? personData(me)
            : Data.from(existing['person'] as Map);
        person['code'] = hasRegisteredCode ? registeredCode : code;
        final saved = {...(existing ?? _scheduleData()), 'person': person};
        if (!hasRegisteredCode) transaction.set(codeRef, {'uid': uid});
        transaction.set(profile, saved);
        transaction.set(_profiles.doc(uid), person);
        if (existing == null) {
          transaction.set(_schedules.doc(uid), _scheduleData(shared: true));
        }
        return true;
      });
      if (registered) return;
    }
    throw StateError('Could not reserve a unique friend code.');
  }

  void _error(Object error) {
    if (_disposed) return;
    cloudError = '클라우드 변경을 반영하지 못했어요. 연결과 Firebase 설정을 확인해 주세요.';
    notifyListeners();
  }

  void _readSchedules(String owner, Data data) {
    weeklyBlocks.removeWhere((b) => b.ownerId == owner);
    events.removeWhere((e) => e.ownerId == owner);
    weeklyBlocks.addAll(
      records(data['weekly']).map((b) => readWeekly(owner, b)),
    );
    events.addAll(records(data['events']).map((e) => readEvent(owner, e)));
  }

  @override
  void savePersonalData() {
    final batch = _db.batch();
    final shared = _scheduleData(shared: true);
    if (_friendCodePattern.hasMatch(me.code)) {
      batch.set(_profiles.doc(uid), personData(me));
    }
    batch.set(_private.doc(uid), {
      ..._scheduleData(),
      'person': personData(me),
    }, SetOptions(merge: true));
    batch.set(_schedules.doc(uid), shared);
    unawaited(batch.commit().catchError(_error));
    for (final group in myGroups.where(_canShareWith)) {
      final ref = _groups.doc(group.id).collection('memberSchedules').doc(uid);
      unawaited(ref.set(shared).catchError(_error));
    }
  }

  Data _scheduleData({bool shared = false}) => {
    if (shared) 'share': me.shareDetails,
    'weekly': [
      for (final b in weeklyBlocksOf(meId))
        weeklyData(b, !shared || me.shareDetails ? b.title : '바쁨'),
    ],
    'events': [
      for (final e in eventsOf(meId))
        eventData(
          e,
          !shared || me.shareDetails
              ? e.title
              : e.kind == ScheduleKind.marker
              ? '일정 있음'
              : '바쁨',
        ),
    ],
  };

  void _onLinks(QuerySnapshot<Data> snapshot) {
    friendIds.clear();
    incomingRequests.clear();
    outgoingRequests.clear();
    for (final doc in snapshot.docs) {
      final d = doc.data();
      final from = d['from'] as String;
      final to = d['to'] as String;
      final other = from == uid ? to : from;
      if (d['accepted'] == true) {
        friendIds.add(other);
      } else if (from == uid) {
        outgoingRequests.add(other);
      } else {
        incomingRequests.add(other);
      }
    }
    _publishGroupSchedules();
    _watchPeople();
    notifyListeners();
  }

  void _onGroups(QuerySnapshot<Data> snapshot) {
    final ids = snapshot.docs.map((doc) => doc.id).toSet();
    groups.removeWhere((group) => !ids.contains(group.id));
    _cloudGroups.removeWhere((id, _) => !ids.contains(id));
    _publishedGroups.retainAll(ids);
    for (final doc in snapshot.docs) {
      final data = doc.data();
      _cloudGroups[doc.id] = data;
      final group = readGroup(doc.id, data, uid);
      for (final poll in group.polls) {
        if (!poll.closed) {
          poll.voterIds.retainAll(group.memberIds);
          poll.ballots.removeWhere((id, _) => !poll.voterIds.contains(id));
        }
      }
      final index = groups.indexWhere((candidate) => candidate.id == group.id);
      if (index < 0) {
        groups.add(group);
      } else {
        groups[index] = group;
      }
      if (group.ownerId != meId) continue;
      for (final poll in group.polls) {
        poll.voterIds.retainAll(group.memberIds);
        if (!poll.closed &&
            poll.readyAt(now) &&
            poll.winners.length == 1 &&
            _finalizing.add(poll.id)) {
          unawaited(
            finishPoll(group, poll, poll.winners.single)
                .then<void>((_) {})
                .catchError(_error)
                .whenComplete(() => _finalizing.remove(poll.id)),
          );
        }
      }
    }
    _publishGroupSchedules();
    _watchPeople();
    notifyListeners();
  }

  bool _canShareWith(PlannerGroup group) =>
      group.ownerId == meId || friendIds.contains(group.ownerId);

  void _publishGroupSchedules() {
    for (final group in myGroups.where(_canShareWith)) {
      if (!_cloudGroups.containsKey(group.id) ||
          !_publishedGroups.add(group.id)) {
        continue;
      }
      final ref = _groups.doc(group.id).collection('memberSchedules').doc(uid);
      unawaited(
        ref.set(_scheduleData(shared: true)).catchError((Object error) {
          _publishedGroups.remove(group.id);
          _error(error);
        }),
      );
    }
  }

  void _watchPeople() {
    final wanted = {
      ...friendIds,
      ...incomingRequests,
      ...outgoingRequests,
      for (final group in myGroups) ...group.memberIds,
    }..remove(meId);
    final sources = <String, String>{
      for (final group in myGroups.where(_canShareWith))
        for (final id in group.memberIds)
          if (id != meId) id: group.id,
      for (final id in friendIds) id: '',
    };
    for (final id in _profileSubscriptions.keys.toList()) {
      if (wanted.contains(id)) continue;
      unawaited(_profileSubscriptions.remove(id)!.cancel());
      people.remove(id);
    }
    for (final id in _peopleSubscriptions.keys.toList()) {
      if (sources[id] == _scheduleSources[id]) continue;
      unawaited(_peopleSubscriptions.remove(id)!.cancel());
      _scheduleSources.remove(id);
      _readSchedules(id, {});
    }
    for (final id in wanted) {
      people.putIfAbsent(id, () => Person(id: id, name: '그룹원', code: id));
      _profileSubscriptions.putIfAbsent(
        id,
        () => _profiles.doc(id).snapshots().listen((doc) {
          if (doc.data() case final d?) people[id] = readPerson(id, d);
          notifyListeners();
        }, onError: _error),
      );
      final source = sources[id];
      if (source == null) continue;
      _scheduleSources[id] = source;
      final ref = source.isEmpty
          ? _schedules.doc(id)
          : _groups.doc(source).collection('memberSchedules').doc(id);
      _peopleSubscriptions.putIfAbsent(
        id,
        () => ref.snapshots().listen((doc) {
          final data = doc.data() ?? {};
          _readSchedules(id, data);
          if (data['share'] case final bool share) {
            people[id]?.shareDetails = share;
          }
          notifyListeners();
        }, onError: _error),
      );
    }
  }

  String _linkId(String other) {
    final ids = [uid, other]..sort();
    return ids.join('~');
  }

  @override
  Future<List<Person>> findUsers(String query) async {
    final code = query.trim();
    if (!_friendCodePattern.hasMatch(code) || code == me.code) return [];
    final target = (await _friendCodes.doc(code).get()).data()?['uid'];
    if (target is! String || target == uid || friendIds.contains(target)) {
      return [];
    }
    final data = (await _profiles.doc(target).get()).data();
    if (data == null) return [];
    final p = readPerson(target, data);
    people[target] = p;
    return [p];
  }

  @override
  Future<void> sendFriendRequest(String id) => _links.doc(_linkId(id)).set({
    'from': uid,
    'to': id,
    'users': [uid, id],
    'accepted': false,
  });

  @override
  Future<void> acceptRequest(String id) =>
      _links.doc(_linkId(id)).update({'accepted': true});

  @override
  Future<void> declineRequest(String id) => _links.doc(_linkId(id)).delete();

  @override
  Future<void> removeFriend(String id) => declineRequest(id);

  @override
  void saveGroup(PlannerGroup group) {
    final current = groupData(group, uid);
    final before = _cloudGroups[group.id];
    final ref = _groups.doc(group.id);
    if (before == null) {
      unawaited(ref.set(current).catchError(_error));
      return;
    }
    if (group.ownerId != meId) {
      if (!group.memberIds.contains(meId)) {
        unawaited(
          ref
              .update({
                'members': FieldValue.arrayRemove([uid]),
              })
              .catchError(_error),
        );
      }
      return;
    }
    final changes = <String, dynamic>{
      for (final key in ['name', 'description', 'members'])
        if (!_same(before[key], current[key])) key: current[key],
    };
    final oldPolls = Data.from(before['polls'] as Map? ?? {});
    final newPolls = Data.from(current['polls'] as Map);
    for (final key in newPolls.keys) {
      if (!oldPolls.containsKey(key)) changes['polls.$key'] = newPolls[key];
    }
    final oldMeetings = {
      for (final m in records(before['meetings'])) m['id'] as String: m,
    };
    final newMeetings = {
      for (final m in records(current['meetings'])) m['id'] as String: m,
    };
    final changedMeetingIds = {
      ...oldMeetings.keys,
      ...newMeetings.keys,
    }.where((id) => !_same(oldMeetings[id], newMeetings[id])).toSet();
    if (changedMeetingIds.isEmpty) {
      if (changes.isNotEmpty) unawaited(ref.update(changes).catchError(_error));
      return;
    }
    unawaited(
      _db
          .runTransaction<void>((tx) async {
            final latest = (await tx.get(ref)).data();
            if (latest == null) return;
            final unchanged = records(latest['meetings'])
                .where((m) => !changedMeetingIds.contains(m['id']));
            tx.update(ref, {
              ...changes,
              'meetings': [
                ...unchanged,
                for (final id in changedMeetingIds)
                  if (newMeetings[id] case final meeting?) meeting,
              ],
            });
          })
          .catchError(_error),
    );
  }

  bool _same(dynamic left, dynamic right) {
    if (left is Map && right is Map) {
      return left.length == right.length &&
          left.keys.every(
            (key) => right.containsKey(key) && _same(left[key], right[key]),
          );
    }
    if (left is List && right is List) {
      return left.length == right.length &&
          Iterable<int>.generate(left.length)
              .every((i) => _same(left[i], right[i]));
    }
    return left == right;
  }

  @override
  void removeCloudGroup(PlannerGroup group) {
    if (group.ownerId == meId) {
      unawaited(_groups.doc(group.id).delete().catchError(_error));
    }
  }

  @override
  Future<bool> vote(PlannerGroup group, MeetingPoll poll, List<int> rankings) {
    if (rankings.length > 3 ||
        rankings.toSet().length != rankings.length ||
        rankings.any((i) => i < 0 || i >= poll.options.length)) {
      return Future.value(false);
    }
    final ref = _groups.doc(group.id);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data == null) return false;
      final fresh = readGroup(group.id, data, uid);
      final current = fresh.polls.where((p) => p.id == poll.id).firstOrNull;
      if (!fresh.memberIds.contains(meId) ||
          current == null ||
          !current.acceptsVotesAt(now) ||
          !current.voterIds.contains(meId)) {
        return false;
      }
      tx.update(ref, {
        'polls.${poll.id}.ballots.$uid': rankings,
        'votePoll': poll.id,
        'voteNonce': FieldValue.increment(1),
      });
      return true;
    });
  }

  @override
  Future<bool> finishPoll(PlannerGroup group, MeetingPoll poll, int option) {
    final ref = _groups.doc(group.id);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data == null) return false;
      final fresh = readGroup(group.id, data, uid);
      final current = fresh.polls.where((p) => p.id == poll.id).firstOrNull;
      if (fresh.ownerId != meId || current == null || current.closed) {
        return false;
      }
      current.voterIds.retainAll(fresh.memberIds);
      if (!current.readyAt(now) || !current.winners.contains(option)) {
        return false;
      }
      final o = current.options[option];
      tx.update(ref, {
        'polls.${poll.id}.selected': option,
        'meetings': FieldValue.arrayUnion([
          {
            'id': 'meeting_${poll.id}',
            'title': current.title,
            ...timeData(o.date, o.startMinute, o.endMinute),
          },
        ]),
      });
      return true;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_pushRefresh?.cancel());
    for (final subscription in [
      ..._subscriptions,
      ..._peopleSubscriptions.values,
      ..._profileSubscriptions.values,
    ]) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }
}
