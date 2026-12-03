import 'package:http/http.dart' as http;

class ClashSubscriptionResult {
  const ClashSubscriptionResult({
    required this.yaml,
    required this.userInfo,
    this.suggestedName,
  });

  final String yaml;
  final String userInfo;
  final String? suggestedName;
}

class ClashSubscriptionService {
  ClashSubscriptionService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  Future<ClashSubscriptionResult> fetchSubscription(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('订阅链接格式无效，需要 http:// 或 https:// 开头');
    }

    final response = await _client.get(
      uri,
      headers: const <String, String>{
        'User-Agent': 'clash-verge/v2.0.0',
        'Accept': '*/*',
      },
    ).timeout(const Duration(seconds: 25));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('订阅拉取失败 (HTTP ${response.statusCode})');
    }

    final body = response.body.trim();
    if (body.isEmpty) {
      throw Exception('订阅返回内容为空');
    }

    final hasClashShape = body.contains('proxies:') ||
        body.contains('proxy-groups:') ||
        body.contains('rules:');
    if (!hasClashShape) {
      throw Exception('订阅内容似乎不是有效的 Clash YAML 配置');
    }

    final rawUserInfo = response.headers['subscription-userinfo'] ?? '';
    final formattedInfo = formatUserInfo(rawUserInfo);
    final suggestedName = _parseContentDispositionName(
      response.headers['content-disposition'],
    );

    return ClashSubscriptionResult(
      yaml: response.body,
      userInfo: formattedInfo,
      suggestedName: suggestedName,
    );
  }

  static String formatUserInfo(String header) {
    if (header.trim().isEmpty) return '';
    final map = <String, int>{};
    for (final part in header.split(';')) {
      final kv = part.trim().split('=');
      if (kv.length == 2) {
        final v = int.tryParse(kv[1].trim());
        if (v != null) {
          map[kv[0].trim().toLowerCase()] = v;
        }
      }
    }
    final upload = map['upload'] ?? 0;
    final download = map['download'] ?? 0;
    final total = map['total'] ?? 0;
    final expire = map['expire'] ?? 0;

    final parts = <String>[];
    if (total > 0) {
      parts.add('已用 ${_formatBytes(upload + download)} / ${_formatBytes(total)}');
    }
    if (expire > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch(expire * 1000);
      final date =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      parts.add('到期 $date');
    }
    return parts.join(' • ');
  }

  static String _formatBytes(int bytes) {
    const gb = 1024 * 1024 * 1024;
    const mb = 1024 * 1024;
    if (bytes >= gb) {
      return '${(bytes / gb).toStringAsFixed(2)} GB';
    }
    return '${(bytes / mb).toStringAsFixed(1)} MB';
  }

  static String? _parseContentDispositionName(String? header) {
    if (header == null || header.isEmpty) return null;
    final match = RegExp(r'filename\*?=(?:UTF-8\x27\x27)?\"?([^\";\n]+)\"?',
            caseSensitive: false)
        .firstMatch(header);
    if (match == null) return null;
    final raw = match.group(1)?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      return Uri.decodeComponent(raw).replaceAll(RegExp(r'\.(yaml|yml)$'), '');
    } catch (_) {
      return raw.replaceAll(RegExp(r'\.(yaml|yml)$'), '');
    }
  }
}
