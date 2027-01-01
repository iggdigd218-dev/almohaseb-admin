import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:license_admin/main.dart';
import 'package:license_admin/rtdb.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'SystemControlScreen renders compact icon grid without duplicate AI form',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    await Rtdb.instance.load();

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SystemControlScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('الإعدادات والاتصال'), findsOneWidget);
    expect(find.text('المساحات والتنبيهات'), findsOneWidget);
    expect(find.text('حماية النظام والبيانات'), findsOneWidget);

    expect(find.text('الذكاء الاصطناعي'), findsOneWidget);
    expect(find.text('قاعدة البيانات'), findsOneWidget);
    expect(find.text('إدارة المساحات'), findsOneWidget);
    expect(find.text('تنبيه جماعي شامل'), findsOneWidget);
    expect(find.text('إشعارات مجدولة'), findsOneWidget);
    expect(find.text('وضع الصيانة'), findsOneWidget);
    expect(find.text('التحديث الإجباري'), findsOneWidget);
    expect(find.text('بقاء الرسائل والتنظيف'), findsOneWidget);

    // Duplicate inline AI form must NOT appear directly inside SystemControlScreen
    expect(find.text('رابط الخدمة (Base URL / Endpoint)'), findsNothing);
    expect(find.text('حفظ إعدادات الذكاء الاصطناعي'), findsNothing);

    // Tapping AI tile opens unified Settings Hub directly on AI section
    await tester.ensureVisible(find.text('الذكاء الاصطناعي'));
    await tester.tap(find.text('الذكاء الاصطناعي'));
    await tester.pumpAndSettle();

    expect(find.text('إعدادات النظام الموحدة'), findsOneWidget);
    expect(find.text('رابط الخدمة (Base URL / Endpoint)'), findsOneWidget);
    expect(find.text('مفتاح الواجهة (API Key)'), findsOneWidget);
    expect(find.text('اسم النموذج (Model ID)'), findsOneWidget);
    expect(find.text('موجه النظام (System Prompt)'), findsOneWidget);

    // Switching to Database tab shows DB fields without scrolling through AI fields
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('قاعدة البيانات'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('رابط Firebase RTDB'), findsOneWidget);
    expect(find.text('رابط الخدمة (Base URL / Endpoint)'), findsNothing);
  });

  testWidgets('HomeScreen AppBar uses clean Material icons without raw bell emoji',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Rtdb.instance.load();

    await tester.pumpWidget(
      const MaterialApp(
        home: HomeScreen(),
      ),
    );
    await tester.pump();

    expect(find.text('🔔'), findsNothing);
    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
    expect(find.byIcon(Icons.storefront_rounded), findsWidgets);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
  });
}
