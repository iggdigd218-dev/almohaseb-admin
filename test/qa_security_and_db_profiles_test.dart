import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:license_admin/admin_auth_ui.dart';
import 'package:license_admin/rtdb.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _jsonResp(Object? body, {int code = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      code,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Rtdb.instance.clientOverride = null;
    await Rtdb.instance.load();
  });

  group('validateFirebaseRtdbUrl', () {
    test('accepts valid HTTPS Firebase RTDB URLs and normalizes them', () {
      expect(
        validateFirebaseRtdbUrl(
            '  HTTPS://my-app-default-rtdb.europe-west1.firebasedatabase.app/  '),
        'https://my-app-default-rtdb.europe-west1.firebasedatabase.app',
      );
      expect(
        validateFirebaseRtdbUrl('https://nexora-staging.firebaseio.com///'),
        'https://nexora-staging.firebaseio.com',
      );
    });

    test('rejects insecure, non-Firebase, IP, userinfo, query, and path URLs', () {
      final invalidUrls = <String>[
        '',
        'http://nexora-staging.firebaseio.com',
        'javascript:alert(1)',
        'https://localhost/db',
        'https://127.0.0.1',
        'https://evil.com',
        'https://evil-firebaseio.com',
        'https://firebaseio.com.evil.com',
        'https://user:pass@nexora-staging.firebaseio.com',
        'https://nexora-staging.firebaseio.com?auth=secret',
        'https://nexora-staging.firebaseio.com/#frag',
        'https://nexora-staging.firebaseio.com/workspaces',
        'https://nexora-staging.firebaseio.com:8443',
      ];
      for (final raw in invalidUrls) {
        expect(
          () => validateFirebaseRtdbUrl(raw),
          throwsFormatException,
          reason: 'Should reject invalid URL: $raw',
        );
      }
    });
  });

  group('Database profiles isolation & switching', () {
    test('adds, persists, switches, and isolates session tokens across profiles',
        () async {
      final rtdb = Rtdb.instance;
      final officialId = DatabaseProfilesStore.kOfficialProfileId;
      final deviceIdBefore = rtdb.adminDeviceId;
      expect(deviceIdBefore, startsWith('ADM-'));

      // Authenticate official profile in memory via simulated sign-in
      rtdb.clientOverride = MockClient((req) async {
        if (req.url.host == 'identitytoolkit.googleapis.com') {
          return _jsonResp({
            'idToken': 'IDTOK-OFFICIAL',
            'refreshToken': 'RT-OFFICIAL',
            'localId': kOfficialAdminUid,
            'expiresIn': '3600',
          });
        }
        if (req.url.path.endsWith('/system/admin_devices.json')) {
          return _jsonResp(null);
        }
        if (req.method == 'PUT' && req.url.path.contains('/system/admin_devices/')) {
          return _jsonResp({'status': 'approved'});
        }
        return _jsonResp({});
      });

      await rtdb.signInWithEmailPassword(
        email: 'owner@nexora.app',
        password: 'StrongPassword123',
        rememberSession: true,
        deviceLabel: 'هاتف الاختبار',
      );
      expect(rtdb.hasActiveAdminSession, isTrue);
      expect(rtdb.adminUid, kOfficialAdminUid);
      expect(rtdb.deviceAuthStatus, 'authorized');
      expect(rtdb.currentOwnerEmail, 'owner@nexora.app');

      // Add a second staging profile with its own API key
      final staging = await rtdb.addDatabaseProfile(
        name: 'نسخة التجربة',
        rawUrl: 'https://nexora-staging.firebasedatabase.app',
        environment: DatabaseEnvironment.staging,
        firebaseApiKey: 'AIzaSyStagingCustomKey123456',
      );
      expect(rtdb.databaseProfiles.length, 2);

      // Duplicate URL must be rejected
      await expectLater(
        rtdb.addDatabaseProfile(
          name: 'نسخة مكررة',
          rawUrl: 'https://nexora-staging.firebasedatabase.app/',
        ),
        throwsFormatException,
      );

      // Seed fake cached usage data before switching
      final sp = await SharedPreferences.getInstance();
      await sp.setString('fb_usage_ws_exact_cache_v1', '{"old":1}');
      await sp.setString('fb_usage_last_report_v1', '{"old":1}');
      pendingAdminActions.add({'action': 'stale'});

      // Switch to staging -> official token and caches must be cleared!
      await rtdb.switchDatabaseProfile(staging.id);
      expect(rtdb.activeProfileId, staging.id);
      expect(rtdb.baseUrl, 'https://nexora-staging.firebasedatabase.app');
      expect(rtdb.activeFirebaseApiKey, 'AIzaSyStagingCustomKey123456');
      expect(rtdb.hasActiveAdminSession, isFalse);
      expect(rtdb.adminUid, isEmpty);
      expect(rtdb.currentOwnerEmail, isEmpty);
      expect(rtdb.isAdminTokenMissing, isTrue);
      expect(pendingAdminActions, isEmpty);
      expect(sp.getString('fb_usage_ws_exact_cache_v1'), isNull);
      expect(sp.getString('fb_usage_last_report_v1'), isNull);
      expect(rtdb.adminDeviceId, deviceIdBefore);

      // Switching back restores official remembered session independently
      await rtdb.switchDatabaseProfile(officialId);
      expect(rtdb.activeProfileId, officialId);
      expect(rtdb.hasActiveAdminSession, isTrue);
      expect(rtdb.currentOwnerEmail, 'owner@nexora.app');

      // Deleting built-in profile must throw
      await expectLater(
        rtdb.removeDatabaseProfile(officialId),
        throwsStateError,
      );

      // Deleting custom profile clears it cleanly
      await rtdb.removeDatabaseProfile(staging.id);
      expect(rtdb.databaseProfiles.length, 1);
    });

    test('blocks sign-in when device is blocked or unregistered with approved peers',
        () async {
      final rtdb = Rtdb.instance;
      final selfId = rtdb.adminDeviceId;

      // Case 1: device is explicitly blocked
      rtdb.clientOverride = MockClient((req) async {
        if (req.url.host == 'identitytoolkit.googleapis.com') {
          return _jsonResp({
            'idToken': 'IDTOK-TEST',
            'refreshToken': 'RT-TEST',
            'localId': kOfficialAdminUid,
            'expiresIn': '3600',
          });
        }
        if (req.url.path.endsWith('/system/admin_devices.json')) {
          return _jsonResp({
            selfId: {'status': 'blocked', 'label': 'Old Phone'},
          });
        }
        return _jsonResp({});
      });

      await expectLater(
        rtdb.signInWithEmailPassword(
          email: 'owner@nexora.app',
          password: 'StrongPassword123',
        ),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('حظر'),
        )),
      );
      expect(rtdb.hasActiveAdminSession, isFalse);
      expect(rtdb.adminDeviceId, selfId);

      // Case 2: another approved device exists -> new device becomes pending
      String? putPath;
      String? putStatus;
      rtdb.clientOverride = MockClient((req) async {
        if (req.url.host == 'identitytoolkit.googleapis.com') {
          return _jsonResp({
            'idToken': 'IDTOK-TEST',
            'refreshToken': 'RT-TEST',
            'localId': kOfficialAdminUid,
            'expiresIn': '3600',
          });
        }
        if (req.url.path.endsWith('/system/admin_devices.json')) {
          return _jsonResp({
            'ADM-OTHER-DEVICE': {
              'status': 'approved',
              'label': 'Main Owner Phone',
              'owner_email': 'owner@nexora.app',
            },
          });
        }
        if (req.method == 'PUT' && req.url.path.contains('/system/admin_devices/$selfId')) {
          putPath = req.url.path;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          putStatus = '${body['status']}';
          return _jsonResp(body);
        }
        return _jsonResp({});
      });

      await expectLater(
        rtdb.signInWithEmailPassword(
          email: 'owner@nexora.app',
          password: 'StrongPassword123',
        ),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('غير معتمد'),
        )),
      );
      expect(putPath, contains(selfId));
      expect(putStatus, 'pending');
      expect(rtdb.hasActiveAdminSession, isFalse);
      expect(rtdb.adminDeviceId, selfId);
    });

    test('signOutAdmin clears session keys and preserves device ID', () async {
      final rtdb = Rtdb.instance;
      final selfId = rtdb.adminDeviceId;
      rtdb.clientOverride = MockClient((req) async {
        if (req.url.host == 'identitytoolkit.googleapis.com') {
          return _jsonResp({
            'idToken': 'IDTOK-OUT',
            'refreshToken': 'RT-OUT',
            'localId': kOfficialAdminUid,
            'expiresIn': '3600',
          });
        }
        if (req.url.path.endsWith('/system/admin_devices.json')) {
          return _jsonResp(null);
        }
        return _jsonResp({});
      });

      await rtdb.signInWithEmailPassword(
        email: 'owner@nexora.app',
        password: 'StrongPassword123',
        rememberSession: true,
      );
      expect(rtdb.hasActiveAdminSession, isTrue);

      await rtdb.signOutAdmin();
      expect(rtdb.hasActiveAdminSession, isFalse);
      expect(rtdb.adminDeviceId, selfId);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString(DatabaseProfilesStore.kAdminDeviceIdPrefKey), selfId);
      expect(
        sp.getString(DatabaseProfilesStore.sessionKey('official', 'id_token')),
        isNull,
      );
    });

    test('retains remembered session for owner UID LlwZEqVEKWRKxW1qFiyLHZKQpNs2 across reload',
        () async {
      const ownerUid = 'LlwZEqVEKWRKxW1qFiyLHZKQpNs2';
      expect(kOfficialAdminUids, contains(ownerUid));
      final rtdb = Rtdb.instance;
      rtdb.clientOverride = MockClient((req) async {
        if (req.url.host == 'identitytoolkit.googleapis.com') {
          return _jsonResp({
            'idToken': 'IDTOK-OWNER',
            'refreshToken': 'RT-OWNER',
            'localId': ownerUid,
            'expiresIn': '3600',
          });
        }
        if (req.url.path.endsWith('/system/admin_devices.json')) {
          return _jsonResp(null);
        }
        if (req.method == 'PUT' && req.url.path.contains('/system/admin_devices/')) {
          return _jsonResp({'status': 'approved'});
        }
        return _jsonResp({});
      });
      await rtdb.signInWithEmailPassword(
        email: 'owner@almohaseb.app',
        password: 'StrongPassword123',
        rememberSession: true,
      );
      expect(rtdb.hasActiveAdminSession, isTrue);
      expect(rtdb.adminUid, ownerUid);
      await rtdb.load();
      expect(rtdb.hasActiveAdminSession, isTrue);
      expect(rtdb.adminUid, ownerUid);
    });
  });

  group('AdminAuthGate & SignIn UI', () {
    testWidgets('shows AdminSignInScreen when signed out and validates added DB URL',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final tick = ValueNotifier<int>(0);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminAuthGate(
            refreshTick: tick,
            child: const Scaffold(body: Text('DASHBOARD_CONTENT')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('DASHBOARD_CONTENT'), findsNothing);
      expect(find.text('دخول المالك — إدارة المحاسب'), findsOneWidget);
      expect(find.text('الإنتاج الرئيسي'), findsOneWidget);
      expect(find.text('تسجيل الدخول الآمن'), findsOneWidget);

      // Open add database profile dialog and test URL validation
      await tester.tap(find.text('إضافة قاعدة بيانات أخرى لنفس التطبيق'));
      await tester.pumpAndSettle();
      expect(find.text('إضافة قاعدة بيانات جديدة'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(
            TextField, 'اسم القاعدة (مثال: نسخة التجربة / عميل ب)'),
        'قاعدة غير آمنة',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'رابط Firebase RTDB (HTTPS فقط)'),
        'http://evil.example.com',
      );
      await tester.tap(find.text('تحقق وإضافة'));
      await tester.pumpAndSettle();

      expect(find.text('يُسمح بروابط HTTPS الآمنة فقط.'), findsOneWidget);
      expect(Rtdb.instance.databaseProfiles.length, 1);
    });
  });
}
