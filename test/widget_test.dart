import 'package:flutter_test/flutter_test.dart';
import 'package:mozbridge_vpn/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('MozBridgeApp renders navigation tabs and dashboard', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MozBridgeApp());
    await tester.pump();

    expect(find.text('MozBridge VPN'), findsOneWidget);
    expect(find.text('اتصال'), findsOneWidget);
    expect(find.text('سرورها'), findsOneWidget);
    expect(find.text('Mozilla VPN'), findsOneWidget);
    expect(find.text('تنظیمات'), findsOneWidget);
  });
}
