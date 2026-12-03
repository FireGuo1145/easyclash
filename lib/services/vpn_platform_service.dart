import 'package:flutter/services.dart';

import '../models/vpn_profile.dart';
import '../models/vpn_status.dart';

class VpnPlatformService {
  VpnPlatformService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  })  : _methodChannel = methodChannel ?? const MethodChannel(_methodChannelName),
        _eventChannel = eventChannel ?? const EventChannel(_eventChannelName);

  static const String _methodChannelName = 'com.easyclash/vpn';
  static const String _eventChannelName = 'com.easyclash/vpn_events';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  Stream<VpnStatus>? _cachedStream;

  Stream<VpnStatus> get statusStream {
    return _cachedStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((dynamic event) => event is Map)
        .map((dynamic event) => VpnStatus.fromMap(event as Map<dynamic, dynamic>));
  }

  Future<void> connect(VpnProfile profile) async {
    await _methodChannel.invokeMethod<bool>('connect', <String, dynamic>{
      'server': profile.normalizedServer,
      'username': profile.username.trim(),
      'password': profile.password,
      'profileName': profile.displayName,
      'dnsServers': profile.dnsServers.trim(),
      'debugMode': profile.debugMode,
    });
  }

  Future<void> disconnect() async {
    await _methodChannel.invokeMethod<bool>('disconnect');
  }

  Future<VpnStatus> getStatus() async {
    final result = await _methodChannel.invokeMethod<dynamic>('getStatus');
    if (result is Map) {
      return VpnStatus.fromMap(result);
    }
    return const VpnStatus();
  }

  Future<void> clearLogs() async {
    await _methodChannel.invokeMethod<bool>('clearLogs');
  }

  Future<void> refreshGoLogs() async {
    await _methodChannel.invokeMethod<bool>('refreshGoLogs');
  }
}
