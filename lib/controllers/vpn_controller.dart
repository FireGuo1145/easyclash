import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/clash_profile.dart';
import '../models/config_item.dart';
import '../models/routing_config.dart';
import '../models/vpn_mode.dart';
import '../models/vpn_profile.dart';
import '../models/vpn_status.dart';
import '../services/clash_config_builder.dart';
import '../services/clash_subscription_service.dart';
import '../services/profile_storage_service.dart';
import '../services/vpn_platform_service.dart';

class VpnController extends ChangeNotifier {
  VpnController({
    ProfileStorageService? storage,
    VpnPlatformService? platform,
    ClashSubscriptionService? subscriptionService,
  })  : _storage = storage ?? ProfileStorageService(),
        _platform = platform ?? VpnPlatformService(),
        _subscriptionService =
            subscriptionService ?? ClashSubscriptionService();

  final ProfileStorageService _storage;
  final VpnPlatformService _platform;
  final ClashSubscriptionService _subscriptionService;

  List<VpnProfile> _profiles = <VpnProfile>[];
  String? _activeProfileId;

  List<ClashProfile> _clashProfiles = <ClashProfile>[];
  String? _activeClashProfileId;
  List<String> _stackOrder = <String>[];
  Set<String> _enabledKeys = <String>{};
  RoutingConfig _routingConfig = const RoutingConfig();
  final Set<String> _updatingClashIds = <String>{};

  VpnStatus _status = const VpnStatus();
  String? _transientError;
  bool _initialized = false;
  Duration _connectedDuration = Duration.zero;

  StreamSubscription<VpnStatus>? _statusSub;
  Timer? _durationTimer;

  List<VpnProfile> get profiles => List<VpnProfile>.unmodifiable(_profiles);
  String? get activeProfileId => _activeProfileId;
  List<ClashProfile> get clashProfiles =>
      List<ClashProfile>.unmodifiable(_clashProfiles);
  String? get activeClashProfileId => _activeClashProfileId;
  RoutingConfig get routingConfig => _routingConfig;
  VpnStatus get status => _status;
  String? get transientError => _transientError;
  bool get initialized => _initialized;
  Duration get connectedDuration => _connectedDuration;

  bool isUpdatingClash(String id) => _updatingClashIds.contains(id);

  List<ConfigEntry> get orderedConfigs {
    final ecMap = <String, VpnProfile>{
      for (final p in _profiles) ConfigEntry.easyConnectKey(p.id): p,
    };
    final clashMap = <String, ClashProfile>{
      for (final p in _clashProfiles) ConfigEntry.clashKey(p.id): p,
    };

    final entries = <ConfigEntry>[];
    for (final key in _stackOrder) {
      final ec = ecMap[key];
      if (ec != null) {
        entries.add(ConfigEntry(
          key: key,
          type: ConfigType.easyconnect,
          enabled: _enabledKeys.contains(key),
          easyConnectProfile: ec,
        ));
        continue;
      }
      final clash = clashMap[key];
      if (clash != null) {
        entries.add(ConfigEntry(
          key: key,
          type: ConfigType.clash,
          enabled: _enabledKeys.contains(key),
          clashProfile: clash,
        ));
      }
    }
    return entries;
  }

  List<ConfigEntry> get enabledPipeline =>
      orderedConfigs.where((e) => e.enabled).toList(growable: false);

  VpnProfile? get activeProfile {
    for (final entry in enabledPipeline) {
      if (entry.type == ConfigType.easyconnect) {
        return entry.easyConnectProfile;
      }
    }
    if (_activeProfileId != null) {
      for (final p in _profiles) {
        if (p.id == _activeProfileId) return p;
      }
    }
    return _profiles.isEmpty ? null : _profiles.first;
  }

  ClashProfile? get activeClashProfile {
    for (final entry in enabledPipeline) {
      if (entry.type == ConfigType.clash) {
        return entry.clashProfile;
      }
    }
    if (_activeClashProfileId != null) {
      for (final p in _clashProfiles) {
        if (p.id == _activeClashProfileId) return p;
      }
    }
    return _clashProfiles.isEmpty ? null : _clashProfiles.first;
  }

  bool get hasEnabledEasyConnect =>
      enabledPipeline.any((e) => e.type == ConfigType.easyconnect);

  bool get hasEnabledClash =>
      enabledPipeline.any((e) => e.type == ConfigType.clash);

  VpnMode get derivedMode {
    final hasEc = hasEnabledEasyConnect;
    final hasClash = hasEnabledClash;
    if (hasEc && hasClash) return VpnMode.dual;
    if (hasClash) return VpnMode.clash;
    return VpnMode.easyconnect;
  }

  /// True when an enabled EasyConnect entry is placed above the enabled Clash
  /// entry in the ordered pipeline.
  bool get derivedEasyConnectFirst {
    final ecIdx =
        enabledPipeline.indexWhere((e) => e.type == ConfigType.easyconnect);
    final clashIdx =
        enabledPipeline.indexWhere((e) => e.type == ConfigType.clash);
    if (ecIdx < 0 || clashIdx < 0) return false;
    return ecIdx < clashIdx;
  }

  bool get canConnectCurrentMode {
    if (enabledPipeline.isEmpty) return false;
    if (hasEnabledClash && !(activeClashProfile?.hasConfig ?? false)) {
      return false;
    }
    return true;
  }

  Future<void> initialize() async {
    if (_initialized) return;

    final loaded = await _storage.loadAll();
    _profiles = loaded.easyConnectProfiles;
    _activeProfileId = loaded.activeEasyConnectProfileId;
    if (_activeProfileId == null && _profiles.isNotEmpty) {
      _activeProfileId = _profiles.first.id;
    }

    _clashProfiles = loaded.clashProfiles;
    _activeClashProfileId = loaded.activeClashProfileId;
    if (_activeClashProfileId == null && _clashProfiles.isNotEmpty) {
      _activeClashProfileId = _clashProfiles.first.id;
    }

    _stackOrder = List<String>.from(loaded.stackOrder);
    _enabledKeys = Set<String>.from(loaded.enabledKeys);
    _routingConfig = loaded.routingConfig;

    _statusSub = _platform.statusStream.listen(
      _onStatusUpdated,
      onError: (_) {},
    );

    try {
      final initialStatus = await _platform.getStatus();
      _onStatusUpdated(initialStatus);
    } on MissingPluginException {
      // Allows unit/widget tests or unsupported hosts to run gracefully.
    } catch (_) {}

    _initialized = true;
    notifyListeners();
  }

  void _onStatusUpdated(VpnStatus next) {
    _status = next;
    if (next.state == VpnConnectionState.connected && next.connectedAtMs > 0) {
      _updateDuration();
      _durationTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        _updateDuration();
        notifyListeners();
      });
    } else {
      _durationTimer?.cancel();
      _durationTimer = null;
      _connectedDuration = Duration.zero;
    }
    notifyListeners();
  }

  void _updateDuration() {
    if (_status.connectedAtMs <= 0) {
      _connectedDuration = Duration.zero;
      return;
    }
    final diffMs =
        DateTime.now().millisecondsSinceEpoch - _status.connectedAtMs;
    _connectedDuration =
        diffMs > 0 ? Duration(milliseconds: diffMs) : Duration.zero;
  }

  /// Toggles whether [key] is enabled in the pipeline. Returns `true` if
  /// another configuration of the same [ConfigType] was automatically disabled.
  Future<bool> toggleConfigEnabled(String key, bool enabled) async {
    final entries = orderedConfigs;
    final target = entries.where((e) => e.key == key).firstOrNull;
    if (target == null) return false;

    var replacedSameType = false;
    final nextEnabled = Set<String>.from(_enabledKeys);
    if (enabled) {
      for (final other in entries) {
        if (other.key != key &&
            other.type == target.type &&
            nextEnabled.contains(other.key)) {
          nextEnabled.remove(other.key);
          replacedSameType = true;
        }
      }
      nextEnabled.add(key);
      if (target.type == ConfigType.easyconnect &&
          target.easyConnectProfile != null) {
        _activeProfileId = target.easyConnectProfile!.id;
        await _storage.saveEasyConnect(_profiles, _activeProfileId);
      } else if (target.type == ConfigType.clash &&
          target.clashProfile != null) {
        _activeClashProfileId = target.clashProfile!.id;
        await _storage.saveClash(_clashProfiles, _activeClashProfileId);
      }
    } else {
      nextEnabled.remove(key);
    }

    _enabledKeys = nextEnabled;
    _transientError = null;
    await _storage.savePipeline(_stackOrder, _enabledKeys);
    await _storage.saveMode(derivedMode);
    notifyListeners();
    return replacedSameType;
  }

  Future<void> reorderConfigs(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _stackOrder.length) return;
    if (newIndex < 0 || newIndex >= _stackOrder.length) return;
    if (oldIndex == newIndex) return;

    final nextOrder = List<String>.from(_stackOrder);
    final moved = nextOrder.removeAt(oldIndex);
    nextOrder.insert(newIndex, moved);
    _stackOrder = nextOrder;
    await _storage.savePipeline(_stackOrder, _enabledKeys);
    notifyListeners();
  }

  Future<void> saveProfile(VpnProfile profile) async {
    final next = List<VpnProfile>.from(_profiles);
    final index = next.indexWhere((item) => item.id == profile.id);
    if (index >= 0) {
      next[index] = profile;
    } else {
      next.add(profile);
    }
    _profiles = next;
    _activeProfileId ??= profile.id;

    final key = ConfigEntry.easyConnectKey(profile.id);
    if (!_stackOrder.contains(key)) {
      _stackOrder = <String>[..._stackOrder, key];
      if (!hasEnabledEasyConnect) {
        _enabledKeys = <String>{..._enabledKeys, key};
        _activeProfileId = profile.id;
      }
      await _storage.savePipeline(_stackOrder, _enabledKeys);
    }

    await _storage.saveEasyConnect(_profiles, _activeProfileId);
    await _storage.saveMode(derivedMode);
    notifyListeners();
  }

  Future<void> deleteProfile(String profileId) async {
    final next = _profiles.where((item) => item.id != profileId).toList();
    _profiles = next;
    if (_activeProfileId == profileId) {
      _activeProfileId = next.isEmpty ? null : next.first.id;
    }
    final key = ConfigEntry.easyConnectKey(profileId);
    _stackOrder = _stackOrder.where((k) => k != key).toList();
    _enabledKeys = Set<String>.from(_enabledKeys)..remove(key);

    await _storage.savePipeline(_stackOrder, _enabledKeys);
    await _storage.saveEasyConnect(_profiles, _activeProfileId);
    await _storage.saveMode(derivedMode);
    notifyListeners();
  }

  Future<void> saveClashProfile(ClashProfile profile) async {
    final next = List<ClashProfile>.from(_clashProfiles);
    final index = next.indexWhere((item) => item.id == profile.id);
    if (index >= 0) {
      next[index] = profile;
    } else {
      next.add(profile);
    }
    _clashProfiles = next;
    _activeClashProfileId ??= profile.id;

    final key = ConfigEntry.clashKey(profile.id);
    if (!_stackOrder.contains(key)) {
      _stackOrder = <String>[key, ..._stackOrder];
      if (!hasEnabledClash) {
        _enabledKeys = <String>{..._enabledKeys, key};
        _activeClashProfileId = profile.id;
      }
      await _storage.savePipeline(_stackOrder, _enabledKeys);
    }

    await _storage.saveClash(_clashProfiles, _activeClashProfileId);
    await _storage.saveMode(derivedMode);
    notifyListeners();
  }

  Future<void> deleteClashProfile(String profileId) async {
    final next = _clashProfiles.where((item) => item.id != profileId).toList();
    _clashProfiles = next;
    if (_activeClashProfileId == profileId) {
      _activeClashProfileId = next.isEmpty ? null : next.first.id;
    }
    final key = ConfigEntry.clashKey(profileId);
    _stackOrder = _stackOrder.where((k) => k != key).toList();
    _enabledKeys = Set<String>.from(_enabledKeys)..remove(key);

    await _storage.savePipeline(_stackOrder, _enabledKeys);
    await _storage.saveClash(_clashProfiles, _activeClashProfileId);
    await _storage.saveMode(derivedMode);
    notifyListeners();
  }

  Future<ClashProfile> updateClashSubscription(ClashProfile profile) async {
    if (profile.subscriptionUrl.trim().isEmpty) {
      throw const FormatException('该配置未设置订阅链接');
    }
    _updatingClashIds.add(profile.id);
    notifyListeners();
    try {
      final fetched = await _subscriptionService.fetchSubscription(
        profile.subscriptionUrl,
      );
      final updated = profile.copyWith(
        name: profile.name.trim().isEmpty &&
                (fetched.suggestedName?.isNotEmpty ?? false)
            ? fetched.suggestedName
            : profile.name,
        rawYaml: fetched.yaml,
        lastUpdatedMs: DateTime.now().millisecondsSinceEpoch,
        userInfo: fetched.userInfo,
      );
      await saveClashProfile(updated);
      return updated;
    } finally {
      _updatingClashIds.remove(profile.id);
      notifyListeners();
    }
  }

  Future<void> updateRoutingConfig(RoutingConfig config) async {
    _routingConfig = config;
    await _storage.saveRoutingConfig(config);
    notifyListeners();
  }

  Future<void> toggleConnection() async {
    if (_status.state == VpnConnectionState.connected ||
        _status.state == VpnConnectionState.connecting) {
      await disconnect();
    } else {
      await connectActive();
    }
  }

  Future<void> connectActive() async {
    if (enabledPipeline.isEmpty) {
      _transientError = '请先在「配置」中添加并启用至少一个配置';
      notifyListeners();
      return;
    }

    final mode = derivedMode;
    final ecProfile = hasEnabledEasyConnect ? activeProfile : null;
    final clashProfile = hasEnabledClash ? activeClashProfile : null;

    if (mode.needsEasyConnect && ecProfile == null) {
      _transientError = '请先启用一个 EasyConnect 服务器配置';
      notifyListeners();
      return;
    }
    if (mode.needsClash &&
        (clashProfile == null || !clashProfile.hasConfig)) {
      _transientError = '请先为启用的 Clash 配置拉取订阅或选择本地 YAML 文件';
      notifyListeners();
      return;
    }

    var mergedClashYaml = '';
    if (mode.needsClash && clashProfile != null) {
      final effectiveRouting = _routingConfig.copyWith(
        easyConnectFirst: derivedEasyConnectFirst,
      );
      mergedClashYaml = ClashConfigBuilder.buildRuntimeConfig(
        rawYaml: clashProfile.rawYaml,
        mode: mode,
        routing: effectiveRouting,
      );
    }

    final displayName = enabledPipeline.map((e) => e.displayName).join(' → ');

    _transientError = null;
    notifyListeners();
    try {
      await _platform.connect(
        mode: mode,
        easyConnectProfile: ecProfile,
        clashConfig: mergedClashYaml,
        profileName: displayName,
        autoEasyConnectRules: _routingConfig.autoEasyConnectRules,
      );
    } on PlatformException catch (e) {
      _transientError = e.message ?? '无法启动 VPN 连接';
      notifyListeners();
    } catch (e) {
      _transientError = '无法启动 VPN 连接: $e';
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _transientError = null;
    try {
      await _platform.disconnect();
    } on PlatformException catch (e) {
      _transientError = e.message ?? '断开连接失败';
      notifyListeners();
    } catch (e) {
      _transientError = '断开连接失败: $e';
      notifyListeners();
    }
  }

  Future<void> clearLogs() async {
    try {
      await _platform.clearLogs();
    } catch (_) {}
  }

  Future<void> refreshGoLogs() async {
    try {
      await _platform.refreshGoLogs();
    } catch (_) {}
  }

  void dismissTransientError() {
    if (_transientError != null) {
      _transientError = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _durationTimer?.cancel();
    super.dispose();
  }
}
