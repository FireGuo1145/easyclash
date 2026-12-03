import 'package:easyclash/models/vpn_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VpnProfile', () {
    test('normalizedServer strips scheme, path and appends default port', () {
      const profile = VpnProfile(
        id: '1',
        name: 'Test',
        server: 'https://vpn.example.com/por/login.csp',
        port: 443,
        username: 'alice',
        password: 'secret',
      );
      expect(profile.normalizedServer, 'vpn.example.com:443');
    });

    test('normalizedServer preserves explicit port in server string', () {
      const profile = VpnProfile(
        id: '2',
        name: '',
        server: 'http://10.0.0.1:8443/',
        port: 443,
        username: 'bob',
        password: 'pw',
      );
      expect(profile.normalizedServer, '10.0.0.1:8443');
      expect(profile.displayName, '10.0.0.1:8443');
    });

    test('JSON roundtrip preserves fields', () {
      const original = VpnProfile(
        id: 'abc',
        name: 'Office',
        server: 'vpn.corp.local',
        port: 8443,
        username: 'u1',
        password: 'p1',
        dnsServers: '1.1.1.1, 8.8.8.8',
        debugMode: true,
      );
      final restored = VpnProfile.fromJson(original.toJson());
      expect(restored.id, original.id);
      expect(restored.name, original.name);
      expect(restored.server, original.server);
      expect(restored.port, original.port);
      expect(restored.username, original.username);
      expect(restored.password, original.password);
      expect(restored.dnsServers, original.dnsServers);
      expect(restored.debugMode, original.debugMode);
    });
  });
}
