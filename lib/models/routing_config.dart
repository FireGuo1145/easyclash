class RoutingConfig {
  const RoutingConfig({
    this.autoEasyConnectRules = true,
    this.easyConnectFirst = false,
    this.customRules = const <String>[],
  });

  /// Whether to inject rules parsed from EasyConnect `rclist.csp`.
  final bool autoEasyConnectRules;

  /// When `false` (default): Clash proxy rules run first, and EasyConnect
  /// rules are inserted right before the first `DIRECT` / `MATCH` rule so
  /// direct traffic is further split into `EASYCONNECT` vs `DIRECT`.
  /// When `true`: EasyConnect rules run at the very top of `rules:`.
  final bool easyConnectFirst;

  /// Custom Clash rules (e.g. `DOMAIN-SUFFIX,edu.cn,EASYCONNECT` or
  /// `IP-CIDR,10.0.0.0/8,EASYCONNECT,no-resolve`).
  final List<String> customRules;

  RoutingConfig copyWith({
    bool? autoEasyConnectRules,
    bool? easyConnectFirst,
    List<String>? customRules,
  }) {
    return RoutingConfig(
      autoEasyConnectRules: autoEasyConnectRules ?? this.autoEasyConnectRules,
      easyConnectFirst: easyConnectFirst ?? this.easyConnectFirst,
      customRules: customRules ?? this.customRules,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'autoEasyConnectRules': autoEasyConnectRules,
      'easyConnectFirst': easyConnectFirst,
      'customRules': customRules,
    };
  }

  factory RoutingConfig.fromJson(Map<String, dynamic> json) {
    final rawRules = json['customRules'];
    final rules = rawRules is List
        ? rawRules
            .map((dynamic e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    return RoutingConfig(
      autoEasyConnectRules: (json['autoEasyConnectRules'] as bool?) ?? true,
      easyConnectFirst: (json['easyConnectFirst'] as bool?) ?? false,
      customRules: rules,
    );
  }
}
