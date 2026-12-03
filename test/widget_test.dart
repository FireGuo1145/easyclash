import 'package:easyclash/controllers/vpn_controller.dart';
import 'package:easyclash/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel('com.easyclash/vpn');
  const eventChannel = MethodChannel('com.easyclash/vpn_events');

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (call) async {
      if (call.method == 'getStatus') {
        return <String, dynamic>{
          'state': 'disconnected',
          'clientIp': '',
          'server': '',
          'profileName': '',
          'connectedAtMs': 0,
          'error': '',
          'logs': <String>[],
        };
      }
      return true;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventChannel, (call) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventChannel, null);
  });

  testWidgets('renders empty state and navigation tabs', (tester) async {
    final controller = VpnController();
    await controller.initialize();

    await tester.pumpWidget(EasyClashApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('EasyClash'), findsOneWidget);
    expect(find.text('尚未配置 EasyConnect 服务器'), findsOneWidget);
    expect(find.text('连接'), findsOneWidget);
    expect(find.text('配置'), findsOneWidget);
    expect(find.text('日志'), findsOneWidget);

    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();
    expect(find.text('暂无服务器配置'), findsOneWidget);

    await tester.tap(find.text('日志'));
    await tester.pumpAndSettle();
    expect(find.textContaining('暂无运行日志'), findsOneWidget);

    controller.dispose();
  });
}
