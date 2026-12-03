import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controllers/vpn_controller.dart';
import '../models/vpn_profile.dart';
import '../models/vpn_status.dart';
import 'profile_editor_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller});

  final VpnController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _currentTab = 0;

  Future<void> _openEditor([VpnProfile? existing]) async {
    final result = await Navigator.of(context).push<VpnProfile>(
      MaterialPageRoute<VpnProfile>(
        builder: (_) => ProfileEditorPage(initialProfile: existing),
      ),
    );
    if (result != null) {
      await widget.controller.saveProfile(result);
      await widget.controller.selectProfile(result.id);
    }
  }

  Future<void> _confirmDelete(VpnProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除配置'),
        content: Text('确定要删除「${profile.displayName}」吗？'),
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
    if (confirmed == true) {
      await widget.controller.deleteProfile(profile.id);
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
              if (_currentTab == 2) ...<Widget>[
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
                onAddProfile: () => _openEditor(),
                onEditProfile: _openEditor,
                onSwitchToProfiles: () => setState(() => _currentTab = 1),
                onSwitchToLogs: () => setState(() => _currentTab = 2),
              ),
              _ProfilesTab(
                controller: widget.controller,
                onAddProfile: () => _openEditor(),
                onEditProfile: _openEditor,
                onDeleteProfile: _confirmDelete,
              ),
              _LogsTab(controller: widget.controller),
            ],
          ),
          floatingActionButton: _currentTab == 1
              ? FloatingActionButton.extended(
                  onPressed: () => _openEditor(),
                  icon: const Icon(Icons.add),
                  label: const Text('添加配置'),
                )
              : null,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _currentTab,
            onDestinationSelected: (index) {
              setState(() => _currentTab = index);
              if (index == 2) {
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
    required this.onAddProfile,
    required this.onEditProfile,
    required this.onSwitchToProfiles,
    required this.onSwitchToLogs,
  });

  final VpnController controller;
  final VoidCallback onAddProfile;
  final ValueChanged<VpnProfile> onEditProfile;
  final VoidCallback onSwitchToProfiles;
  final VoidCallback onSwitchToLogs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = controller.status;
    final profile = controller.activeProfile;
    final state = status.state;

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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              children: <Widget>[
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 36, color: badgeColor),
                ),
                const SizedBox(height: 14),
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
                      : (status.server.isNotEmpty
                          ? status.server
                          : '核心内核：zju-connect (EasyConnect)'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: state == VpnConnectionState.disconnecting ||
                            (profile == null &&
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
        Text(
          '当前服务器配置',
          style: theme.textTheme.titleSmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        if (profile == null)
          Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '尚未配置 EasyConnect 服务器',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '添加服务器地址、端口及账号密码后即可一键启动系统 VPN 连接。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.tonalIcon(
                    onPressed: onAddProfile,
                    icon: const Icon(Icons.add),
                    label: const Text('添加服务器配置'),
                  ),
                ],
              ),
            ),
          )
        else
          Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: const CircleAvatar(
                child: Icon(Icons.dns_outlined),
              ),
              title: Text(profile.displayName),
              subtitle: Text(
                '${profile.normalizedServer}\n账号: ${profile.username}',
              ),
              isThreeLine: true,
              trailing: Wrap(
                spacing: 4,
                children: <Widget>[
                  IconButton(
                    tooltip: '编辑当前配置',
                    onPressed: state.isBusy ||
                            state == VpnConnectionState.connected
                        ? null
                        : () => onEditProfile(profile),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: '切换其他配置',
                    onPressed: onSwitchToProfiles,
                    icon: const Icon(Icons.swap_horiz),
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
    required this.onAddProfile,
    required this.onEditProfile,
    required this.onDeleteProfile,
  });

  final VpnController controller;
  final VoidCallback onAddProfile;
  final ValueChanged<VpnProfile> onEditProfile;
  final ValueChanged<VpnProfile> onDeleteProfile;

  @override
  Widget build(BuildContext context) {
    final profiles = controller.profiles;
    final activeId = controller.activeProfile?.id;
    final locked = controller.status.state == VpnConnectionState.connected ||
        controller.status.state.isBusy;

    if (profiles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.dns_outlined,
                size: 56,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 12),
              const Text('暂无服务器配置'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onAddProfile,
                icon: const Icon(Icons.add),
                label: const Text('新建配置'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: profiles.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final profile = profiles[index];
        final isSelected = profile.id == activeId;
        return Card(
          elevation: 0,
          color: isSelected
              ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.45)
              : Theme.of(context).colorScheme.surfaceContainerLow,
          child: ListTile(
            onTap: locked ? null : () => controller.selectProfile(profile.id),
            leading: Icon(
              isSelected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: isSelected ? Theme.of(context).colorScheme.primary : null,
            ),
            title: Text(profile.displayName),
            subtitle: Text('${profile.normalizedServer} • ${profile.username}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: '编辑',
                  onPressed: locked ? null : () => onEditProfile(profile),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: '删除',
                  onPressed: locked ? null : () => onDeleteProfile(profile),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        );
      },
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
          '暂无运行日志\n点击“连接 VPN”后这里将显示认证与隧道日志',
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
