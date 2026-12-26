import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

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
          ? _EmptyDrivesView(
              onAddGoogleDrive: () => _openAccountDialog(
                context,
                initialProvider: DriveProviderPreset.googleDrive,
              ),
              onAddWebDav: () => _openAccountDialog(
                context,
                initialProvider: DriveProviderPreset.openList,
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: accounts.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final account = accounts[index];
                final isGDrive = account.isGoogleDrive;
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
                      backgroundColor: isGDrive
                          ? Colors.green.withValues(alpha: 0.16)
                          : Theme.of(context).colorScheme.primaryContainer,
                      child: Icon(
                        isGDrive
                            ? Icons.add_to_drive_rounded
                            : Icons.cloud_done_outlined,
                        color: isGDrive
                            ? Colors.green.shade700
                            : Theme.of(context).colorScheme.onPrimaryContainer,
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
                          isGDrive
                              ? (account.username.isNotEmpty
                                    ? account.username
                                    : 'Google Drive 官方直连')
                              : account.baseUrl,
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
    DriveProviderPreset? initialProvider,
  }) async {
    final initialSecret = existing != null
        ? await appState.getAccountSecret(existing.id)
        : const DriveSecret();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _AccountEditorSheet(
        appState: appState,
        existing: existing,
        initialProvider:
            existing?.provider ??
            initialProvider ??
            DriveProviderPreset.googleDrive,
        initialSecret: initialSecret,
      ),
    );
  }
}

class _EmptyDrivesView extends StatelessWidget {
  const _EmptyDrivesView({
    required this.onAddGoogleDrive,
    required this.onAddWebDav,
  });

  final VoidCallback onAddGoogleDrive;
  final VoidCallback onAddWebDav;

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
              '支持 Google Drive 官方直连，也支持通过 OpenList / AList / WebDAV 接入百度网盘、阿里云盘、夸克与 OneDrive。',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAddGoogleDrive,
              icon: const Icon(Icons.add_to_drive_rounded),
              label: const Text('直连 Google Drive'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onAddWebDav,
              icon: const Icon(Icons.dns_outlined),
              label: const Text('接入 OpenList / WebDAV'),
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
    required this.initialProvider,
    required this.initialSecret,
  });

  final AppState appState;
  final DriveAccount? existing;
  final DriveProviderPreset initialProvider;
  final DriveSecret initialSecret;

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

  // Google Drive OAuth controllers & state
  late TextEditingController _clientIdCtrl;
  late TextEditingController _clientSecretCtrl;
  late TextEditingController _manualTokenCtrl;
  late DriveSecret _currentSecret;
  String _googleEmail = '';

  bool _authorizing = false;
  bool _testing = false;
  bool _saving = false;
  bool _obscurePwd = true;
  bool _obscureClientSecret = true;
  String? _statusMessage;
  bool _statusSuccess = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _provider = widget.initialProvider;
    _currentSecret = widget.initialSecret;
    _googleEmail = (e?.isGoogleDrive ?? false) ? (e?.username ?? '') : '';

    _nameCtrl = TextEditingController(
      text:
          e?.name ??
          (_provider.isGoogleDrive ? '我的 Google Drive' : '我的 OpenList 网盘'),
    );
    _urlCtrl = TextEditingController(text: e?.baseUrl ?? '');
    _userCtrl = TextEditingController(text: e?.username ?? '');
    _pwdCtrl = TextEditingController(text: _currentSecret.password);
    _rootCtrl = TextEditingController(text: e?.rootPath ?? '/');

    _clientIdCtrl = TextEditingController(text: _currentSecret.oauthClientId);
    _clientSecretCtrl = TextEditingController(
      text: _currentSecret.oauthClientSecret,
    );
    _manualTokenCtrl = TextEditingController(text: _currentSecret.accessToken);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _pwdCtrl.dispose();
    _rootCtrl.dispose();
    _clientIdCtrl.dispose();
    _clientSecretCtrl.dispose();
    _manualTokenCtrl.dispose();
    super.dispose();
  }

  DriveAccount _buildDraftAccount() {
    return DriveAccount(
      id: widget.existing?.id ?? 'draft',
      name: _nameCtrl.text.trim(),
      baseUrl: _provider.isGoogleDrive
          ? 'https://www.googleapis.com/drive/v3'
          : _urlCtrl.text.trim(),
      username: _provider.isGoogleDrive ? _googleEmail : _userCtrl.text.trim(),
      rootPath: _rootCtrl.text.trim().isEmpty ? '/' : _rootCtrl.text.trim(),
      provider: _provider,
    );
  }

  DriveSecret _buildDraftSecret() {
    if (_provider.isGoogleDrive) {
      final manualToken = _manualTokenCtrl.text.trim();
      return _currentSecret.copyWith(
        oauthClientId: _clientIdCtrl.text.trim(),
        oauthClientSecret: _clientSecretCtrl.text.trim(),
        accessToken: manualToken.isNotEmpty
            ? manualToken
            : _currentSecret.accessToken,
      );
    }
    return DriveSecret(password: _pwdCtrl.text);
  }

  Future<void> _authorizeGoogle() async {
    final cid = _clientIdCtrl.text.trim();
    if (cid.isEmpty) {
      setState(() {
        _statusSuccess = false;
        _statusMessage = '请先填写 Google OAuth Client ID（桌面应用类型）';
      });
      return;
    }

    setState(() {
      _authorizing = true;
      _statusMessage = '正在打开浏览器进行 Google 授权，请完成后切回本应用...';
      _statusSuccess = true;
    });

    try {
      final res = await widget.appState.authorizeGoogleDrive(
        clientId: cid,
        clientSecret: _clientSecretCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _currentSecret = res.secret;
        _manualTokenCtrl.text = res.secret.accessToken;
        _googleEmail = res.email;
        if (_nameCtrl.text.trim().isEmpty ||
            _nameCtrl.text.trim() == '我的 Google Drive') {
          if (res.email.isNotEmpty) {
            _nameCtrl.text = 'Google Drive (${res.email.split('@').first})';
          }
        }
        _statusSuccess = true;
        _statusMessage = res.email.isNotEmpty
            ? '授权成功！已登录 ${res.email}，点击「保存配置」即可开始使用。'
            : 'Google Drive 授权成功！点击「保存配置」即可开始使用。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusSuccess = false;
        _statusMessage = e.toString();
      });
    } finally {
      if (mounted) setState(() => _authorizing = false);
    }
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _statusMessage = null;
    });
    try {
      await widget.appState.testAccountConnection(
        _buildDraftAccount(),
        _buildDraftSecret(),
      );
      if (!mounted) return;
      setState(() {
        _statusSuccess = true;
        _statusMessage = '连接成功！可以正常读取网盘目录。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusSuccess = false;
        _statusMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _testing = false);
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final secret = _buildDraftSecret();
    if (_provider.isGoogleDrive &&
        secret.accessToken.isEmpty &&
        secret.refreshToken.isEmpty) {
      setState(() {
        _statusSuccess = false;
        _statusMessage = '请先点击「浏览器一键登录 Google 账号」完成授权（或在下方高级选项粘贴 Token）。';
      });
      return;
    }

    setState(() => _saving = true);
    try {
      final account = _buildDraftAccount();
      await widget.appState.saveAccount(
        existingId: widget.existing?.id,
        name: account.name,
        baseUrl: account.baseUrl,
        username: account.username,
        secret: secret,
        rootPath: account.rootPath,
        provider: _provider,
      );
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openGoogleCloudCredentials() async {
    final uri = Uri.parse('https://console.cloud.google.com/apis/credentials');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isGDrive = _provider.isGoogleDrive;
    final hasGoogleAuth =
        _currentSecret.refreshToken.isNotEmpty ||
        _manualTokenCtrl.text.trim().isNotEmpty;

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
                widget.existing == null ? '接入云端网盘' : '编辑网盘配置',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<DriveProviderPreset>(
                initialValue: _provider,
                decoration: const InputDecoration(
                  labelText: '网盘类型',
                  border: OutlineInputBorder(),
                ),
                items: DriveProviderPreset.values
                    .map(
                      (p) => DropdownMenuItem(value: p, child: Text(p.label)),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val == null) return;
                  setState(() {
                    _provider = val;
                    _statusMessage = null;
                    if (widget.existing == null) {
                      _nameCtrl.text = val.isGoogleDrive
                          ? '我的 Google Drive'
                          : '我的 OpenList 网盘';
                    }
                  });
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
              if (isGDrive) ...[
                TextFormField(
                  controller: _clientIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Google OAuth Client ID（桌面应用类型）',
                    hintText: 'xxxx.apps.googleusercontent.com',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _clientSecretCtrl,
                  obscureText: _obscureClientSecret,
                  decoration: InputDecoration(
                    labelText: 'Client Secret（桌面应用必填）',
                    hintText: 'GOCSPX-...',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureClientSecret
                            ? Icons.visibility_off
                            : Icons.visibility,
                      ),
                      onPressed: () => setState(
                        () => _obscureClientSecret = !_obscureClientSecret,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: _authorizing ? null : _authorizeGoogle,
                  icon: _authorizing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          hasGoogleAuth
                              ? Icons.verified_user_outlined
                              : Icons.login_rounded,
                        ),
                  label: Text(
                    hasGoogleAuth
                        ? '重新授权 Google 账号${_googleEmail.isNotEmpty ? " ($_googleEmail)" : ""}'
                        : '浏览器一键登录 Google 账号',
                  ),
                ),
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text(
                    '如何免费获取 OAuth Client ID？（1 分钟）',
                    style: TextStyle(fontSize: 13),
                  ),
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  children: [
                    const Text(
                      '1. 打开 Google Cloud Console，启用「Google Drive API」。\n'
                      '2. 在「OAuth 同意屏幕」中选择外部，并把你自己的 Gmail 加到「测试用户」。\n'
                      '3. 在「凭据 → 创建凭据 → OAuth 客户端 ID」中选择「桌面应用 (Desktop app)」。\n'
                      '4. 复制生成的客户端 ID 和客户端密钥粘贴到上方，再点「浏览器一键登录」即可（支持自动长期刷新，无需任何服务器）。',
                      style: TextStyle(fontSize: 12.5, height: 1.5),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _openGoogleCloudCredentials,
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('打开 Google Cloud Console'),
                      ),
                    ),
                    const Divider(),
                    TextField(
                      controller: _manualTokenCtrl,
                      decoration: const InputDecoration(
                        labelText: '高级：直接粘贴 Access Token（可选）',
                        hintText: 'ya29....',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ] else ...[
                TextFormField(
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: 'WebDAV 地址',
                    hintText: _provider.defaultUrlHint,
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    if (_provider.isGoogleDrive) return null;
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
                      onPressed: () =>
                          setState(() => _obscurePwd = !_obscurePwd),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _rootCtrl,
                decoration: const InputDecoration(
                  labelText: '初始根目录',
                  hintText: '/',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _statusSuccess
                        ? Colors.green.withValues(alpha: 0.12)
                        : Colors.red.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      color: _statusSuccess ? Colors.green.shade800 : Colors.red,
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
