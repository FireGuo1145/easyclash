import 'clash_profile.dart';
import 'vpn_profile.dart';

enum ConfigType {
  easyconnect('EasyConnect'),
  clash('Clash Meta');

  const ConfigType(this.label);

  final String label;
}

class ConfigEntry {
  const ConfigEntry({
    required this.key,
    required this.type,
    required this.enabled,
    this.easyConnectProfile,
    this.clashProfile,
  });

  final String key;
  final ConfigType type;
  final bool enabled;
  final VpnProfile? easyConnectProfile;
  final ClashProfile? clashProfile;

  static String easyConnectKey(String id) => 'ec:$id';
  static String clashKey(String id) => 'clash:$id';

  String get displayName => switch (type) {
        ConfigType.easyconnect => easyConnectProfile?.displayName ?? '',
        ConfigType.clash => clashProfile?.displayName ?? '',
      };

  String get subtitle {
    if (type == ConfigType.easyconnect && easyConnectProfile != null) {
      return '${easyConnectProfile!.normalizedServer} • ${easyConnectProfile!.username}';
    }
    if (type == ConfigType.clash && clashProfile != null) {
      final p = clashProfile!;
      final parts = <String>[];
      if (p.userInfo.isNotEmpty) {
        parts.add(p.userInfo);
      }
      if (p.lastUpdatedMs > 0) {
        final dt = DateTime.fromMillisecondsSinceEpoch(p.lastUpdatedMs);
        final ts =
            '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        parts.add('更新于 $ts');
      } else if (p.subscriptionUrl.isNotEmpty) {
        parts.add(p.subscriptionUrl);
      } else if (p.hasConfig) {
        parts.add('本地 YAML 配置');
      } else {
        parts.add('尚未拉取配置');
      }
      return parts.join(' • ');
    }
    return '';
  }
}
