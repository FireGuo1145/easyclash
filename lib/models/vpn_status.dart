enum VpnConnectionState {
  disconnected,
  connecting,
  connected,
  disconnecting,
  error;

  static VpnConnectionState fromWire(String? value) {
    switch (value) {
      case 'connecting':
        return VpnConnectionState.connecting;
      case 'connected':
        return VpnConnectionState.connected;
      case 'disconnecting':
        return VpnConnectionState.disconnecting;
      case 'error':
        return VpnConnectionState.error;
      default:
        return VpnConnectionState.disconnected;
    }
  }

  bool get isBusy =>
      this == VpnConnectionState.connecting ||
      this == VpnConnectionState.disconnecting;
}

class VpnStatus {
  const VpnStatus({
    this.state = VpnConnectionState.disconnected,
    this.clientIp = '',
    this.server = '',
    this.profileName = '',
    this.connectedAtMs = 0,
    this.error = '',
    this.logs = const <String>[],
  });

  final VpnConnectionState state;
  final String clientIp;
  final String server;
  final String profileName;
  final int connectedAtMs;
  final String error;
  final List<String> logs;

  factory VpnStatus.fromMap(Map<dynamic, dynamic> map) {
    final rawLogs = map['logs'];
    final logs = rawLogs is List
        ? rawLogs.map((dynamic e) => e.toString()).toList(growable: false)
        : const <String>[];

    return VpnStatus(
      state: VpnConnectionState.fromWire(map['state'] as String?),
      clientIp: (map['clientIp'] as String?) ?? '',
      server: (map['server'] as String?) ?? '',
      profileName: (map['profileName'] as String?) ?? '',
      connectedAtMs: (map['connectedAtMs'] as num?)?.toInt() ?? 0,
      error: (map['error'] as String?) ?? '',
      logs: logs,
    );
  }
}
