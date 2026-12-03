import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/clash_profile.dart';
import '../models/clash_settings.dart';
import '../models/config_item.dart';
import '../models/routing_config.dart';
import '../models/vpn_mode.dart';
import '../models/vpn_profile.dart';

class LoadedAppSettings {
  const LoadedAppSettings({
    required this.mode,
    required this.easyConnectProfiles,
    required this.activeEasyConnectProfileId,
    required this.clashProfiles,
    required this.activeClashProfileId,
    required this.routingConfig,
    required this.clashSettings,
    required this.stackOrder,
    required this.enabledKeys,
  });

  final VpnMode mode;
  final List<VpnProfile> easyConnectProfiles;
  final String? activeEasyConnectProfileId;
  final List<ClashProfile> clashProfiles;
  final String? activeClashProfileId;
  final RoutingConfig routingConfig;
  final ClashSettings clashSettings;
  final List<String> stackOrder;
  final Set<String> enabledKeys;
}

class ProfileStorageService {
  static const String _profilesKey = 'easyclash_profiles_v1';
  static const String _activeProfileIdKey = 'easyclash_active_profile_id_v1';

  static const String _modeKey = 'easyclash_vpn_mode_v1';
  static const String _clashProfilesKey = 'easyclash_clash_profiles_v1';
  static const String _activeClashProfileIdKey =
      'easyclash_active_clash_profile_id_v1';
  static const String _routingConfigKey = 'easyclash_routing_config_v1';
  static const String _clashSettingsKey = 'easyclash_clash_settings_v1';
  static const String _stackOrderKey = 'easyclash_stack_order_v1';
  static const String _enabledKeysKey = 'easyclash_enabled_keys_v1';

  Future<LoadedAppSettings> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = VpnMode.fromWire(prefs.getString(_modeKey));

    final ecProfiles = _decodeList<VpnProfile>(
      prefs.getString(_profilesKey),
      VpnProfile.fromJson,
      (p) => p.id.isNotEmpty,
    );
    final activeEcId = prefs.getString(_activeProfileIdKey);

    final clashProfiles = _decodeList<ClashProfile>(
      prefs.getString(_clashProfilesKey),
      ClashProfile.fromJson,
      (p) => p.id.isNotEmpty,
    );
    final activeClashId = prefs.getString(_activeClashProfileIdKey);

    var routing = const RoutingConfig();
    final rawRouting = prefs.getString(_routingConfigKey);
    if (rawRouting != null && rawRouting.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawRouting);
        if (decoded is Map) {
          routing = RoutingConfig.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }

    var clashSettings = const ClashSettings();
    final rawClashSettings = prefs.getString(_clashSettingsKey);
    if (rawClashSettings != null && rawClashSettings.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawClashSettings);
        if (decoded is Map) {
          clashSettings =
              ClashSettings.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }

    final rawStackOrder = prefs.getStringList(_stackOrderKey);
    final rawEnabledKeys = prefs.getStringList(_enabledKeysKey);

    final validKeys = <String>{
      for (final p in clashProfiles) ConfigEntry.clashKey(p.id),
      for (final p in ecProfiles) ConfigEntry.easyConnectKey(p.id),
    };

    final stackOrder = <String>[];
    if (rawStackOrder != null) {
      for (final key in rawStackOrder) {
        if (validKeys.contains(key) && !stackOrder.contains(key)) {
          stackOrder.add(key);
        }
      }
    }
    // Append any missing keys (e.g. legacy migration).
    for (final p in clashProfiles) {
      final key = ConfigEntry.clashKey(p.id);
      if (!stackOrder.contains(key)) stackOrder.add(key);
    }
    for (final p in ecProfiles) {
      final key = ConfigEntry.easyConnectKey(p.id);
      if (!stackOrder.contains(key)) stackOrder.add(key);
    }

    final enabledKeys = <String>{};
    if (rawEnabledKeys != null) {
      for (final key in rawEnabledKeys) {
        if (validKeys.contains(key)) {
          enabledKeys.add(key);
        }
      }
    } else {
      if (mode.needsClash && clashProfiles.isNotEmpty) {
        final id = activeClashId ?? clashProfiles.first.id;
        final key = ConfigEntry.clashKey(id);
        if (validKeys.contains(key)) enabledKeys.add(key);
      }
      if (mode.needsEasyConnect && ecProfiles.isNotEmpty) {
        final id = activeEcId ?? ecProfiles.first.id;
        final key = ConfigEntry.easyConnectKey(id);
        if (validKeys.contains(key)) enabledKeys.add(key);
      }
    }

    return LoadedAppSettings(
      mode: mode,
      easyConnectProfiles: ecProfiles,
      activeEasyConnectProfileId: activeEcId,
      clashProfiles: clashProfiles,
      activeClashProfileId: activeClashId,
      routingConfig: routing,
      clashSettings: clashSettings,
      stackOrder: stackOrder,
      enabledKeys: enabledKeys,
    );
  }

  Future<void> saveEasyConnect(
    List<VpnProfile> profiles,
    String? activeProfileId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(profiles.map((p) => p.toJson()).toList());
    await prefs.setString(_profilesKey, encoded);
    if (activeProfileId == null || activeProfileId.isEmpty) {
      await prefs.remove(_activeProfileIdKey);
    } else {
      await prefs.setString(_activeProfileIdKey, activeProfileId);
    }
  }

  Future<void> saveClash(
    List<ClashProfile> profiles,
    String? activeProfileId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(profiles.map((p) => p.toJson()).toList());
    await prefs.setString(_clashProfilesKey, encoded);
    if (activeProfileId == null || activeProfileId.isEmpty) {
      await prefs.remove(_activeClashProfileIdKey);
    } else {
      await prefs.setString(_activeClashProfileIdKey, activeProfileId);
    }
  }

  Future<void> savePipeline(
    List<String> stackOrder,
    Set<String> enabledKeys,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_stackOrderKey, stackOrder);
    await prefs.setStringList(_enabledKeysKey, enabledKeys.toList());
  }

  Future<void> saveMode(VpnMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modeKey, mode.wireValue);
  }

  Future<void> saveRoutingConfig(RoutingConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_routingConfigKey, jsonEncode(config.toJson()));
  }

  Future<void> saveClashSettings(ClashSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_clashSettingsKey, jsonEncode(settings.toJson()));
  }

  List<T> _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
    bool Function(T) isValid,
  ) {
    if (raw == null || raw.isEmpty) return <T>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <T>[];
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((item) => fromJson(Map<String, dynamic>.from(item)))
          .where(isValid)
          .toList(growable: false);
    } catch (_) {
      return <T>[];
    }
  }
}
