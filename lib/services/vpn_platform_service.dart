import 'package:flutter/services.dart';

import '../models/vpn_mode.dart';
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

  Future<void> connect({
    required VpnMode mode,
    VpnProfile? easyConnectProfile,
    String clashConfig = '',
    String profileName = '',
    bool autoEasyConnectRules = true,
    int mihomoPort = 7890,
  }) async {
    await _methodChannel.invokeMethod<bool>('connect', <String, dynamic>{
      'mode': mode.wireValue,
      'server': easyConnectProfile?.normalizedServer ?? '',
      'username': easyConnectProfile?.username.trim() ?? '',
      'password': easyConnectProfile?.password ?? '',
      'profileName': profileName.isNotEmpty
          ? profileName
          : (easyConnectProfile?.displayName ?? 'EasyClash'),
      'dnsServers': easyConnectProfile?.dnsServers.trim() ?? '',
      'debugMode': easyConnectProfile?.debugMode ?? false,
      'clashConfig': clashConfig,
      'mihomoPort': mihomoPort,
      'autoEasyConnectRules': autoEasyConnectRules,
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

  Future<({String name, String content})?> pickClashConfigFile() async {
    final result = await _methodChannel.invokeMethod<dynamic>('pickClashConfigFile');
    if (result is Map) {
      final name = (result['name'] as String?) ?? '';
      final content = (result['content'] as String?) ?? '';
      if (content.isNotEmpty) {
        return (name: name, content: content);
      }
    }
    return null;
  }
}
