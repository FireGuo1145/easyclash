/// Saved EasyConnect server profile.
class VpnProfile {
  const VpnProfile({
    required this.id,
    required this.name,
    required this.server,
    this.port = 443,
    required this.username,
    required this.password,
    this.dnsServers = defaultDnsServers,
    this.debugMode = false,
  });

  static const String defaultDnsServers = '223.5.5.5, 114.114.114.114';

  final String id;
  final String name;
  final String server;
  final int port;
  final String username;
  final String password;
  final String dnsServers;
  final bool debugMode;

  /// Returns `host:port` without protocol scheme or trailing path, as expected
  /// by `zju-connect`.
  String get normalizedServer {
    var cleaned = server.trim();
    cleaned = cleaned.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    final slashIndex = cleaned.indexOf('/');
    if (slashIndex >= 0) {
      cleaned = cleaned.substring(0, slashIndex);
    }
    cleaned = cleaned.trim();
    if (cleaned.isEmpty) return '';

    final parsed = splitHostPort(cleaned);
    if (parsed.port != null) {
      return '${parsed.host}:${parsed.port}';
    }
    return '${parsed.host}:$port';
  }

  String get displayName => name.trim().isNotEmpty ? name.trim() : normalizedServer;

  static ({String host, int? port}) splitHostPort(String input) {
    final trimmed = input.trim();
    if (trimmed.startsWith('[')) {
      final closeBracket = trimmed.indexOf(']');
      if (closeBracket > 0) {
        final hostPart = trimmed.substring(0, closeBracket + 1);
        final rest = trimmed.substring(closeBracket + 1);
        if (rest.startsWith(':')) {
          final parsedPort = int.tryParse(rest.substring(1));
          if (parsedPort != null && parsedPort >= 1 && parsedPort <= 65535) {
            return (host: hostPart, port: parsedPort);
          }
        }
        return (host: hostPart, port: null);
      }
    }

    final firstColon = trimmed.indexOf(':');
    final lastColon = trimmed.lastIndexOf(':');
    if (lastColon > 0 && firstColon == lastColon) {
      final parsedPort = int.tryParse(trimmed.substring(lastColon + 1));
      if (parsedPort != null && parsedPort >= 1 && parsedPort <= 65535) {
        return (host: trimmed.substring(0, lastColon), port: parsedPort);
      }
    }
    return (host: trimmed, port: null);
  }

  VpnProfile copyWith({
    String? id,
    String? name,
    String? server,
    int? port,
    String? username,
    String? password,
    String? dnsServers,
    bool? debugMode,
  }) {
    return VpnProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      server: server ?? this.server,
      port: port ?? this.port,
      username: username ?? this.username,
      password: password ?? this.password,
      dnsServers: dnsServers ?? this.dnsServers,
      debugMode: debugMode ?? this.debugMode,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'server': server,
      'port': port,
      'username': username,
      'password': password,
      'dnsServers': dnsServers,
      'debugMode': debugMode,
    };
  }

  factory VpnProfile.fromJson(Map<String, dynamic> json) {
    return VpnProfile(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      server: (json['server'] as String?) ?? '',
      port: (json['port'] as num?)?.toInt() ?? 443,
      username: (json['username'] as String?) ?? '',
      password: (json['password'] as String?) ?? '',
      dnsServers: (json['dnsServers'] as String?) ?? defaultDnsServers,
      debugMode: (json['debugMode'] as bool?) ?? false,
    );
  }
}
