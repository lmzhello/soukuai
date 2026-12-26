import 'package:material_ui/material_ui.dart';

import '../../models/drive_account.dart';
import '../../state/app_state.dart';
import 'drive_browser_screen.dart';

class DrivesScreen extends StatelessWidget {
  const DrivesScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final accounts = appState.accounts;
    return Scaffold(
      appBar: AppBar(
        title: const Text('云端网盘'),
        actions: [
          IconButton(
            tooltip: '添加网盘',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () => _openAccountDialog(context),
          ),
        ],
      ),
      body: accounts.isEmpty
          ? _EmptyDrivesView(onAdd: () => _openAccountDialog(context))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: accounts.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final account = accounts[index];
                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.primaryContainer,
                      child: Icon(
                        Icons.cloud_done_outlined,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                    title: Text(
                      account.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Text(
                          account.provider.label,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          account.baseUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) async {
                        if (value == 'edit') {
                          await _openAccountDialog(context, existing: account);
                        } else if (value == 'delete') {
                          await _confirmDelete(context, account);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('编辑配置')),
                        PopupMenuItem(value: 'delete', child: Text('删除网盘')),
                      ],
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DriveBrowserScreen(
                            appState: appState,
                            account: account,
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAccountDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('接入网盘'),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    DriveAccount account,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除网盘账号'),
        content: Text('确定删除「${account.name}」吗？关联的定时自动化规则也会一并删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await appState.deleteAccount(account.id);
    }
  }

  Future<void> _openAccountDialog(
    BuildContext context, {
    DriveAccount? existing,
  }) async {
    final initialPwd = existing != null
        ? await appState.getAccountPassword(existing.id)
        : '';
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _AccountEditorSheet(
        appState: appState,
        existing: existing,
        initialPassword: initialPwd,
      ),
    );
  }
}

class _EmptyDrivesView extends StatelessWidget {
  const _EmptyDrivesView({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_queue_rounded, size: 72, color: cs.primary),
            const SizedBox(height: 16),
            Text(
              '接入你的云端网盘',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              '通过 OpenList / AList 或标准 WebDAV，一套配置即可直接浏览并压缩、拆分、合并百度网盘、阿里云盘、夸克、Google Drive 与 OneDrive 中的 PDF 文件。',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('添加第一个网盘'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountEditorSheet extends StatefulWidget {
  const _AccountEditorSheet({
    required this.appState,
    this.existing,
    required this.initialPassword,
  });

  final AppState appState;
  final DriveAccount? existing;
  final String initialPassword;

  @override
  State<_AccountEditorSheet> createState() => _AccountEditorSheetState();
}

class _AccountEditorSheetState extends State<_AccountEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late DriveProviderPreset _provider;
  late TextEditingController _nameCtrl;
  late TextEditingController _urlCtrl;
  late TextEditingController _userCtrl;
  late TextEditingController _pwdCtrl;
  late TextEditingController _rootCtrl;

  bool _testing = false;
  bool _saving = false;
  bool _obscurePwd = true;
  String? _testMessage;
  bool _testSuccess = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _provider = e?.provider ?? DriveProviderPreset.openList;
    _nameCtrl = TextEditingController(text: e?.name ?? '我的 OpenList 网盘');
    _urlCtrl = TextEditingController(text: e?.baseUrl ?? '');
    _userCtrl = TextEditingController(text: e?.username ?? '');
    _pwdCtrl = TextEditingController(text: widget.initialPassword);
    _rootCtrl = TextEditingController(text: e?.rootPath ?? '/');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _pwdCtrl.dispose();
    _rootCtrl.dispose();
    super.dispose();
  }

  DriveAccount _buildDraft() {
    return DriveAccount(
      id: widget.existing?.id ?? 'draft',
      name: _nameCtrl.text.trim(),
      baseUrl: _urlCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      rootPath: _rootCtrl.text.trim().isEmpty ? '/' : _rootCtrl.text.trim(),
      provider: _provider,
    );
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testMessage = null;
    });
    try {
      await widget.appState.testAccountConnection(_buildDraft(), _pwdCtrl.text);
      if (!mounted) return;
      setState(() {
        _testSuccess = true;
        _testMessage = '连接成功！可以正常读取网盘目录。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testSuccess = false;
        _testMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _testing = false);
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.appState.saveAccount(
        existingId: widget.existing?.id,
        name: _nameCtrl.text,
        baseUrl: _urlCtrl.text,
        username: _userCtrl.text,
        password: _pwdCtrl.text,
        rootPath: _rootCtrl.text,
        provider: _provider,
      );
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing == null ? '接入 WebDAV / OpenList 网盘' : '编辑网盘配置',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<DriveProviderPreset>(
                initialValue: _provider,
                decoration: const InputDecoration(
                  labelText: '网盘类型预设',
                  border: OutlineInputBorder(),
                ),
                items: DriveProviderPreset.values
                    .map(
                      (p) => DropdownMenuItem(value: p, child: Text(p.label)),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val == null) return;
                  setState(() => _provider = val);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: '显示名称',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? '请输入名称' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _urlCtrl,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'WebDAV 地址',
                  hintText: _provider.defaultUrlHint,
                  border: const OutlineInputBorder(),
                ),
                validator: (v) {
                  final text = (v ?? '').trim();
                  if (text.isEmpty) return '请输入 WebDAV URL';
                  if (!text.startsWith('http://') &&
                      !text.startsWith('https://')) {
                    return '地址必须以 http:// 或 https:// 开头';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _userCtrl,
                decoration: const InputDecoration(
                  labelText: '用户名（匿名可留空）',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _pwdCtrl,
                obscureText: _obscurePwd,
                decoration: InputDecoration(
                  labelText: '密码 / 应用专用密码',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePwd ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () => setState(() => _obscurePwd = !_obscurePwd),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rootCtrl,
                decoration: const InputDecoration(
                  labelText: '初始根目录',
                  hintText: '/',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_testMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _testSuccess
                        ? Colors.green.withValues(alpha: 0.12)
                        : Colors.red.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _testMessage!,
                    style: TextStyle(
                      color: _testSuccess ? Colors.green.shade800 : Colors.red,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _testing ? null : _testConnection,
                      icon: _testing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wifi_tethering),
                      label: const Text('测试连接'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.check),
                      label: const Text('保存配置'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
