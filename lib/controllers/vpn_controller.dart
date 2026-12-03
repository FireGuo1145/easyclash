import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/vpn_profile.dart';
import '../models/vpn_status.dart';
import '../services/profile_storage_service.dart';
import '../services/vpn_platform_service.dart';

class VpnController extends ChangeNotifier {
  VpnController({
    ProfileStorageService? storage,
    VpnPlatformService? platform,
  })  : _storage = storage ?? ProfileStorageService(),
        _platform = platform ?? VpnPlatformService();

  final ProfileStorageService _storage;
  final VpnPlatformService _platform;

  List<VpnProfile> _profiles = <VpnProfile>[];
  String? _activeProfileId;
  VpnStatus _status = const VpnStatus();
  String? _transientError;
  bool _initialized = false;
  Duration _connectedDuration = Duration.zero;

  StreamSubscription<VpnStatus>? _statusSub;
  Timer? _durationTimer;

  List<VpnProfile> get profiles => List<VpnProfile>.unmodifiable(_profiles);
  String? get activeProfileId => _activeProfileId;
  VpnStatus get status => _status;
  String? get transientError => _transientError;
  bool get initialized => _initialized;
  Duration get connectedDuration => _connectedDuration;

  VpnProfile? get activeProfile {
    if (_profiles.isEmpty) return null;
    if (_activeProfileId != null) {
      for (final p in _profiles) {
        if (p.id == _activeProfileId) return p;
      }
    }
    return _profiles.first;
  }

  Future<void> initialize() async {
    if (_initialized) return;

    final loaded = await _storage.load();
    _profiles = loaded.profiles;
    _activeProfileId = loaded.activeProfileId;
    if (_activeProfileId == null && _profiles.isNotEmpty) {
      _activeProfileId = _profiles.first.id;
    }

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
    await _storage.save(_profiles, _activeProfileId);
    notifyListeners();
  }

  Future<void> deleteProfile(String profileId) async {
    final next = _profiles.where((item) => item.id != profileId).toList();
    _profiles = next;
    if (_activeProfileId == profileId) {
      _activeProfileId = next.isEmpty ? null : next.first.id;
    }
    await _storage.save(_profiles, _activeProfileId);
    notifyListeners();
  }

  Future<void> selectProfile(String profileId) async {
    if (_activeProfileId == profileId) return;
    _activeProfileId = profileId;
    await _storage.save(_profiles, _activeProfileId);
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
    final profile = activeProfile;
    if (profile == null) {
      _transientError = '请先添加并选择一个服务器配置';
      notifyListeners();
      return;
    }

    _transientError = null;
    notifyListeners();
    try {
      await _platform.connect(profile);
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
