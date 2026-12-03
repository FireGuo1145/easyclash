enum ClashRunMode {
  rule('rule', '规则', '按分流规则路由'),
  global('global', '全局', '所有流量走 GLOBAL 代理组'),
  direct('direct', '直连', '所有流量直接连接');

  const ClashRunMode(this.wireValue, this.label, this.description);

  final String wireValue;
  final String label;
  final String description;

  static ClashRunMode fromWire(String? value) {
    switch (value) {
      case 'global':
        return ClashRunMode.global;
      case 'direct':
        return ClashRunMode.direct;
      default:
        return ClashRunMode.rule;
    }
  }
}

class ClashSettings {
  const ClashSettings({
    this.runMode = ClashRunMode.rule,
    this.mixedPort = 7890,
    this.allowLan = false,
    this.ipv6 = false,
    this.logLevel = 'info',
  });

  final ClashRunMode runMode;
  final int mixedPort;
  final bool allowLan;
  final bool ipv6;
  final String logLevel;

  ClashSettings copyWith({
    ClashRunMode? runMode,
    int? mixedPort,
    bool? allowLan,
    bool? ipv6,
    String? logLevel,
  }) {
    return ClashSettings(
      runMode: runMode ?? this.runMode,
      mixedPort: mixedPort ?? this.mixedPort,
      allowLan: allowLan ?? this.allowLan,
      ipv6: ipv6 ?? this.ipv6,
      logLevel: logLevel ?? this.logLevel,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'runMode': runMode.wireValue,
      'mixedPort': mixedPort,
      'allowLan': allowLan,
      'ipv6': ipv6,
      'logLevel': logLevel,
    };
  }

  factory ClashSettings.fromJson(Map<String, dynamic> json) {
    return ClashSettings(
      runMode: ClashRunMode.fromWire(json['runMode'] as String?),
      mixedPort: (json['mixedPort'] as num?)?.toInt() ?? 7890,
      allowLan: (json['allowLan'] as bool?) ?? false,
      ipv6: (json['ipv6'] as bool?) ?? false,
      logLevel: (json['logLevel'] as String?) ?? 'info',
    );
  }
}
