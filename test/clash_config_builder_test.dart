import 'package:easyclash/models/clash_settings.dart';
import 'package:easyclash/models/routing_config.dart';
import 'package:easyclash/models/vpn_mode.dart';
import 'package:easyclash/services/clash_config_builder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sampleYaml = '''
port: 7890
allow-lan: true
mode: global
ipv6: true
proxies:
  - { name: ProxyA, type: ss, server: 1.2.3.4, port: 443, cipher: aes-128-gcm, password: pass }
proxy-groups:
  - name: PROXY
    type: select
    proxies:
      - ProxyA
rules:
  - DOMAIN-SUFFIX,google.com,PROXY
  - GEOIP,CN,DIRECT
  - MATCH,PROXY
''';

  group('ClashConfigBuilder', () {
    test('dual mode injects EASYCONNECT proxy, Clash settings, and secondary rules before first DIRECT', () {
      final result = ClashConfigBuilder.buildRuntimeConfig(
        rawYaml: sampleYaml,
        mode: VpnMode.dual,
        routing: const RoutingConfig(
          autoEasyConnectRules: true,
          easyConnectFirst: false,
          customRules: <String>['DOMAIN-SUFFIX,cqupt.edu.cn,EASYCONNECT'],
        ),
        settings: const ClashSettings(
          runMode: ClashRunMode.rule,
          mixedPort: 7891,
          allowLan: true,
          ipv6: false,
          logLevel: 'debug',
        ),
      );

      expect(result, contains('mixed-port: 7891'));
      expect(result, contains('allow-lan: true'));
      expect(result, contains('mode: rule'));
      expect(result, contains('ipv6: false'));
      expect(result, contains('log-level: debug'));
      expect(result, contains('geo-auto-update: false'));
      expect(result, contains('listen: 127.0.0.1:1053'));
      expect(
        result,
        contains('{ name: EASYCONNECT, type: socks5, server: 127.0.0.1, port: 1080, udp: true }'),
      );

      final googleIdx = result.indexOf('- DOMAIN-SUFFIX,google.com,PROXY');
      final customIdx = result.indexOf('- DOMAIN-SUFFIX,cqupt.edu.cn,EASYCONNECT');
      final placeholderIdx = result.indexOf(ClashConfigBuilder.autoRulesPlaceholder);
      final cnDirectIdx = result.indexOf('- GEOIP,CN,DIRECT');

      expect(googleIdx, greaterThan(-1));
      expect(customIdx, greaterThan(googleIdx));
      expect(placeholderIdx, greaterThan(customIdx));
      expect(cnDirectIdx, greaterThan(placeholderIdx));
    });

    test('dual mode puts EasyConnect rules at top when easyConnectFirst is true', () {
      final result = ClashConfigBuilder.buildRuntimeConfig(
        rawYaml: sampleYaml,
        mode: VpnMode.dual,
        routing: const RoutingConfig(
          autoEasyConnectRules: false,
          easyConnectFirst: true,
          customRules: <String>['IP-CIDR,10.0.0.0/8,EASYCONNECT,no-resolve'],
        ),
      );

      final customIdx = result.indexOf('- IP-CIDR,10.0.0.0/8,EASYCONNECT,no-resolve');
      final googleIdx = result.indexOf('- DOMAIN-SUFFIX,google.com,PROXY');

      expect(customIdx, greaterThan(-1));
      expect(googleIdx, greaterThan(customIdx));
      expect(result, isNot(contains(ClashConfigBuilder.autoRulesPlaceholder)));
    });

    test('clash-only mode respects global/direct runMode without EASYCONNECT outbound', () {
      final result = ClashConfigBuilder.buildRuntimeConfig(
        rawYaml: sampleYaml,
        mode: VpnMode.clash,
        routing: const RoutingConfig(),
        settings: const ClashSettings(runMode: ClashRunMode.global),
      );

      expect(result, contains('mode: global'));
      expect(result, isNot(contains('EASYCONNECT')));
      expect(result, isNot(contains(ClashConfigBuilder.autoRulesPlaceholder)));
    });
  });
}
