import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'models.dart';
import 'store.dart';

class GoogleServices {
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _project = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const _authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
  static const _serverClient = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );
  static const _iosClient = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static const _scope =
      'https://www.googleapis.com/auth/calendar.events.readonly';

  Future<void>? _googleInitialization;

  Future<void> initialize() async {
    if (!kIsWeb &&
        defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      throw const GoogleConnectionException(
        '이 기기에서는 브라우저에서 플래너를 열어 Google 계정으로 로그인해 주세요.',
      );
    }
    final fields = {
      'FIREBASE_API_KEY': _apiKey,
      'FIREBASE_APP_ID': _appId,
      'FIREBASE_PROJECT_ID': _project,
      'FIREBASE_MESSAGING_SENDER_ID': _sender,
    };
    final missing = fields.entries
        .where((entry) => entry.value.trim().isEmpty)
        .map((entry) => entry.key)
        .toList();
    if (!kIsWeb && missing.length == fields.length) {
      await Firebase.initializeApp();
      return;
    }
    if (missing.isNotEmpty) {
      throw GoogleConnectionException(
        'Firebase 앱 설정에 다음 값이 필요합니다. ${missing.join(', ')}',
      );
    }
    final appPlatform = kIsWeb
        ? 'web'
        : defaultTargetPlatform == TargetPlatform.android
        ? 'android'
        : 'ios';
    if (!_appId.contains(':$appPlatform:')) {
      throw GoogleConnectionException(
        '현재 플랫폼($appPlatform)에 등록된 Firebase 앱 ID를 사용해 주세요.',
      );
    }
    await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: _apiKey,
        appId: _appId,
        projectId: _project,
        messagingSenderId: _sender,
        authDomain: _authDomain.isEmpty
            ? '$_project.firebaseapp.com'
            : _authDomain,
        iosClientId: _iosClient.isEmpty ? null : _iosClient,
      ),
    );
  }

  Future<void> _initializeGoogle() async {
    if (kIsWeb) return;
    try {
      await (_googleInitialization ??= GoogleSignIn.instance.initialize(
        clientId: defaultTargetPlatform == TargetPlatform.iOS
            ? (_iosClient.isEmpty
                  ? Firebase.app().options.iosClientId
                  : _iosClient)
            : null,
        serverClientId: _serverClient.isEmpty ? null : _serverClient,
      ));
    } catch (_) {
      _googleInitialization = null;
      rethrow;
    }
  }

  Future<void> signIn() async {
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      await FirebaseAuth.instance.signInWithPopup(provider);
      return;
    }
    await _initializeGoogle();
    final google = await GoogleSignIn.instance.authenticate();
    final idToken = google.authentication.idToken;
    if (idToken == null) {
      throw const GoogleConnectionException(
        'Google ID 토큰을 받지 못했어요. Firebase 프로젝트의 웹 OAuth 클라이언트 설정을 확인해 주세요.',
      );
    }
    await FirebaseAuth.instance.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
  }

  Future<void> signOut() async {
    try {
      if (!kIsWeb && _googleInitialization != null) {
        await GoogleSignIn.instance.signOut();
      }
    } finally {
      await FirebaseAuth.instance.signOut();
    }
  }

  Future<List<CalendarEvent>> importCalendar(User user, DateTime today) async {
    String? accessToken;
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..addScope(_scope)
        ..setCustomParameters({
          'prompt': 'consent',
          if (user.email case final email?) 'login_hint': email,
        });
      final result = await user.reauthenticateWithPopup(provider);
      accessToken = (result.credential as OAuthCredential?)?.accessToken;
    } else {
      await _initializeGoogle();
      final google = await GoogleSignIn.instance.authenticate();
      if (google.email.toLowerCase() != user.email?.toLowerCase()) {
        throw const GoogleConnectionException('플래너에 로그인한 Google 계정을 선택해 주세요.');
      }
      final client = google.authorizationClient;
      final authorization =
          await client.authorizationForScopes([_scope]) ??
          await client.authorizeScopes([_scope]);
      accessToken = authorization.accessToken;
    }
    if (accessToken == null) {
      throw const GoogleConnectionException('Google 캘린더 읽기 권한을 허용해 주세요.');
    }

    final from = DateTime(today.year, today.month, today.day - 30);
    final to = DateTime(today.year, today.month, today.day + 121);
    final events = <CalendarEvent>[];
    String? page;
    do {
      final uri = Uri.https(
        'www.googleapis.com',
        '/calendar/v3/calendars/primary/events',
        {
          'timeMin': from.toUtc().toIso8601String(),
          'timeMax': to.toUtc().toIso8601String(),
          'singleEvents': 'true',
          'showDeleted': 'false',
          'maxResults': '2500',
          if (page != null) 'pageToken': page,
        },
      );
      final response = await http
          .get(uri, headers: {'Authorization': 'Bearer $accessToken'})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw GoogleConnectionException(_calendarErrorMessage(response));
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      for (final item in (data['items'] as List? ?? const [])) {
        events.addAll(
          googleEventSegments(item as Map<String, dynamic>, from, to),
        );
      }
      page = data['nextPageToken'] as String?;
    } while (page != null);
    return events;
  }
}

String _calendarErrorMessage(http.Response response) {
  final reasons = <String>{};
  try {
    final body = jsonDecode(response.body);
    final error = body is Map ? body['error'] : null;
    if (error is Map) {
      for (final key in ['errors', 'details']) {
        final entries = error[key];
        if (entries is List) {
          for (final entry in entries.whereType<Map>()) {
            if (entry['reason'] case final String reason) reasons.add(reason);
          }
        }
      }
    }
  } on FormatException {
    // Some gateways return an HTML response.
  }
  final message = switch (response.statusCode) {
    401 => 'Google 캘린더 권한이 만료됐어요. 다시 가져와 주세요.',
    403
        when reasons.any(
          {'SERVICE_DISABLED', 'accessNotConfigured'}.contains,
        ) =>
      '팀 Google Cloud 프로젝트에서 Google Calendar API를 사용 설정해 주세요.',
    403
        when reasons.any(
          {
            'ACCESS_TOKEN_SCOPE_INSUFFICIENT',
            'insufficientPermissions',
          }.contains,
        ) =>
      'Google 캘린더 읽기 권한이 빠졌어요. 다시 가져오기를 누르고 동의 화면에서 캘린더 권한을 선택해 주세요.',
    429 || 403
        when reasons.any(
              {
                'rateLimitExceeded',
                'userRateLimitExceeded',
                'quotaExceeded',
              }.contains,
            ) ||
            response.statusCode == 429 =>
      'Google 캘린더 요청 한도에 도달했어요. 잠시 후 다시 시도해 주세요.',
    403 => 'Google 캘린더 접근이 거부됐어요. 팀 프로젝트의 Calendar API 활성화와 로그인 계정의 캘린더 권한을 확인해 주세요.',
    _ => 'Google 캘린더 일정을 불러오지 못했어요.',
  };
  return '$message (HTTP ${response.statusCode}${reasons.isEmpty ? '' : ' · ${reasons.join(', ')}'})';
}

class GoogleConnectionException implements Exception {
  const GoogleConnectionException(this.message);
  final String message;
}

bool googleConnectionCancelled(Object error) =>
    error is GoogleSignInException &&
        error.code == GoogleSignInExceptionCode.canceled ||
    error is FirebaseAuthException &&
        {
          'popup-closed-by-user',
          'cancelled-popup-request',
        }.contains(error.code);

String googleConnectionMessage(Object error) {
  if (error is GoogleConnectionException) return error.message;
  if (error is PlatformException &&
      (error.message?.contains(
            'Failed to load FirebaseOptions from resource',
          ) ??
          false)) {
    return '이 Android 빌드에 Firebase 설정이 없어요. android/app/google-services.json을 넣어 다시 빌드해 주세요.';
  }
  if (error is TimeoutException) {
    return '서버 응답이 지연됐어요. 네트워크 연결을 확인하고 다시 시도해 주세요.';
  }
  if (error is GoogleSignInException) {
    return 'Google 로그인 설정을 확인해 주세요. Android는 앱 ID, 패키지명, 서명 SHA 지문과 웹 OAuth 클라이언트가 같은 Firebase 프로젝트에 등록되어야 합니다. (${error.code.name})';
  }
  if (error is FirebaseException) {
    final message = switch (error.code) {
      'unauthorized-domain' =>
        'Firebase Authentication의 승인된 도메인에 현재 호스트를 추가해 주세요.',
      'operation-not-allowed' =>
        'Firebase Authentication에서 Google 로그인 제공업체를 활성화해 주세요.',
      'configuration-not-found' => '연결된 Firebase 프로젝트의 Authentication에서 시작하기를 누른 뒤 Google 로그인 제공업체를 활성화해 주세요.',
      'popup-blocked' => '브라우저에서 팝업을 허용하고 다시 로그인해 주세요.',
      'invalid-api-key' ||
      'app-not-authorized' => '현재 앱에 등록된 Firebase API 키와 앱 설정을 확인해 주세요.',
      'user-mismatch' => '플래너에 로그인한 Google 계정을 선택해 주세요.',
      'permission-denied' =>
        '로그인은 완료됐지만 일정 데이터 접근이 거부됐어요. 같은 프로젝트에 Firestore 규칙을 배포해 주세요.',
      'not-found' => 'Firebase 프로젝트에 Cloud Firestore 기본 데이터베이스를 생성해 주세요.',
      'unavailable' when error.plugin == 'cloud_firestore' => 'Google 로그인은 완료됐지만 Firestore에 연결할 수 없어요. Firebase 콘솔에서 (default) 데이터베이스와 보안 규칙을 확인해 주세요. 설정이 되어 있다면 다른 네트워크에서도 연결을 확인해 주세요.',
      'network-request-failed' || 'unavailable' => '네트워크 연결을 확인하고 다시 시도해 주세요.',
      'no-app' || 'not-initialized' || 'core/not-initialized' => 'Firebase 앱을 초기화하지 못했어요. Android는 google-services.json, iOS는 GoogleService-Info.plist를 확인해 주세요.',
      _ => 'Google 계정 또는 Firebase 연결을 완료하지 못했어요.',
    };
    return '$message (${error.plugin}/${error.code})';
  }
  return '연결을 완료하지 못했어요. 네트워크와 프로젝트 설정을 확인해 주세요.';
}

Iterable<CalendarEvent> googleEventSegments(
  Map<String, dynamic> item,
  DateTime from,
  DateTime to,
) sync* {
  if (item['status'] == 'cancelled' || item['transparency'] == 'transparent') {
    return;
  }
  final start = item['start'] as Map?;
  final end = item['end'] as Map?;
  final id = item['id'] as String?;
  if (start == null || end == null || id == null) return;
  final allDay = start['date'] != null;
  DateTime? read(Map value) {
    final raw = value[allDay ? 'date' : 'dateTime'];
    if (raw is! String) return null;
    final parsed = DateTime.tryParse(raw);
    return allDay ? parsed : parsed?.toLocal();
  }

  final first = read(start);
  final last = read(end);
  if (first == null || last == null || !last.isAfter(first)) return;
  final title = (item['summary'] as String?) ?? 'Google 캘린더 일정';
  final firstDay = justDate(first);
  var day = firstDay.isBefore(from) ? from : firstDay;
  while (day.isBefore(last) && day.isBefore(to)) {
    final next = DateTime(day.year, day.month, day.day + 1);
    final startMinute = allDay || first.isBefore(day)
        ? 0
        : first.hour * 60 + first.minute;
    final endMinute = allDay || !last.isBefore(next)
        ? 1440
        : last.hour * 60 +
              last.minute +
              (last.second > 0 || last.millisecond > 0 ? 1 : 0);
    if (endMinute > startMinute) {
      yield CalendarEvent(
        id: 'google:$id:${day.toIso8601String()}',
        ownerId: PlannerStore.meId,
        title: title,
        date: day,
        kind: ScheduleKind.fixed,
        allDay: allDay,
        startMinute: startMinute,
        endMinute: endMinute,
      );
    }
    day = next;
  }
}
