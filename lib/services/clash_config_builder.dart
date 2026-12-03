import '../models/clash_settings.dart';
import '../models/routing_config.dart';
import '../models/vpn_mode.dart';

class ClashConfigBuilder {
  static const String autoRulesPlaceholder = '#__AUTO_EASYCONNECT_RULES__';
  static const String easyConnectProxyName = 'EASYCONNECT';

  /// Merges the user's Clash YAML with EasyClash runtime ports/DNS/settings and,
  /// when [mode] is [VpnMode.dual], injects the `EASYCONNECT` SOCKS5 outbound
  /// and secondary routing rules.
  static String buildRuntimeConfig({
    required String rawYaml,
    required VpnMode mode,
    required RoutingConfig routing,
    ClashSettings settings = const ClashSettings(),
  }) {
    final normalizedLines = rawYaml
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');

    final cleaned = _stripTopLevelKeys(normalizedLines, const <String>{
      'port',
      'socks-port',
      'mixed-port',
      'redir-port',
      'tproxy-port',
      'allow-lan',
      'bind-address',
      'mode',
      'ipv6',
      'log-level',
      'external-controller',
      'secret',
      'external-ui',
      'geo-auto-update',
      'geodata-mode',
      'tun',
      'dns',
    });

    final runtimeHeader = <String>[
      'mixed-port: ${settings.mixedPort}',
      'allow-lan: ${settings.allowLan}',
      'bind-address: ${settings.allowLan ? '*' : '127.0.0.1'}',
      'mode: ${settings.runMode.wireValue}',
      'ipv6: ${settings.ipv6}',
      'log-level: ${settings.logLevel}',
      'geo-auto-update: false',
      'geodata-mode: false',
      'external-controller: 127.0.0.1:9090',
      'dns:',
      '  enable: true',
      '  listen: 127.0.0.1:1053',
      '  ipv6: ${settings.ipv6}',
      '  enhanced-mode: fake-ip',
      '  fake-ip-range: 198.18.0.1/16',
      '  nameserver:',
      '    - 223.5.5.5',
      '    - 119.29.29.29',
    ];

    var lines = <String>[...runtimeHeader, ...cleaned];

    if (mode == VpnMode.dual) {
      lines = _injectEasyConnectProxy(lines);
      lines = _injectSecondaryRules(lines, routing);
    }

    return '${lines.join('\n').trimRight()}\n';
  }

  static List<String> _stripTopLevelKeys(
    List<String> lines,
    Set<String> keysToRemove,
  ) {
    final result = <String>[];
    var skippingBlock = false;

    for (final line in lines) {
      final isTopLevel = line.isNotEmpty &&
          !line.startsWith(' ') &&
          !line.startsWith('\t') &&
          !line.startsWith('#');

      if (isTopLevel) {
        final colonIdx = line.indexOf(':');
        final key = colonIdx > 0 ? line.substring(0, colonIdx).trim() : '';
        skippingBlock = keysToRemove.contains(key);
        if (skippingBlock) {
          continue;
        }
      } else if (skippingBlock) {
        continue;
      }

      result.add(line);
    }
    return result;
  }

  static List<String> _injectEasyConnectProxy(List<String> lines) {
    const proxyLine =
        '  - { name: $easyConnectProxyName, type: socks5, server: 127.0.0.1, port: 1080, udp: true }';

    final out = <String>[];
    var inserted = false;
    var inProxies = false;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();
      final isTopLevel = line.isNotEmpty &&
          !line.startsWith(' ') &&
          !line.startsWith('\t') &&
          !line.startsWith('#');

      if (isTopLevel) {
        if (inProxies && !inserted) {
          out.add(proxyLine);
          inserted = true;
        }
        inProxies = trimmed == 'proxies:' || trimmed.startsWith('proxies:');
        if (inProxies && trimmed == 'proxies: []') {
          out.add('proxies:');
          out.add(proxyLine);
          inserted = true;
          continue;
        }
      }

      out.add(line);
    }

    if (inProxies && !inserted) {
      out.add(proxyLine);
      inserted = true;
    }

    if (!inserted) {
      out.add('proxies:');
      out.add(proxyLine);
    }
    return out;
  }

  static List<String> _injectSecondaryRules(
    List<String> lines,
    RoutingConfig routing,
  ) {
    final injected = <String>[];
    for (final rawRule in routing.customRules) {
      final trimmed = rawRule.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final normalized =
          trimmed.startsWith('- ') ? trimmed.substring(2).trim() : trimmed;
      if (normalized.isNotEmpty) {
        injected.add('  - $normalized');
      }
    }
    if (routing.autoEasyConnectRules) {
      injected.add(autoRulesPlaceholder);
    }
    if (injected.isEmpty) {
      return lines;
    }

    var rulesStart = -1;
    var rulesEnd = lines.length;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final isTopLevel = line.isNotEmpty &&
          !line.startsWith(' ') &&
          !line.startsWith('\t') &&
          !line.startsWith('#');
      if (isTopLevel) {
        final key = line.split(':').first.trim();
        if (key == 'rules') {
          rulesStart = i;
        } else if (rulesStart >= 0) {
          rulesEnd = i;
          break;
        }
      }
    }

    if (rulesStart < 0) {
      return <String>[
        ...lines,
        'rules:',
        ...injected,
        '  - MATCH,DIRECT',
      ];
    }

    var insertIndex = rulesStart + 1;
    if (!routing.easyConnectFirst) {
      var foundDirectOrMatch = -1;
      for (var i = rulesStart + 1; i < rulesEnd; i++) {
        final trimmed = lines[i].trim();
        if (!trimmed.startsWith('-')) continue;
        final ruleBody = trimmed.substring(1).trim();
        if (_targetsDirectOrMatch(ruleBody)) {
          foundDirectOrMatch = i;
          break;
        }
      }
      insertIndex = foundDirectOrMatch >= 0 ? foundDirectOrMatch : rulesEnd;
    }

    final result = List<String>.from(lines);
    result.insertAll(insertIndex, injected);
    return result;
  }

  static bool _targetsDirectOrMatch(String ruleBody) {
    final parts = ruleBody.split(',').map((p) => p.trim()).toList();
    if (parts.isEmpty) return false;
    if (parts.first.toUpperCase() == 'MATCH') {
      return true;
    }
    for (var i = parts.length - 1; i >= 0; i--) {
      final token = parts[i].toUpperCase();
      if (token == 'NO-RESOLVE' || token == 'SRC') continue;
      return token == 'DIRECT';
    }
    return false;
  }
}
