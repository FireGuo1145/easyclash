import 'package:material_ui/material_ui.dart';

import '../models/clash_profile.dart';
import '../services/clash_subscription_service.dart';
import '../services/vpn_platform_service.dart';

class ClashProfileEditorPage extends StatefulWidget {
  const ClashProfileEditorPage({super.key, this.initialProfile});

  final ClashProfile? initialProfile;

  @override
  State<ClashProfileEditorPage> createState() => _ClashProfileEditorPageState();
}

class _ClashProfileEditorPageState extends State<ClashProfileEditorPage> {
  final _formKey = GlobalKey<FormState>();
  final _subscriptionService = ClashSubscriptionService();
  final _platformService = VpnPlatformService();

  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _yamlController;

  bool _fetching = false;
  String _userInfo = '';
  int _lastUpdatedMs = 0;

  bool get _isEditing => widget.initialProfile != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialProfile;
    _nameController = TextEditingController(text: initial?.name ?? '');
    _urlController = TextEditingController(text: initial?.subscriptionUrl ?? '');
    _yamlController = TextEditingController(text: initial?.rawYaml ?? '');
    _userInfo = initial?.userInfo ?? '';
    _lastUpdatedMs = initial?.lastUpdatedMs ?? 0;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _yamlController.dispose();
    super.dispose();
  }

  Future<void> _fetchFromUrl() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先填写订阅链接')),
      );
      return;
    }

    setState(() => _fetching = true);
    try {
      final result = await _subscriptionService.fetchSubscription(url);
      if (!mounted) return;
      setState(() {
        _yamlController.text = result.yaml;
        _userInfo = result.userInfo;
        _lastUpdatedMs = DateTime.now().millisecondsSinceEpoch;
        if (_nameController.text.trim().isEmpty &&
            (result.suggestedName?.isNotEmpty ?? false)) {
          _nameController.text = result.suggestedName!;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('订阅拉取成功')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('拉取失败: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _fetching = false);
      }
    }
  }

  Future<void> _pickLocalFile() async {
    try {
      final picked = await _platformService.pickClashConfigFile();
      if (picked == null || !mounted) return;
      setState(() {
        _yamlController.text = picked.content;
        _lastUpdatedMs = DateTime.now().millisecondsSinceEpoch;
        if (_nameController.text.trim().isEmpty && picked.name.trim().isNotEmpty) {
          _nameController.text = picked.name.trim();
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导入配置文件: ${picked.name}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入文件失败: $e')),
      );
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final url = _urlController.text.trim();
    var yaml = _yamlController.text;
    var userInfo = _userInfo;
    var lastUpdatedMs = _lastUpdatedMs;

    if (yaml.trim().isEmpty && url.isNotEmpty) {
      setState(() => _fetching = true);
      try {
        final result = await _subscriptionService.fetchSubscription(url);
        yaml = result.yaml;
        userInfo = result.userInfo;
        lastUpdatedMs = DateTime.now().millisecondsSinceEpoch;
        if (_nameController.text.trim().isEmpty &&
            (result.suggestedName?.isNotEmpty ?? false)) {
          _nameController.text = result.suggestedName!;
        }
      } catch (e) {
        if (mounted) {
          setState(() => _fetching = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('拉取订阅失败: $e')),
          );
        }
        return;
      }
      if (mounted) {
        setState(() => _fetching = false);
      }
    }

    if (!mounted) return;

    final profile = ClashProfile(
      id: widget.initialProfile?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: _nameController.text.trim(),
      subscriptionUrl: url,
      rawYaml: yaml,
      lastUpdatedMs: lastUpdatedMs,
      userInfo: userInfo,
    );

    Navigator.of(context).pop(profile);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑 Clash 配置' : '添加 Clash 订阅'),
        actions: <Widget>[
          TextButton(
            onPressed: _fetching ? null : _save,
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
                hintText: '例如：主力订阅 / 机场配置',
                prefixIcon: Icon(Icons.label_outline),
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: 'Clash 订阅链接（推荐）',
                hintText: 'https://example.com/sub?...',
                prefixIcon: const Icon(Icons.link),
                border: const OutlineInputBorder(),
                suffixIcon: _fetching
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        tooltip: '立即拉取订阅',
                        onPressed: _fetchFromUrl,
                        icon: const Icon(Icons.cloud_download_outlined),
                      ),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: _fetching ? null : _pickLocalFile,
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('从本地选择文件'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _fetching ? null : _fetchFromUrl,
                  icon: const Icon(Icons.sync),
                  label: Text(_fetching ? '正在拉取…' : '拉取 / 更新 YAML'),
                ),
              ],
            ),
            if (_userInfo.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                '流量信息: $_userInfo',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _yamlController,
              maxLines: 12,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                labelText: 'Clash YAML 配置内容',
                hintText: '可直接粘贴 Clash Meta YAML，或填写上方订阅链接后点击拉取',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                final hasUrl = _urlController.text.trim().isNotEmpty;
                final hasYaml = (value?.trim() ?? '').isNotEmpty;
                if (!hasUrl && !hasYaml) {
                  return '请填写订阅链接或粘贴 Clash YAML 配置';
                }
                return null;
              },
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _fetching ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('保存 Clash 配置'),
            ),
          ],
        ),
      ),
    );
  }
}
