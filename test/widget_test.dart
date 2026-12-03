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

  testWidgets('renders pipeline UI, proxy tab, type chooser sheet, and logs',
      (tester) async {
    final controller = VpnController();
    await controller.initialize();

    await tester.pumpWidget(EasyClashApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('EasyClash'), findsOneWidget);
    expect(find.text('当前分流链路（从上到下）'), findsOneWidget);
    expect(find.text('尚未启用任何配置'), findsOneWidget);

    await tester.tap(find.text('代理'));
    await tester.pumpAndSettle();
    expect(find.text('Clash 运行模式'), findsOneWidget);
    expect(find.text('规则'), findsOneWidget);
    expect(find.text('全局'), findsOneWidget);
    expect(find.text('直连'), findsOneWidget);

    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();
    expect(find.text('叠加分流说明与自定义规则'), findsOneWidget);
    expect(find.text('暂无任何配置'), findsOneWidget);

    await tester.tap(find.text('添加配置').last);
    await tester.pumpAndSettle();
    expect(find.text('选择要添加的配置种类'), findsOneWidget);
    expect(find.text('Clash Meta 配置'), findsOneWidget);
    expect(find.text('EasyConnect 服务器'), findsOneWidget);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('日志'));
    await tester.pumpAndSettle();
    expect(find.textContaining('暂无运行日志'), findsOneWidget);

    controller.dispose();
  });
}
