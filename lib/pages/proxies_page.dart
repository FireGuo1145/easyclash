import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/vpn_controller.dart';
import '../models/clash_settings.dart';
import '../models/vpn_status.dart';
import '../services/mihomo_api_service.dart';

class ProxiesPage extends StatelessWidget {
  const ProxiesPage({super.key, required this.controller});

  final VpnController controller;

  Future<void> _openSettingsDialog(BuildContext context) async {
    final initial = controller.clashSettings;
    final portController =
        TextEditingController(text: initial.mixedPort.toString());
    var allowLan = initial.allowLan;
    var ipv6 = initial.ipv6;
    var logLevel = initial.logLevel;

    final updated = await showDialog<ClashSettings>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Clash Meta 基础设置'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: portController,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Mixed 端口 (HTTP + SOCKS5)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: logLevel,
                  decoration: const InputDecoration(
                    labelText: '日志级别',
                    border: OutlineInputBorder(),
                  ),
                  items: const <DropdownMenuItem<String>>[
                    DropdownMenuItem(value: 'silent', child: Text('silent')),
                    DropdownMenuItem(value: 'error', child: Text('error')),
                    DropdownMenuItem(value: 'warning', child: Text('warning')),
                    DropdownMenuItem(value: 'info', child: Text('info')),
                    DropdownMenuItem(value: 'debug', child: Text('debug')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => logLevel = v);
                  },
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('允许局域网连接 (allow-lan)'),
                  value: allowLan,
                  onChanged: (v) => setState(() => allowLan = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用 IPv6'),
                  value: ipv6,
                  onChanged: (v) => setState(() => ipv6 = v),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final parsedPort =
                    int.tryParse(portController.text.trim()) ?? 7890;
                final safePort = parsedPort.clamp(1024, 65535);
                Navigator.of(context).pop(
                  initial.copyWith(
                    mixedPort: safePort,
                    allowLan: allowLan,
                    ipv6: ipv6,
                    logLevel: logLevel,
                  ),
                );
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    portController.dispose();
    if (updated != null) {
      await controller.updateClashSettings(updated);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clash 基础设置已保存（端口/LAN/IPv6 重连后生效）')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = controller.clashSettings;
    final colors = Theme.of(context).colorScheme;
    final connectedWithClash =
        controller.status.state == VpnConnectionState.connected &&
            controller.derivedMode.needsClash;
    final groups = controller.proxyGroups;

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        'Clash 运行模式',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => _openSettingsDialog(context),
                        icon: const Icon(Icons.settings_outlined, size: 18),
                        label: const Text('内核设置'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<ClashRunMode>(
                    segments: ClashRunMode.values
                        .map(
                          (m) => ButtonSegment<ClashRunMode>(
                            value: m,
                            label: Text(m.label),
                          ),
                        )
                        .toList(growable: false),
                    selected: <ClashRunMode>{settings.runMode},
                    onSelectionChanged: (selection) {
                      if (selection.isNotEmpty) {
                        controller.updateClashSettings(
                          settings.copyWith(runMode: selection.first),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${settings.runMode.description} • Mixed端口 ${settings.mixedPort} • '
                    '${settings.allowLan ? "允许局域网" : "仅本机"}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (controller.proxyError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Card(
              color: colors.errorContainer,
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  controller.proxyError!,
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ),
            ),
          ),
        Expanded(
          child: !connectedWithClash
              ? ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: <Widget>[
                    Card(
                      elevation: 0,
                      color: colors.surfaceContainerLow,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: <Widget>[
                            Icon(Icons.lan_outlined,
                                size: 48, color: colors.outline),
                            const SizedBox(height: 10),
                            Text(
                              controller.derivedMode.needsClash
                                  ? '尚未连接 Clash Meta 内核'
                                  : '当前未启用 Clash Meta 配置',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              controller.derivedMode.needsClash
                                  ? '在「连接」页启动 VPN 后，即可在此通过策略组 Tab 切换节点和测速。'
                                  : '在「配置」页启用一个 Clash Meta 配置后即可使用代理组与规则/全局/直连模式。',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : controller.loadingProxies && groups.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : groups.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Text('未获取到策略组'),
                              const SizedBox(height: 8),
                              FilledButton.tonalIcon(
                                onPressed: controller.refreshProxyGroups,
                                icon: const Icon(Icons.refresh),
                                label: const Text('刷新代理组'),
                              ),
                            ],
                          ),
                        )
                      : DefaultTabController(
                          key: ValueKey<String>(
                            groups.map((g) => g.name).join('|'),
                          ),
                          length: groups.length,
                          child: Column(
                            children: <Widget>[
                              TabBar(
                                isScrollable: true,
                                tabAlignment: TabAlignment.start,
                                tabs: groups
                                    .map((g) => Tab(text: g.name))
                                    .toList(growable: false),
                              ),
                              Expanded(
                                child: TabBarView(
                                  children: groups
                                      .map(
                                        (group) => _ProxyGroupTabView(
                                          controller: controller,
                                          group: group,
                                        ),
                                      )
                                      .toList(growable: false),
                                ),
                              ),
                            ],
                          ),
                        ),
        ),
      ],
    );
  }
}

class _ProxyGroupTabView extends StatelessWidget {
  const _ProxyGroupTabView({
    required this.controller,
    required this.group,
  });

  final VpnController controller;
  final ProxyGroupInfo group;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final testing = controller.isTestingGroup(group.name);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '当前选择: ${group.now.isNotEmpty ? group.now : "-"}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    Text(
                      '${group.type} • ${group.nodes.length} 个节点',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '刷新代理组',
                onPressed: controller.refreshProxyGroups,
                icon: const Icon(Icons.refresh),
              ),
              FilledButton.tonalIcon(
                onPressed: testing
                    ? null
                    : () => controller.testGroupDelay(group.name),
                icon: testing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.speed, size: 18),
                label: Text(testing ? '测速中' : '测速'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            itemCount: group.nodes.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final node = group.nodes[index];
              final isSelected = node.name == group.now;
              final delay = node.delayMs;

              return Card(
                elevation: 0,
                margin: EdgeInsets.zero,
                color: isSelected
                    ? colors.primaryContainer.withValues(alpha: 0.5)
                    : colors.surfaceContainerLow,
                child: ListTile(
                  dense: true,
                  enabled: group.isSelectable,
                  onTap: group.isSelectable
                      ? () => controller.selectProxy(group.name, node.name)
                      : null,
                  leading: Icon(
                    isSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: isSelected ? colors.primary : colors.outline,
                  ),
                  title: Text(
                    node.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: node.type.isNotEmpty ? Text(node.type) : null,
                  trailing: delay != null
                      ? Text(
                          '${delay}ms',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: delay < 250
                                ? Colors.green
                                : (delay < 600
                                    ? Colors.orange
                                    : colors.error),
                          ),
                        )
                      : null,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
