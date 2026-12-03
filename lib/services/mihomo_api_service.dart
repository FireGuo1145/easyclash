import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/clash_settings.dart';

class ProxyNodeInfo {
  const ProxyNodeInfo({
    required this.name,
    required this.type,
    this.delayMs,
  });

  final String name;
  final String type;
  final int? delayMs;
}

class ProxyGroupInfo {
  const ProxyGroupInfo({
    required this.name,
    required this.type,
    required this.now,
    required this.nodes,
  });

  final String name;
  final String type;
  final String now;
  final List<ProxyNodeInfo> nodes;

  bool get isSelectable => type == 'Selector';
}

class MihomoApiService {
  MihomoApiService({http.Client? client}) : _client = client ?? http.Client();

  static const String baseUrl = 'http://127.0.0.1:9090';
  final http.Client _client;

  Future<List<ProxyGroupInfo>> fetchProxyGroups() async {
    final resp = await _client
        .get(Uri.parse('$baseUrl/proxies'))
        .timeout(const Duration(seconds: 4));
    if (resp.statusCode != 200) {
      throw Exception('获取代理组失败 (${resp.statusCode})');
    }

    final decoded = jsonDecode(resp.body);
    if (decoded is! Map || decoded['proxies'] is! Map) {
      return const <ProxyGroupInfo>[];
    }
    final proxiesMap = Map<String, dynamic>.from(decoded['proxies'] as Map);

    const groupTypes = <String>{
      'Selector',
      'URLTest',
      'Fallback',
      'LoadBalance',
    };

    final groups = <ProxyGroupInfo>[];
    for (final entry in proxiesMap.entries) {
      final value = entry.value;
      if (value is! Map) continue;
      final type = (value['type'] as String?) ?? '';
      if (!groupTypes.contains(type)) continue;

      final allRaw = value['all'];
      final allNames = allRaw is List
          ? allRaw.map((dynamic e) => e.toString()).toList(growable: false)
          : const <String>[];
      final now = (value['now'] as String?) ?? '';

      final nodes = allNames.map((nodeName) {
        final rawNode = proxiesMap[nodeName];
        String nodeType = '';
        int? delay;
        if (rawNode is Map) {
          nodeType = (rawNode['type'] as String?) ?? '';
          final history = rawNode['history'];
          if (history is List && history.isNotEmpty && history.last is Map) {
            final lastDelay = (history.last as Map)['delay'];
            if (lastDelay is num && lastDelay > 0) {
              delay = lastDelay.toInt();
            }
          }
        }
        return ProxyNodeInfo(name: nodeName, type: nodeType, delayMs: delay);
      }).toList(growable: false);

      groups.add(ProxyGroupInfo(
        name: entry.key,
        type: type,
        now: now,
        nodes: nodes,
      ));
    }

    groups.sort((a, b) {
      if (a.name == 'GLOBAL') return 1;
      if (b.name == 'GLOBAL') return -1;
      return 0;
    });
    return groups;
  }

  Future<void> selectProxy(String groupName, String proxyName) async {
    final uri = Uri.parse('$baseUrl/proxies/${Uri.encodeComponent(groupName)}');
    final resp = await _client
        .put(
          uri,
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(<String, String>{'name': proxyName}),
        )
        .timeout(const Duration(seconds: 4));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('切换节点失败 (${resp.statusCode})');
    }
  }

  Future<Map<String, int>> testGroupDelay(String groupName) async {
    final uri = Uri.parse(
      '$baseUrl/group/${Uri.encodeComponent(groupName)}/delay'
      '?url=${Uri.encodeQueryComponent('http://www.gstatic.com/generate_204')}&timeout=5000',
    );
    final resp = await _client.get(uri).timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) {
      return const <String, int>{};
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map) return const <String, int>{};
    final result = <String, int>{};
    for (final entry in decoded.entries) {
      if (entry.value is num) {
        result[entry.key.toString()] = (entry.value as num).toInt();
      }
    }
    return result;
  }

  Future<void> patchMode(ClashRunMode mode) async {
    final resp = await _client
        .patch(
          Uri.parse('$baseUrl/configs'),
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(<String, String>{'mode': mode.wireValue}),
        )
        .timeout(const Duration(seconds: 4));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('切换运行模式失败 (${resp.statusCode})');
    }
  }
}
