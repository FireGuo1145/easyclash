import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/vpn_profile.dart';

class ProfileStorageService {
  static const String _profilesKey = 'easyclash_profiles_v1';
  static const String _activeProfileIdKey = 'easyclash_active_profile_id_v1';

  Future<({List<VpnProfile> profiles, String? activeProfileId})> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profilesKey);
    final activeId = prefs.getString(_activeProfileIdKey);

    if (raw == null || raw.isEmpty) {
      return (profiles: <VpnProfile>[], activeProfileId: activeId);
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return (profiles: <VpnProfile>[], activeProfileId: activeId);
      }
      final profiles = decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((item) => VpnProfile.fromJson(Map<String, dynamic>.from(item)))
          .where((p) => p.id.isNotEmpty)
          .toList(growable: false);
      return (profiles: profiles, activeProfileId: activeId);
    } catch (_) {
      return (profiles: <VpnProfile>[], activeProfileId: activeId);
    }
  }

  Future<void> save(List<VpnProfile> profiles, String? activeProfileId) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(profiles.map((p) => p.toJson()).toList());
    await prefs.setString(_profilesKey, encoded);
    if (activeProfileId == null || activeProfileId.isEmpty) {
      await prefs.remove(_activeProfileIdKey);
    } else {
      await prefs.setString(_activeProfileIdKey, activeProfileId);
    }
  }
}
