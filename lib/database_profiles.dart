// ملفات تعريف قواعد البيانات والتحقق الأمني من الروابط والأجهزة المصرح بها.
// يضمن عزل كل قاعدة بيانات بجلسة مصادقة مستقلة ومنع إرسال التوكن إلى روابط غير موثوقة.

import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// بيئة قاعدة البيانات لتسهيل التمييز البصري وتقليل الأخطاء البشرية.
enum DatabaseEnvironment {
  production,
  staging,
  custom;

  String get labelAr {
    switch (this) {
      case DatabaseEnvironment.production:
        return 'إنتاج';
      case DatabaseEnvironment.staging:
        return 'تجريبي';
      case DatabaseEnvironment.custom:
        return 'مخصصة';
    }
  }

  String get storageKey {
    switch (this) {
      case DatabaseEnvironment.production:
        return 'production';
      case DatabaseEnvironment.staging:
        return 'staging';
      case DatabaseEnvironment.custom:
        return 'custom';
    }
  }

  static DatabaseEnvironment fromKey(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'production':
      case 'prod':
        return DatabaseEnvironment.production;
      case 'staging':
      case 'test':
      case 'dev':
        return DatabaseEnvironment.staging;
      default:
        return DatabaseEnvironment.custom;
    }
  }
}

final RegExp _ipv4Re = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
final RegExp _validSubdomainLabelRe = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');

/// التحقق الصارم من رابط Firebase Realtime Database قبل حفظه أو الاتصال به.
/// يمنع استخدام http أو روابط خارجية أو حقن مسارات/معاملات أو بيانات دخول داخل الرابط.
String validateFirebaseRtdbUrl(String raw) {
  final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
  if (trimmed.isEmpty) {
    throw const FormatException('رابط قاعدة البيانات مطلوب.');
  }
  if (trimmed.contains(RegExp(r'\s'))) {
    throw const FormatException('رابط قاعدة البيانات لا يجب أن يحتوي على مسافات.');
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
    throw const FormatException('صيغة الرابط غير صالحة.');
  }
  if (uri.scheme.toLowerCase() != 'https') {
    throw const FormatException('يُسمح بروابط HTTPS الآمنة فقط.');
  }
  if (uri.userInfo.isNotEmpty) {
    throw const FormatException('لا يُسمح بتضمين بيانات دخول داخل الرابط.');
  }
  if (uri.hasQuery || uri.hasFragment) {
    throw const FormatException('يجب إدخال رابط القاعدة الجذر فقط دون معاملات إضافية.');
  }
  if (uri.path.isNotEmpty && uri.path != '/') {
    throw const FormatException('يجب إدخال رابط جذر قاعدة البيانات فقط دون مسار فرعي.');
  }
  if (uri.hasPort && uri.port != 443) {
    throw const FormatException('المنفذ غير مسموح لروابط Firebase RTDB.');
  }

  final host = uri.host.toLowerCase();
  if (host.isEmpty ||
      host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.contains(':') ||
      _ipv4Re.hasMatch(host)) {
    throw const FormatException('النطاق غير مسموح. استخدم رابط Firebase RTDB رسمياً.');
  }

  const allowedSuffixes = <String>[
    '.firebaseio.com',
    '.firebasedatabase.app',
  ];
  String? matchedSuffix;
  for (final suffix in allowedSuffixes) {
    if (host.endsWith(suffix) && host.length > suffix.length) {
      matchedSuffix = suffix;
      break;
    }
  }
  if (matchedSuffix == null) {
    throw const FormatException(
      'يُسمح فقط بنطاقات Firebase الرسمية (*.firebaseio.com أو *.firebasedatabase.app).',
    );
  }

  final prefix = host.substring(0, host.length - matchedSuffix.length);
  final labels = prefix.split('.');
  if (labels.isEmpty || labels.any((l) => !_validSubdomainLabelRe.hasMatch(l))) {
    throw const FormatException('اسم نطاق قاعدة البيانات غير صالح.');
  }

  return 'https://$host';
}

/// التحقق من مفتاح Firebase Web API Key إن تم إدخاله لمشروع منفصل.
String normalizeOptionalFirebaseApiKey(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  if (clean.contains(RegExp(r'\s')) || clean.length < 16 || clean.length > 128) {
    throw const FormatException('مفتاح Firebase Web API Key غير صالح.');
  }
  return clean;
}

/// ملف تعريف قاعدة بيانات محفوظة (لا يحتوي أبداً على كلمة مرور أو توكن).
class DatabaseProfile {
  final String id;
  final String name;
  final String databaseUrl;
  final String firebaseApiKey;
  final DatabaseEnvironment environment;
  final String lastEmail;
  final bool isBuiltIn;
  final int lastConnectedAtMs;

  const DatabaseProfile({
    required this.id,
    required this.name,
    required this.databaseUrl,
    this.firebaseApiKey = '',
    this.environment = DatabaseEnvironment.custom,
    this.lastEmail = '',
    this.isBuiltIn = false,
    this.lastConnectedAtMs = 0,
  });

  String get hostLabel {
    final uri = Uri.tryParse(databaseUrl);
    return uri?.host.isNotEmpty == true ? uri!.host : databaseUrl;
  }

  DatabaseProfile copyWith({
    String? id,
    String? name,
    String? databaseUrl,
    String? firebaseApiKey,
    DatabaseEnvironment? environment,
    String? lastEmail,
    bool? isBuiltIn,
    int? lastConnectedAtMs,
  }) {
    return DatabaseProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      databaseUrl: databaseUrl ?? this.databaseUrl,
      firebaseApiKey: firebaseApiKey ?? this.firebaseApiKey,
      environment: environment ?? this.environment,
      lastEmail: lastEmail ?? this.lastEmail,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      lastConnectedAtMs: lastConnectedAtMs ?? this.lastConnectedAtMs,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'databaseUrl': databaseUrl,
        'firebaseApiKey': firebaseApiKey,
        'environment': environment.storageKey,
        'lastEmail': lastEmail,
        'isBuiltIn': isBuiltIn,
        'lastConnectedAtMs': lastConnectedAtMs,
      };

  static DatabaseProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    final name = '${raw['name'] ?? ''}'.trim();
    final rawUrl = '${raw['databaseUrl'] ?? ''}'.trim();
    if (id.isEmpty || name.isEmpty || rawUrl.isEmpty) return null;
    try {
      final normalizedUrl = validateFirebaseRtdbUrl(rawUrl);
      final rawKey = '${raw['firebaseApiKey'] ?? ''}'.trim();
      final cleanKey = rawKey.isEmpty ? '' : normalizeOptionalFirebaseApiKey(rawKey);
      return DatabaseProfile(
        id: id,
        name: name,
        databaseUrl: normalizedUrl,
        firebaseApiKey: cleanKey,
        environment: DatabaseEnvironment.fromKey('${raw['environment'] ?? ''}'),
        lastEmail: '${raw['lastEmail'] ?? ''}'.trim(),
        isBuiltIn: raw['isBuiltIn'] == true,
        lastConnectedAtMs: int.tryParse('${raw['lastConnectedAtMs'] ?? 0}') ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  static DatabaseProfile officialProfile({required String defaultUrl}) =>
      DatabaseProfile(
        id: DatabaseProfilesStore.kOfficialProfileId,
        name: 'الإنتاج الرئيسي',
        databaseUrl: validateFirebaseRtdbUrl(defaultUrl),
        environment: DatabaseEnvironment.production,
        isBuiltIn: true,
      );
}

/// سجل جهاز مصرح به لإدارة النظام في المسار السحابي `system/admin_devices/{deviceId}`.
class AdminDeviceRecord {
  final String deviceId;
  final String label;
  final String ownerEmail;
  final String status; // 'approved' | 'pending' | 'blocked'
  final String uid;
  final int createdAtMs;
  final int lastSeenAtMs;

  const AdminDeviceRecord({
    required this.deviceId,
    required this.label,
    required this.ownerEmail,
    required this.status,
    required this.uid,
    required this.createdAtMs,
    required this.lastSeenAtMs,
  });

  bool get isApproved => status == 'approved';
  bool get isBlocked => status == 'blocked' || status == 'revoked';
  bool get isPending => status == 'pending';

  static AdminDeviceRecord fromMap(String id, Map raw) => AdminDeviceRecord(
        deviceId: id,
        label: '${raw['label'] ?? ''}'.trim(),
        ownerEmail: '${raw['owner_email'] ?? ''}'.trim(),
        status: '${raw['status'] ?? 'pending'}'.trim().toLowerCase(),
        uid: '${raw['uid'] ?? ''}'.trim(),
        createdAtMs: int.tryParse('${raw['created_at'] ?? 0}') ?? 0,
        lastSeenAtMs: int.tryParse('${raw['last_seen_at'] ?? 0}') ?? 0,
      );
}

/// تخزين ملفات قواعد البيانات ومفاتيح الجلسات المعزولة ومعرّف الجهاز الدائم.
class DatabaseProfilesStore {
  static const String kOfficialProfileId = 'official';
  static const String kProfilesPrefKey = 'db_profiles_v1';
  static const String kActiveProfileIdPrefKey = 'active_db_profile_id_v1';
  static const String kAdminDeviceIdPrefKey = 'admin_device_id_v1';

  static String sessionKey(String profileId, String suffix) {
    final safeId = profileId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'db_prof_session_${safeId}_$suffix';
  }

  static String generateProfileId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(4, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'db_${DateTime.now().millisecondsSinceEpoch}_$hex';
  }

  /// توليد معرّف دائم لهذا التثبيت من تطبيق الإدارة (لا يتغير عند تسجيل الخروج).
  static Future<String> getOrCreateAdminDeviceId(SharedPreferences sp) async {
    final existing = (sp.getString(kAdminDeviceIdPrefKey) ?? '').trim();
    if (existing.isNotEmpty && existing.startsWith('ADM-')) {
      return existing;
    }
    final rng = Random.secure();
    final bytes = List<int>.generate(8, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    final created = 'ADM-$hex';
    await sp.setString(kAdminDeviceIdPrefKey, created);
    return created;
  }

  static Future<List<DatabaseProfile>> loadProfiles({
    required String officialUrl,
  }) async {
    final sp = await SharedPreferences.getInstance();
    final official = DatabaseProfile.officialProfile(defaultUrl: officialUrl);
    final raw = sp.getString(kProfilesPrefKey);
    if (raw == null || raw.trim().isEmpty) {
      return <DatabaseProfile>[official];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <DatabaseProfile>[official];
      final list = <DatabaseProfile>[official];
      final seenIds = <String>{official.id};
      for (final item in decoded) {
        final parsed = DatabaseProfile.fromJson(item);
        if (parsed == null) continue;
        if (parsed.id == official.id) {
          list[0] = official.copyWith(
            lastEmail: parsed.lastEmail,
            lastConnectedAtMs: parsed.lastConnectedAtMs,
          );
          continue;
        }
        if (seenIds.add(parsed.id)) {
          list.add(parsed.copyWith(isBuiltIn: false));
        }
      }
      return list;
    } catch (_) {
      return <DatabaseProfile>[official];
    }
  }

  static Future<void> saveProfiles(List<DatabaseProfile> profiles) async {
    final sp = await SharedPreferences.getInstance();
    final encoded = jsonEncode(profiles.map((p) => p.toJson()).toList());
    await sp.setString(kProfilesPrefKey, encoded);
  }

  static Future<String> loadActiveProfileId() async {
    final sp = await SharedPreferences.getInstance();
    final raw = (sp.getString(kActiveProfileIdPrefKey) ?? '').trim();
    return raw.isEmpty ? kOfficialProfileId : raw;
  }

  static Future<void> saveActiveProfileId(String id) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(kActiveProfileIdPrefKey, id.trim());
  }

  static Future<void> clearProfileSession(
    SharedPreferences sp,
    String profileId,
  ) async {
    for (final suffix in const <String>[
      'id_token',
      'refresh_token',
      'admin_rt',
      'admin_uid',
      'expiry_ms',
      'email',
      'device_status',
    ]) {
      await sp.remove(sessionKey(profileId, suffix));
    }
  }
}
