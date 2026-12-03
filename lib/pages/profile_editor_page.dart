import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/vpn_profile.dart';

class ProfileEditorPage extends StatefulWidget {
  const ProfileEditorPage({super.key, this.initialProfile});

  final VpnProfile? initialProfile;

  @override
  State<ProfileEditorPage> createState() => _ProfileEditorPageState();
}

class _ProfileEditorPageState extends State<ProfileEditorPage> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _serverController;
  late final TextEditingController _portController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _dnsController;

  bool _obscurePassword = true;
  bool _debugMode = false;

  bool get _isEditing => widget.initialProfile != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialProfile;
    _nameController = TextEditingController(text: initial?.name ?? '');
    _serverController = TextEditingController(text: initial?.server ?? '');
    _portController = TextEditingController(
      text: (initial?.port ?? 443).toString(),
    );
    _usernameController = TextEditingController(text: initial?.username ?? '');
    _passwordController = TextEditingController(text: initial?.password ?? '');
    _dnsController = TextEditingController(
      text: initial?.dnsServers ?? VpnProfile.defaultDnsServers,
    );
    _debugMode = initial?.debugMode ?? false;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _serverController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _dnsController.dispose();
    super.dispose();
  }

  void _onServerChanged(String value) {
    final cleaned = value
        .trim()
        .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
        .split('/')
        .first;
    final parsed = VpnProfile.splitHostPort(cleaned);
    if (parsed.port != null) {
      _portController.text = parsed.port.toString();
    }
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    var rawServer = _serverController.text.trim();
    rawServer = rawServer.replaceFirst(
      RegExp(r'^https?://', caseSensitive: false),
      '',
    );
    final slashIndex = rawServer.indexOf('/');
    if (slashIndex >= 0) {
      rawServer = rawServer.substring(0, slashIndex);
    }

    final parsed = VpnProfile.splitHostPort(rawServer);
    final port = parsed.port ?? int.tryParse(_portController.text.trim()) ?? 443;

    final profile = VpnProfile(
      id: widget.initialProfile?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: _nameController.text.trim(),
      server: parsed.host,
      port: port,
      username: _usernameController.text.trim(),
      password: _passwordController.text,
      dnsServers: _dnsController.text.trim().isEmpty
          ? VpnProfile.defaultDnsServers
          : _dnsController.text.trim(),
      debugMode: _debugMode,
    );

    Navigator.of(context).pop(profile);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑服务器配置' : '新建服务器配置'),
        actions: <Widget>[
          TextButton(
            onPressed: _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '配置名称（可选）',
                hintText: '例如：学校 VPN / 公司内网',
                prefixIcon: Icon(Icons.label_outline),
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _serverController,
                    onChanged: _onServerChanged,
                    decoration: const InputDecoration(
                      labelText: '服务器地址 *',
                      hintText: 'vpn.example.com',
                      prefixIcon: Icon(Icons.dns_outlined),
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty) {
                        return '请输入服务器地址';
                      }
                      final probe = VpnProfile(
                        id: 'probe',
                        name: '',
                        server: trimmed,
                        port: 443,
                        username: '',
                        password: '',
                      );
                      if (probe.normalizedServer.isEmpty) {
                        return '服务器地址格式无效';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 1,
                  child: TextFormField(
                    controller: _portController,
                    decoration: const InputDecoration(
                      labelText: '端口 *',
                      hintText: '443',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final p = int.tryParse(value?.trim() ?? '');
                      if (p == null || p < 1 || p > 65535) {
                        return '无效端口';
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _usernameController,
              decoration: const InputDecoration(
                labelText: '账号 *',
                hintText: '请输入 VPN 登录用户名',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
              validator: (value) {
                if ((value?.trim() ?? '').isEmpty) {
                  return '请输入账号';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: '密码 *',
                hintText: '请输入 VPN 登录密码',
                prefixIcon: const Icon(Icons.lock_outline),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              validator: (value) {
                if ((value ?? '').isEmpty) {
                  return '请输入密码';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('高级设置'),
              subtitle: const Text('自定义 DNS 与调试日志'),
              children: <Widget>[
                const SizedBox(height: 8),
                TextFormField(
                  controller: _dnsController,
                  decoration: const InputDecoration(
                    labelText: 'TUN DNS 服务器',
                    hintText: VpnProfile.defaultDnsServers,
                    helperText: '多个 IPv4 地址请用英文逗号分隔',
                    prefixIcon: Icon(Icons.public_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用 zju-connect 调试日志'),
                  subtitle: const Text('连接排障时可开启（会在 Logcat 输出详细信息）'),
                  value: _debugMode,
                  onChanged: (value) => setState(() => _debugMode = value),
                ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('保存配置'),
            ),
          ],
        ),
      ),
    );
  }
}
