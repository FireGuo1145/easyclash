enum VpnMode {
  easyconnect('easyconnect', 'EasyConnect', '仅连接学校/企业 SSL VPN'),
  clash('clash', 'Clash Meta', '仅使用 Clash 订阅代理'),
  dual('dual', '融合双核', 'Clash 分流，直连再分流至 EasyConnect');

  const VpnMode(this.wireValue, this.label, this.description);

  final String wireValue;
  final String label;
  final String description;

  bool get needsEasyConnect => this == easyconnect || this == dual;
  bool get needsClash => this == clash || this == dual;

  static VpnMode fromWire(String? value) {
    switch (value) {
      case 'clash':
        return VpnMode.clash;
      case 'dual':
        return VpnMode.dual;
      default:
        return VpnMode.easyconnect;
    }
  }
}
