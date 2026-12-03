import 'package:material_ui/material_ui.dart';

import '../controllers/vpn_controller.dart';
import '../models/routing_config.dart';

class RoutingRulesPage extends StatefulWidget {
  const RoutingRulesPage({super.key, required this.controller});

  final VpnController controller;

  @override
  State<RoutingRulesPage> createState() => _RoutingRulesPageState();
}

class _RoutingRulesPageState extends State<RoutingRulesPage> {
  late bool _autoEasyConnectRules;
  late final TextEditingController _rulesController;

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.routingConfig;
    _autoEasyConnectRules = cfg.autoEasyConnectRules;
    _rulesController = TextEditingController(
      text: cfg.customRules.join('\n'),
    );
  }

  @override
  void dispose() {
    _rulesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final parsedRules = _rulesController.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);

    await widget.controller.updateRoutingConfig(
      RoutingConfig(
        autoEasyConnectRules: _autoEasyConnectRules,
        easyConnectFirst: widget.controller.derivedEasyConnectFirst,
        customRules: parsedRules,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('分流规则已保存，重连后生效')),
    );
    Navigator.of(context).pop();
  }

  void _appendSampleRule(String rule) {
    final current = _rulesController.text.trim();
    _rulesController.text = current.isEmpty ? rule : '$current\n$rule';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ecFirst = widget.controller.derivedEasyConnectFirst;
    return Scaffold(
      appBar: AppBar(
        title: const Text('分流规则设置'),
        actions: <Widget>[
          TextButton(
            onPressed: _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Card(
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  title: const Text('自动导入 EasyConnect 服务端资源'),
                  subtitle: const Text('登录后自动把内网 IP/域名规则路由到 EASYCONNECT'),
                  value: _autoEasyConnectRules,
                  onChanged: (v) => setState(() => _autoEasyConnectRules = v),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.swap_vert),
                  title: Text(
                    ecFirst
                        ? '当前链路顺序：EasyConnect 优先 → Clash → DIRECT'
                        : '当前链路顺序：Clash 优先 → 直连分流至 EasyConnect → DIRECT',
                  ),
                  subtitle: const Text('可在「配置」页长按拖动排序，按从上到下顺序分流'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '自定义分流规则（每行一条 Clash 规则，策略可用 EASYCONNECT / DIRECT / 节点组名）',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              ActionChip(
                label: const Text('+ 校内网段 10.0.0.0/8'),
                onPressed: () =>
                    _appendSampleRule('IP-CIDR,10.0.0.0/8,EASYCONNECT,no-resolve'),
              ),
              ActionChip(
                label: const Text('+ 重邮域名 cqupt.edu.cn'),
                onPressed: () =>
                    _appendSampleRule('DOMAIN-SUFFIX,cqupt.edu.cn,EASYCONNECT'),
              ),
              ActionChip(
                label: const Text('+ 教育网 edu.cn'),
                onPressed: () =>
                    _appendSampleRule('DOMAIN-SUFFIX,edu.cn,EASYCONNECT'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _rulesController,
            maxLines: 10,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: const InputDecoration(
              hintText:
                  '例如：\nDOMAIN-SUFFIX,cqupt.edu.cn,EASYCONNECT\nIP-CIDR,172.16.0.0/12,EASYCONNECT,no-resolve',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('保存规则'),
          ),
        ],
      ),
    );
  }
}
