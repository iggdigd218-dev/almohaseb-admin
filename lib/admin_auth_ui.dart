// واجهات تسجيل دخول المالك وإدارة ملفات قواعد البيانات والأجهزة المصرح بها.
// لا يُسمح بالدخول بواسطة رابط قاعدة البيانات وحده؛ اختيار القاعدة يسبق المصادقة المستقلة.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'rtdb.dart';

Color databaseEnvironmentColor(DatabaseEnvironment env) {
  switch (env) {
    case DatabaseEnvironment.production:
      return const Color(0xFF16A34A);
    case DatabaseEnvironment.staging:
      return const Color(0xFFD97706);
    case DatabaseEnvironment.custom:
      return const Color(0xFF4F46E5);
  }
}

IconData databaseEnvironmentIcon(DatabaseEnvironment env) {
  switch (env) {
    case DatabaseEnvironment.production:
      return Icons.verified_user_rounded;
    case DatabaseEnvironment.staging:
      return Icons.science_outlined;
    case DatabaseEnvironment.custom:
      return Icons.dns_outlined;
  }
}

String _fmtDeviceTime(int ms) {
  if (ms <= 0) return '—';
  try {
    return DateFormat('yyyy/MM/dd HH:mm').format(DateTime.fromMillisecondsSinceEpoch(ms));
  } catch (_) {
    return '—';
  }
}

/// بوابة المصادقة الرئيسية: لا تفتح لوحة الإدارة إلا بوجود جلسة مشرف نشطة غير محظورة.
class AdminAuthGate extends StatefulWidget {
  final Widget child;
  final ValueNotifier<int> refreshTick;

  const AdminAuthGate({
    super.key,
    required this.child,
    required this.refreshTick,
  });

  @override
  State<AdminAuthGate> createState() => _AdminAuthGateState();
}

class _AdminAuthGateState extends State<AdminAuthGate> {
  @override
  void initState() {
    super.initState();
    widget.refreshTick.addListener(_onTick);
  }

  @override
  void dispose() {
    widget.refreshTick.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (Rtdb.instance.hasActiveAdminSession) {
      return KeyedSubtree(
        key: ValueKey('admin-home-${Rtdb.instance.activeProfileId}'),
        child: widget.child,
      );
    }
    return AdminSignInScreen(
      onAuthenticated: () {
        widget.refreshTick.value++;
        if (mounted) setState(() {});
      },
      onProfileChanged: () {
        widget.refreshTick.value++;
        if (mounted) setState(() {});
      },
    );
  }
}

/// شاشة تسجيل دخول المالك مع اختيار/إضافة ملف قاعدة البيانات قبل المصادقة.
class AdminSignInScreen extends StatefulWidget {
  final VoidCallback onAuthenticated;
  final VoidCallback? onProfileChanged;

  const AdminSignInScreen({
    super.key,
    required this.onAuthenticated,
    this.onProfileChanged,
  });

  @override
  State<AdminSignInScreen> createState() => _AdminSignInScreenState();
}

class _AdminSignInScreenState extends State<AdminSignInScreen> {
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _deviceLabelCtrl = TextEditingController(text: 'هاتف المالك');
  final _tokenCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureToken = true;
  bool _rememberSession = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _syncEmailHint();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _deviceLabelCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  void _syncEmailHint() {
    final lastEmail = Rtdb.instance.activeProfile.lastEmail.trim();
    if (lastEmail.isNotEmpty && _emailCtrl.text.trim().isEmpty) {
      _emailCtrl.text = lastEmail;
    }
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Rtdb.instance.signInWithEmailPassword(
        email: _emailCtrl.text,
        password: _passwordCtrl.text,
        rememberSession: _rememberSession,
        deviceLabel: _deviceLabelCtrl.text,
      );
      _passwordCtrl.clear();
      if (!mounted) return;
      widget.onAuthenticated();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithToken() async {
    final raw = _tokenCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'أدخل رمز المشرف أولاً.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (raw.startsWith('AMf-')) {
        await Rtdb.instance.saveAdminRefreshToken(raw);
      } else {
        await Rtdb.instance.save(Rtdb.instance.activeProfile.databaseUrl, raw);
      }
      _tokenCtrl.clear();
      if (!mounted) return;
      widget.onAuthenticated();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDatabase() async {
    await showDatabaseProfilesDialog(
      context,
      onChanged: () {
        if (!mounted) return;
        setState(() {
          _error = null;
          _passwordCtrl.clear();
          _tokenCtrl.clear();
          _syncEmailHint();
        });
        widget.onProfileChanged?.call();
      },
    );
  }

  void _copyDeviceId() {
    final id = Rtdb.instance.adminDeviceId;
    if (id.isEmpty) return;
    Clipboard.setData(ClipboardData(text: id));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('تم نسخ معرّف الجهاز: $id'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final profile = Rtdb.instance.activeProfile;
    final envColor = databaseEnvironmentColor(profile.environment);
    final deviceId = Rtdb.instance.adminDeviceId;

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.admin_panel_settings_rounded,
                              color: Color(0xFF0284C7),
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'دخول المالك — إدارة المحاسب',
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'مصادقة آمنة مرتبطة بالقاعدة والجهاز المصرح به',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // بطاقة اختيار قاعدة البيانات المستهدفة (لا تمنح دخولاً وحدها)
                      InkWell(
                        onTap: _busy ? null : _pickDatabase,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: envColor.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: envColor.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                databaseEnvironmentIcon(profile.environment),
                                color: envColor,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            profile.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: envColor,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            profile.environment.labelAr,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      profile.hostLabel,
                                      textDirection: TextDirection.ltr,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.swap_horiz_rounded, size: 20),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'اختيار القاعدة يحدد الوجهة فقط ولا يمنح صلاحية الدخول دون حساب المالك.',
                        style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                      ),
                      const SizedBox(height: 14),

                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        textDirection: TextDirection.ltr,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'بريد المالك الإلكتروني',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        textDirection: TextDirection.ltr,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _busy ? null : _signIn(),
                        decoration: InputDecoration(
                          labelText: 'كلمة المرور',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword ? 'إظهار' : 'إخفاء',
                            onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword),
                            icon: Icon(_obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _deviceLabelCtrl,
                        decoration: const InputDecoration(
                          labelText: 'اسم هذا الجهاز (يظهر في قائمة الأجهزة المصرح بها)',
                          prefixIcon: Icon(Icons.smartphone_outlined),
                        ),
                      ),
                      const SizedBox(height: 6),
                      CheckboxListTile(
                        value: _rememberSession,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: _busy
                            ? null
                            : (v) => setState(() => _rememberSession = v ?? false),
                        title: const Text(
                          'تذكر الجلسة لهذه القاعدة على هذا الجهاز',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.error_outline,
                                  color: Color(0xFFDC2626), size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: const TextStyle(
                                    color: Color(0xFF991B1B),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _busy ? null : _signIn,
                        icon: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.login_rounded),
                        label: const Text(
                          'تسجيل الدخول الآمن',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () async {
                                final added = await showAddDatabaseProfileDialog(context);
                                if (added != null) {
                                  await Rtdb.instance.switchDatabaseProfile(added.id);
                                  if (!mounted) return;
                                  setState(() {
                                    _error = null;
                                    _passwordCtrl.clear();
                                    _tokenCtrl.clear();
                                  });
                                  widget.onProfileChanged?.call();
                                }
                              },
                        icon: const Icon(Icons.add_link_rounded, size: 18),
                        label: const Text('إضافة قاعدة بيانات أخرى لنفس التطبيق'),
                      ),
                      const Divider(height: 18),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        dense: true,
                        leading: const Icon(Icons.vpn_key_outlined, size: 18),
                        title: const Text(
                          'دخول طارئ برمز مشرف (AMf-)',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        children: [
                          const SizedBox(height: 6),
                          TextField(
                            controller: _tokenCtrl,
                            obscureText: _obscureToken,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: 'رمز المشرف (AMf- أو eyJ)',
                              prefixIcon: const Icon(Icons.key_outlined),
                              suffixIcon: IconButton(
                                onPressed: () => setState(
                                    () => _obscureToken = !_obscureToken),
                                icon: Icon(_obscureToken
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton(
                              onPressed: _busy ? null : _signInWithToken,
                              child: const Text('دخول بالرمز للقاعدة المحددة'),
                            ),
                          ),
                        ],
                      ),
                      if (deviceId.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                'معرّف هذا الجهاز: $deviceId',
                                textDirection: TextDirection.ltr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'نسخ معرّف الجهاز',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              onPressed: _copyDeviceId,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// شريط دائم أسفل الـ AppBar يوضح قاعدة البيانات النشطة وبيئتها ويتيح التبديل أو الخروج.
class ActiveDatabaseBanner extends StatelessWidget {
  final VoidCallback onChanged;

  const ActiveDatabaseBanner({super.key, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final profile = Rtdb.instance.activeProfile;
    final color = databaseEnvironmentColor(profile.environment);
    final email = Rtdb.instance.currentOwnerEmail;
    return Material(
      color: color.withValues(alpha: 0.08),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: color.withValues(alpha: 0.3)),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                profile.environment.labelAr,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                email.isNotEmpty
                    ? '${profile.name} • $email'
                    : '${profile.name} (${profile.hostLabel})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
              onPressed: () async {
                await showDatabaseProfilesDialog(context, onChanged: onChanged);
              },
              icon: Icon(Icons.swap_horiz_rounded, size: 16, color: color),
              label: Text(
                'تبديل',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
            IconButton(
              tooltip: 'تسجيل الخروج من هذه القاعدة',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.logout_rounded,
                  size: 18, color: Color(0xFFDC2626)),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('تسجيل الخروج'),
                    content: Text(
                      'سيتم مسح جلسة «${profile.name}» والكاش المحلي بالكامل، '
                      'مع الإبقاء على معرّف هذا الجهاز ثابتاً.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('إلغاء'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626)),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('خروج'),
                      ),
                    ],
                  ),
                );
                if (ok == true) {
                  await Rtdb.instance.signOutAdmin();
                  onChanged();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// نافذة إدارة والتبديل بين ملفات قواعد البيانات المحفوظة بعزل كامل.
Future<void> showDatabaseProfilesDialog(
  BuildContext context, {
  VoidCallback? onChanged,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDState) {
        final profiles = Rtdb.instance.databaseProfiles.isNotEmpty
            ? Rtdb.instance.databaseProfiles
            : <DatabaseProfile>[
                DatabaseProfile.officialProfile(defaultUrl: kOfficialRtdbUrl),
              ];
        final activeId = Rtdb.instance.activeProfileId;

        return AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
          contentPadding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          title: const Row(
            children: [
              Icon(Icons.dns_rounded, color: Color(0xFF0284C7), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ملفات قواعد البيانات',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'كل قاعدة بيانات معزولة بجلسة وكاش مستقلين تماماً. '
                  'لا يتم مشاركة توكن قاعدة مع أخرى.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: profiles.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final p = profiles[idx];
                      final isActive = p.id == activeId;
                      final color = databaseEnvironmentColor(p.environment);
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: isActive
                            ? null
                            : () async {
                                final ok = await showDialog<bool>(
                                  context: ctx,
                                  builder: (c2) => AlertDialog(
                                    title: Text('التبديل إلى «${p.name}»'),
                                    content: const Text(
                                      'سيتم إغلاق الجلسة الحالية في الذاكرة ومسح الكاش المؤقت '
                                      'قبل الانتقال إلى القاعدة الجديدة (ومصادقة مستقلة لها). هل تريد المتابعة؟',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(c2, false),
                                        child: const Text('إلغاء'),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(c2, true),
                                        child: const Text('تبديل آمن'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok != true) return;
                                await Rtdb.instance.switchDatabaseProfile(p.id);
                                onChanged?.call();
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isActive
                                ? color.withValues(alpha: 0.09)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isActive ? color : const Color(0xFFE2E8F0),
                              width: isActive ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(databaseEnvironmentIcon(p.environment),
                                  color: color, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            p.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: color,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            p.environment.labelAr,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      p.hostLabel,
                                      textDirection: TextDirection.ltr,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isActive)
                                Icon(Icons.check_circle_rounded,
                                    color: color, size: 20),
                              if (!p.isBuiltIn)
                                IconButton(
                                  tooltip: 'حذف ملف القاعدة',
                                  icon: const Icon(Icons.delete_outline,
                                      color: Color(0xFFDC2626), size: 19),
                                  onPressed: () async {
                                    final del = await showDialog<bool>(
                                      context: ctx,
                                      builder: (c2) => AlertDialog(
                                        title: const Text('حذف قاعدة البيانات'),
                                        content: Text(
                                          'سيتم حذف «${p.name}» من القائمة المحلية ومسح جلستها المحفوظة فقط '
                                          '(لن تُحذف أي بيانات من السحابة).',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(c2, false),
                                            child: const Text('إلغاء'),
                                          ),
                                          FilledButton(
                                            style: FilledButton.styleFrom(
                                                backgroundColor: const Color(0xFFDC2626)),
                                            onPressed: () => Navigator.pop(c2, true),
                                            child: const Text('حذف'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (del != true) return;
                                    await Rtdb.instance.removeDatabaseProfile(p.id);
                                    onChanged?.call();
                                    if (ctx.mounted) setDState(() {});
                                  },
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                final created = await showAddDatabaseProfileDialog(ctx);
                if (created != null && ctx.mounted) {
                  setDState(() {});
                }
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('إضافة قاعدة'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        );
      },
    ),
  );
}

/// نافذة إضافة قاعدة بيانات جديدة مع تحقق صارم من رابط HTTPS وامتداد Firebase RTDB.
Future<DatabaseProfile?> showAddDatabaseProfileDialog(BuildContext context) async {
  final nameCtrl = TextEditingController();
  final urlCtrl = TextEditingController();
  final apiKeyCtrl = TextEditingController();
  DatabaseEnvironment env = DatabaseEnvironment.custom;
  bool obscureKey = true;
  bool saving = false;
  String? error;

  final result = await showDialog<DatabaseProfile>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDState) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.add_link_rounded, color: Color(0xFF0284C7)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'إضافة قاعدة بيانات جديدة',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم القاعدة (مثال: نسخة التجربة / عميل ب)',
                    prefixIcon: Icon(Icons.label_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رابط Firebase RTDB (HTTPS فقط)',
                    hintText: 'https://project-id-default-rtdb.firebasedatabase.app',
                    prefixIcon: Icon(Icons.cloud_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'نوع البيئة:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: DatabaseEnvironment.values.map((e) {
                    final selected = env == e;
                    final color = databaseEnvironmentColor(e);
                    return ChoiceChip(
                      selected: selected,
                      label: Text(e.labelAr),
                      selectedColor: color.withValues(alpha: 0.18),
                      onSelected: (_) => setDState(() => env = e),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: apiKeyCtrl,
                  textDirection: TextDirection.ltr,
                  obscureText: obscureKey,
                  decoration: InputDecoration(
                    labelText: 'مفتاح Firebase Web API Key (اختياري لمشروع منفصل)',
                    helperText: 'اتركه فارغاً فقط إذا كانت القاعدة داخل نفس مشروع Firebase.',
                    helperMaxLines: 2,
                    prefixIcon: const Icon(Icons.key_outlined),
                    suffixIcon: IconButton(
                      onPressed: () => setDState(() => obscureKey = !obscureKey),
                      icon: Icon(obscureKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                    ),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: const TextStyle(
                      color: Color(0xFFDC2626),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    setDState(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      final created = await Rtdb.instance.addDatabaseProfile(
                        name: nameCtrl.text,
                        rawUrl: urlCtrl.text,
                        environment: env,
                        firebaseApiKey: apiKeyCtrl.text,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, created);
                    } catch (e) {
                      if (!ctx.mounted) return;
                      setDState(() {
                        saving = false;
                        error = e
                            .toString()
                            .replaceFirst('FormatException: ', '')
                            .replaceFirst('Exception: ', '');
                      });
                    }
                  },
            child: const Text('تحقق وإضافة'),
          ),
        ],
      ),
    ),
  );

  nameCtrl.dispose();
  urlCtrl.dispose();
  apiKeyCtrl.dispose();
  return result;
}

/// نافذة إدارة أجهزة الإدارة المصرح بها (`system/admin_devices`).
Future<void> showAdminDevicesDialog(BuildContext context) async {
  Future<List<AdminDeviceRecord>> future = Rtdb.instance.fetchAdminDevices();
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDState) {
        final selfId = Rtdb.instance.adminDeviceId;
        void reload() => setDState(() => future = Rtdb.instance.fetchAdminDevices());

        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.devices_rounded, color: Color(0xFF0284C7)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'أجهزة الإدارة المصرح بها',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
              IconButton(
                tooltip: 'تحديث القائمة',
                onPressed: reload,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (selfId.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F9FF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBAE6FD)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.smartphone_rounded,
                            size: 16, color: Color(0xFF0369A1)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'جهازك الحالي: $selfId',
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0C4A6E),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'نسخ معرّف الجهاز',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: selfId));
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text('تم نسخ معرّف الجهاز ✓'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                Flexible(
                  child: FutureBuilder<List<AdminDeviceRecord>>(
                    future: future,
                    builder: (_, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snap.hasError) {
                        return Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            'تعذّر تحميل الأجهزة: ${snap.error}',
                            style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12),
                          ),
                        );
                      }
                      final list = snap.data ?? const <AdminDeviceRecord>[];
                      if (list.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(18),
                          child: Text(
                            'لا توجد أجهزة مسجلة بعد على هذه القاعدة. '
                            'سيُسجّل جهازك تلقائياً عند أول تسجيل دخول بالبريد.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        );
                      }
                      return ListView.separated(
                        shrinkWrap: true,
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final d = list[idx];
                          final isSelf = d.deviceId == selfId;
                          final badgeColor = d.isApproved
                              ? const Color(0xFF16A34A)
                              : (d.isBlocked
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFFD97706));
                          final badgeLabel = d.isApproved
                              ? 'معتمد'
                              : (d.isBlocked ? 'محظور' : 'بانتظار الموافقة');
                          return Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelf
                                    ? const Color(0xFF0284C7)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${d.label.isNotEmpty ? d.label : 'جهاز إدارة'}${isSelf ? ' (هذا الجهاز)' : ''}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: badgeColor,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        badgeLabel,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${d.deviceId} • ${d.ownerEmail.isNotEmpty ? d.ownerEmail : '—'}',
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(
                                      fontSize: 10.5, color: Color(0xFF475569)),
                                ),
                                Text(
                                  'آخر نشاط: ${_fmtDeviceTime(d.lastSeenAtMs)}',
                                  style: const TextStyle(
                                      fontSize: 10.5, color: Color(0xFF64748B)),
                                ),
                                if (!isSelf) ...[
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      if (!d.isApproved)
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                              visualDensity: VisualDensity.compact),
                                          onPressed: () async {
                                            await Rtdb.instance
                                                .updateAdminDeviceStatus(
                                                    d.deviceId, 'approved');
                                            if (ctx.mounted) reload();
                                          },
                                          icon: const Icon(Icons.check_circle_outline,
                                              size: 16, color: Color(0xFF16A34A)),
                                          label: const Text('اعتماد'),
                                        ),
                                      if (!d.isBlocked)
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                              visualDensity: VisualDensity.compact),
                                          onPressed: () async {
                                            await Rtdb.instance
                                                .updateAdminDeviceStatus(
                                                    d.deviceId, 'blocked');
                                            if (ctx.mounted) reload();
                                          },
                                          icon: const Icon(Icons.block_rounded,
                                              size: 16, color: Color(0xFFDC2626)),
                                          label: const Text('حظر'),
                                        ),
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                            visualDensity: VisualDensity.compact),
                                        onPressed: () async {
                                          await Rtdb.instance
                                              .removeAdminDevice(d.deviceId);
                                          if (ctx.mounted) reload();
                                        },
                                        icon: const Icon(Icons.delete_outline,
                                            size: 16, color: Color(0xFF64748B)),
                                        label: const Text('إزالة'),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ],
        );
      },
    ),
  );
}
