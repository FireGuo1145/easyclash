import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/vpn_controller.dart';
import '../models/clash_profile.dart';
import '../models/config_item.dart';
import '../models/vpn_mode.dart';
import '../models/vpn_profile.dart';
import '../models/vpn_status.dart';
import 'clash_profile_editor_page.dart';
import 'profile_editor_page.dart';
import 'proxies_page.dart';
import 'routing_rules_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller});

  final VpnController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _currentTab = 0;

  Future<void> _showAddConfigTypeSheet() async {
    final selectedType = await showModalBottomSheet<ConfigType>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                '选择要添加的配置种类',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.hub_outlined)),
              title: const Text('Clash Meta 配置'),
              subtitle: const Text('支持订阅链接拉取更新、本地 YAML 文件导入或手动粘贴'),
              onTap: () => Navigator.of(context).pop(ConfigType.clash),
            ),
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.dns_outlined)),
              title: const Text('EasyConnect 服务器'),
              subtitle: const Text('校园网 / 企业 SSL VPN（zju-connect 内核）'),
              onTap: () => Navigator.of(context).pop(ConfigType.easyconnect),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );

    if (!mounted || selectedType == null) return;
    switch (selectedType) {
      case ConfigType.clash:
        await _openClashEditor();
      case ConfigType.easyconnect:
        await _openEasyConnectEditor();
    }
  }

  Future<void> _openEasyConnectEditor([VpnProfile? existing]) async {
    final result = await Navigator.of(context).push<VpnProfile>(
      MaterialPageRoute<VpnProfile>(
        builder: (_) => ProfileEditorPage(initialProfile: existing),
      ),
    );
    if (result != null) {
      await widget.controller.saveProfile(result);
    }
  }

  Future<void> _openClashEditor([ClashProfile? existing]) async {
    final result = await Navigator.of(context).push<ClashProfile>(
      MaterialPageRoute<ClashProfile>(
        builder: (_) => ClashProfileEditorPage(initialProfile: existing),
      ),
    );
    if (result != null) {
      await widget.controller.saveClashProfile(result);
    }
  }

  Future<void> _openRoutingRules() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => RoutingRulesPage(controller: widget.controller),
      ),
    );
  }

  Future<void> _confirmDeleteEntry(ConfigEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除配置'),
        content: Text('确定要删除「${entry.displayName}」吗？'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (entry.type == ConfigType.easyconnect &&
        entry.easyConnectProfile != null) {
      await widget.controller.deleteProfile(entry.easyConnectProfile!.id);
    } else if (entry.type == ConfigType.clash && entry.clashProfile != null) {
      await widget.controller.deleteClashProfile(entry.clashProfile!.id);
    }
  }

  Future<void> _toggleEntry(ConfigEntry entry, bool enabled) async {
    final replaced =
        await widget.controller.toggleConfigEnabled(entry.key, enabled);
    if (replaced && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('同类型（${entry.type.label}）仅支持同时启用一个，已自动切换'),
        ),
      );
    }
  }

  Future<void> _refreshClashSubscription(ClashProfile profile) async {
    try {
      await widget.controller.updateClashSubscription(profile);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已更新「${profile.displayName}」')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('更新订阅失败: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('EasyClash'),
            centerTitle: false,
            actions: <Widget>[
              if (_currentTab == 1 &&
                  widget.controller.status.state ==
                      VpnConnectionState.connected &&
                  widget.controller.derivedMode.needsClash)
                IconButton(
                  tooltip: '刷新代理组',
                  onPressed: widget.controller.refreshProxyGroups,
                  icon: const Icon(Icons.refresh),
                ),
              if (_currentTab == 2)
                IconButton(
                  tooltip: '自定义分流规则',
                  onPressed: _openRoutingRules,
                  icon: const Icon(Icons.alt_route),
                ),
              if (_currentTab == 3) ...<Widget>[
                IconButton(
                  tooltip: '刷新 Go 日志',
                  onPressed: widget.controller.refreshGoLogs,
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: '复制全部日志',
                  onPressed: widget.controller.status.logs.isEmpty
                      ? null
                      : () async {
                          final text =
                              widget.controller.status.logs.join('\n');
                          await Clipboard.setData(ClipboardData(text: text));
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('日志已复制到剪贴板')),
                          );
                        },
                  icon: const Icon(Icons.copy_all_outlined),
                ),
                IconButton(
                  tooltip: '清空日志',
                  onPressed: widget.controller.status.logs.isEmpty
                      ? null
                      : widget.controller.clearLogs,
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
              ],
            ],
          ),
          body: IndexedStack(
            index: _currentTab,
            children: <Widget>[
              _ConnectionTab(
                controller: widget.controller,
                onAddConfig: _showAddConfigTypeSheet,
                onSwitchToProfiles: () => setState(() => _currentTab = 2),
                onSwitchToLogs: () => setState(() => _currentTab = 3),
                onOpenRoutingRules: _openRoutingRules,
              ),
              ProxiesPage(controller: widget.controller),
              _ProfilesTab(
                controller: widget.controller,
                onToggleEntry: _toggleEntry,
                onEditEntry: (entry) {
                  if (entry.type == ConfigType.easyconnect &&
                      entry.easyConnectProfile != null) {
                    _openEasyConnectEditor(entry.easyConnectProfile);
                  } else if (entry.type == ConfigType.clash &&
                      entry.clashProfile != null) {
                    _openClashEditor(entry.clashProfile);
                  }
                },
                onDeleteEntry: _confirmDeleteEntry,
                onRefreshClash: _refreshClashSubscription,
                onOpenRoutingRules: _openRoutingRules,
                onAddConfig: _showAddConfigTypeSheet,
              ),
              _LogsTab(controller: widget.controller),
            ],
          ),
          floatingActionButton: _currentTab == 2
              ? FloatingActionButton.extended(
                  onPressed: _showAddConfigTypeSheet,
                  icon: const Icon(Icons.add),
                  label: const Text('添加配置'),
                )
              : null,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _currentTab,
            onDestinationSelected: (index) {
              setState(() => _currentTab = index);
              if (index == 1) {
                widget.controller.refreshProxyGroups();
              } else if (index == 3) {
                widget.controller.refreshGoLogs();
              }
            },
            destinations: const <NavigationDestination>[
              NavigationDestination(
                icon: Icon(Icons.vpn_lock_outlined),
                selectedIcon: Icon(Icons.vpn_lock),
                label: '连接',
              ),
              NavigationDestination(
                icon: Icon(Icons.public_outlined),
                selectedIcon: Icon(Icons.public),
                label: '代理',
              ),
              NavigationDestination(
                icon: Icon(Icons.tune_outlined),
                selectedIcon: Icon(Icons.tune),
                label: '配置',
              ),
              NavigationDestination(
                icon: Icon(Icons.terminal_outlined),
                selectedIcon: Icon(Icons.terminal),
                label: '日志',
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ConnectionTab extends StatelessWidget {
  const _ConnectionTab({
    required this.controller,
    required this.onAddConfig,
    required this.onSwitchToProfiles,
    required this.onSwitchToLogs,
    required this.onOpenRoutingRules,
  });

  final VpnController controller;
  final VoidCallback onAddConfig;
  final VoidCallback onSwitchToProfiles;
  final VoidCallback onSwitchToLogs;
  final VoidCallback onOpenRoutingRules;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = controller.status;
    final state = status.state;
    final pipeline = controller.enabledPipeline;
    final mode = controller.derivedMode;

    final (
      String statusLabel,
      Color badgeColor,
      IconData icon,
      String buttonLabel,
    ) = switch (state) {
      VpnConnectionState.connected => (
          '已连接',
          Colors.green,
          Icons.verified_user,
          '断开连接',
        ),
      VpnConnectionState.connecting => (
          '正在连接…',
          colors.primary,
          Icons.sync,
          '取消连接',
        ),
      VpnConnectionState.disconnecting => (
          '正在断开…',
          colors.tertiary,
          Icons.sync_disabled,
          '正在断开…',
        ),
      VpnConnectionState.error => (
          '连接失败',
          colors.error,
          Icons.error_outline,
          '重新连接',
        ),
      VpnConnectionState.disconnected => (
          '未连接',
          colors.outline,
          Icons.shield_outlined,
          '连接 VPN',
        ),
    };

    final errorBanner = controller.transientError ??
        (state == VpnConnectionState.error && status.error.isNotEmpty
            ? status.error
            : null);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Card(
          elevation: 0,
          color: colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
            child: Column(
              children: <Widget>[
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 34, color: badgeColor),
                ),
                const SizedBox(height: 12),
                Text(
                  statusLabel,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  state == VpnConnectionState.connected
                      ? '虚拟 IP: ${status.clientIp} • ${_formatDuration(controller.connectedDuration)}'
                      : (pipeline.isEmpty
                          ? '请先添加并启用至少一个配置'
                          : '当前模式：${mode.label}'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: state == VpnConnectionState.disconnecting ||
                            (!controller.canConnectCurrentMode &&
                                state == VpnConnectionState.disconnected)
                        ? null
                        : controller.toggleConnection,
                    style: FilledButton.styleFrom(
                      backgroundColor: state == VpnConnectionState.connected ||
                              state == VpnConnectionState.connecting
                          ? colors.error
                          : colors.primary,
                    ),
                    icon: Icon(
                      state == VpnConnectionState.connected ||
                              state == VpnConnectionState.connecting
                          ? Icons.power_settings_new
                          : Icons.play_arrow_rounded,
                    ),
                    label: Text(buttonLabel),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (errorBanner != null) ...<Widget>[
          const SizedBox(height: 12),
          Card(
            color: colors.errorContainer,
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: <Widget>[
                  Icon(Icons.warning_amber_rounded,
                      color: colors.onErrorContainer),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      errorBanner,
                      style: TextStyle(color: colors.onErrorContainer),
                    ),
                  ),
                  TextButton(
                    onPressed: onSwitchToLogs,
                    child: const Text('查看日志'),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: <Widget>[
            Text(
              '当前分流链路（从上到下）',
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: onSwitchToProfiles,
              child: const Text('管理 / 排序'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (pipeline.isEmpty)
          Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '尚未启用任何配置',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '支持添加 EasyConnect 与 Clash Meta 配置，按从上到下的顺序叠加分流。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.tonalIcon(
                    onPressed: controller.orderedConfigs.isEmpty
                        ? onAddConfig
                        : onSwitchToProfiles,
                    icon: Icon(
                      controller.orderedConfigs.isEmpty ? Icons.add : Icons.tune,
                    ),
                    label: Text(
                      controller.orderedConfigs.isEmpty ? '添加配置' : '前往启用配置',
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < pipeline.length; i++) ...<Widget>[
                    ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 14,
                        child: Text('${i + 1}', style: const TextStyle(fontSize: 12)),
                      ),
                      title: Text(pipeline[i].displayName),
                      subtitle: Text(
                        '${pipeline[i].type.label} • ${pipeline[i].subtitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Chip(
                        label: Text(
                          pipeline[i].type == ConfigType.clash ? '代理分流' : '内网VPN',
                          style: const TextStyle(fontSize: 11),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    const Icon(Icons.arrow_downward, size: 16),
                  ],
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: colors.surfaceContainerHighest,
                      child: const Icon(Icons.public, size: 16),
                    ),
                    title: const Text('DIRECT 直连兜底'),
                    subtitle: Text(
                      mode == VpnMode.dual
                          ? (controller.derivedEasyConnectFirst
                              ? 'EasyConnect 先匹配，其余走 Clash / 直连'
                              : 'Clash 优先分流，直连流量再经由 EasyConnect 规则分流')
                          : '未命中以上规则的流量直接连接',
                    ),
                    trailing: mode == VpnMode.dual
                        ? TextButton(
                            onPressed: onOpenRoutingRules,
                            child: const Text('规则'),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  static String _formatDuration(Duration duration) {
    final hours = duration.inHours.toString().padLeft(2, '0');
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$hours:$minutes:$seconds';
  }
}

class _ProfilesTab extends StatelessWidget {
  const _ProfilesTab({
    required this.controller,
    required this.onToggleEntry,
    required this.onEditEntry,
    required this.onDeleteEntry,
    required this.onRefreshClash,
    required this.onOpenRoutingRules,
    required this.onAddConfig,
  });

  final VpnController controller;
  final Future<void> Function(ConfigEntry entry, bool enabled) onToggleEntry;
  final ValueChanged<ConfigEntry> onEditEntry;
  final Future<void> Function(ConfigEntry entry) onDeleteEntry;
  final Future<void> Function(ClashProfile profile) onRefreshClash;
  final VoidCallback onOpenRoutingRules;
  final VoidCallback onAddConfig;

  @override
  Widget build(BuildContext context) {
    final entries = controller.orderedConfigs;
    final locked = controller.status.state == VpnConnectionState.connected ||
        controller.status.state.isBusy;

    var enabledSeq = 0;
    final enabledOrderMap = <String, int>{};
    for (final entry in entries) {
      if (entry.enabled) {
        enabledSeq += 1;
        enabledOrderMap[entry.key] = enabledSeq;
      }
    }

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: ListTile(
              leading: const Icon(Icons.alt_route),
              title: const Text('叠加分流说明与自定义规则'),
              subtitle: const Text(
                '开启多个配置并拖动排序，流量将按列表从上到下依次分流',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: onOpenRoutingRules,
            ),
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.layers_outlined,
                          size: 56,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                        const SizedBox(height: 12),
                        const Text('暂无任何配置'),
                        const SizedBox(height: 6),
                        Text(
                          '点击下方“添加配置”选择 EasyConnect 或 Clash Meta',
                          style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: onAddConfig,
                          icon: const Icon(Icons.add),
                          label: const Text('添加配置'),
                        ),
                      ],
                    ),
                  ),
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  buildDefaultDragHandles: !locked,
                  itemCount: entries.length,
                  onReorderItem: locked
                      ? (_, _) {}
                      : (oldIdx, newIdx) =>
                          controller.reorderConfigs(oldIdx, newIdx),
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final orderNo = enabledOrderMap[entry.key];
                    final clashProfile = entry.clashProfile;
                    final isUpdating = clashProfile != null &&
                        controller.isUpdatingClash(clashProfile.id);

                    return Card(
                      key: ValueKey<String>(entry.key),
                      margin: const EdgeInsets.only(bottom: 8),
                      elevation: 0,
                      color: entry.enabled
                          ? Theme.of(context)
                              .colorScheme
                              .primaryContainer
                              .withValues(alpha: 0.42)
                          : Theme.of(context).colorScheme.surfaceContainerLow,
                      child: ListTile(
                        contentPadding:
                            const EdgeInsets.fromLTRB(12, 4, 4, 4),
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              Icons.drag_handle,
                              color: locked
                                  ? Theme.of(context).disabledColor
                                  : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: entry.enabled
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                              foregroundColor: entry.enabled
                                  ? Theme.of(context).colorScheme.onPrimary
                                  : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                              child: Text(
                                orderNo != null ? '#$orderNo' : '-',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                        title: Row(
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: entry.type == ConfigType.clash
                                    ? Colors.indigo.withValues(alpha: 0.14)
                                    : Colors.teal.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                entry.type == ConfigType.clash
                                    ? 'Clash'
                                    : 'EasyConnect',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: entry.type == ConfigType.clash
                                      ? Colors.indigo
                                      : Colors.teal,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                entry.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          entry.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (clashProfile != null &&
                                clashProfile.subscriptionUrl.isNotEmpty)
                              isUpdating
                                  ? const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    )
                                  : IconButton(
                                      tooltip: '更新订阅',
                                      onPressed: () =>
                                          onRefreshClash(clashProfile),
                                      icon: const Icon(Icons.sync, size: 20),
                                    ),
                            Switch(
                              value: entry.enabled,
                              onChanged: locked
                                  ? null
                                  : (value) => onToggleEntry(entry, value),
                            ),
                            PopupMenuButton<String>(
                              enabled: !locked,
                              onSelected: (action) {
                                if (action == 'edit') {
                                  onEditEntry(entry);
                                } else if (action == 'delete') {
                                  onDeleteEntry(entry);
                                }
                              },
                              itemBuilder: (_) => const <PopupMenuEntry<String>>[
                                PopupMenuItem<String>(
                                  value: 'edit',
                                  child: Text('编辑'),
                                ),
                                PopupMenuItem<String>(
                                  value: 'delete',
                                  child: Text('删除'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _LogsTab extends StatelessWidget {
  const _LogsTab({required this.controller});

  final VpnController controller;

  @override
  Widget build(BuildContext context) {
    final logs = controller.status.logs;
    if (logs.isEmpty) {
      return Center(
        child: Text(
          '暂无运行日志\n点击“连接 VPN”后这里将显示认证与双核隧道日志',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: logs.length,
        itemBuilder: (context, index) {
          return SelectableText(
            logs[index],
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              height: 1.4,
            ),
          );
        },
      ),
    );
  }
}
