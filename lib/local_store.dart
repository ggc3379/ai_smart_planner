import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_data.dart';
import 'models.dart';
import 'store.dart';

class LocalPlannerStore extends PlannerStore {
  LocalPlannerStore._(Person person, this._preferences)
    : super(account: person);

  static const _key = 'planner.local.v1';
  final SharedPreferencesAsync _preferences;
  Future<void> _pending = Future.value();
  String? _error;
  bool _disposed = false;

  @override
  String? get syncError => _error;

  static Future<LocalPlannerStore> open() async {
    final preferences = SharedPreferencesAsync();
    try {
      final raw = await preferences.getString(_key);
      if (raw != null) {
        final data = Data.from(jsonDecode(raw) as Map);
        final store = LocalPlannerStore._(
          readPerson(PlannerStore.meId, Data.from(data['person'] as Map)),
          preferences,
        );
        store.weeklyBlocks.addAll(
          records(data['weekly'])
              .map((item) => readWeekly(PlannerStore.meId, item)),
        );
        store.events.addAll(
          records(data['events'])
              .map((item) => readEvent(PlannerStore.meId, item)),
        );
        store.groups.addAll(
          records(data['groups']).map(
            (item) => readGroup(item['id'] as String, item, PlannerStore.meId),
          ),
        );
        return store;
      }
    } catch (_) {
      return LocalPlannerStore._(
        Person(id: PlannerStore.meId, name: '나', code: ''),
        preferences,
      ).._error = '기기에 저장된 일정을 불러오지 못했어요.';
    }
    return LocalPlannerStore._(
      Person(id: PlannerStore.meId, name: '나', code: ''),
      preferences,
    );
  }

  @override
  void notifyListeners() {
    final snapshot = jsonEncode({
      'person': personData(me),
      'weekly': [for (final item in weeklyBlocks) weeklyData(item, item.title)],
      'events': [for (final item in events) eventData(item, item.title)],
      'groups': [
        for (final group in groups)
          {'id': group.id, ...groupData(group, PlannerStore.meId)},
      ],
    });
    _pending = _pending
        .then((_) => _preferences.setString(_key, snapshot))
        .catchError((Object _) {
          if (_disposed) return;
          _error = '기기에 변경 사항을 저장하지 못했어요.';
          super.notifyListeners();
        });
    unawaited(_pending);
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
