import 'package:material_ui/material_ui.dart';
import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:uuid/uuid.dart';

import '../../models/automation_rule.dart';
import '../../models/drive_account.dart';
import '../../state/app_state.dart';
import '../../utils/formatters.dart';

class AutomationScreen extends StatelessWidget {
  const AutomationScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final rules = appState.rules;
    return Scaffold(
      appBar: AppBar(
        title: const Text('定时自动化'),
        actions: [
          IconButton(
            tooltip: '新建自动化规则',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () => _openRuleEditor(context),
          ),
        ],
      ),
      body: rules.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_mode_rounded,
                      size: 68,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '暂无定时自动化规则',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '可设置定时扫描指定网盘目录（如 /待压缩PDF），在仅 Wi-Fi 环境下自动批量压缩、拆分或合并新上传的 PDF，处理完立即清理缓存。',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => _openRuleEditor(context),
                      icon: const Icon(Icons.add),
                      label: const Text('创建第一条规则'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: rules.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final rule = rules[index];
                final accountName = _accountName(rule.accountId);
                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                rule.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Switch(
                              value: rule.enabled,
                              onChanged: (val) =>
                                  appState.toggleRule(rule.id, val),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(rule.actionType.label),
                            ),
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(rule.intervalLabel),
                            ),
                            if (rule.wifiOnly)
                              const Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text('仅 Wi-Fi'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '网盘：$accountName\n监控：${rule.sourceDir}  →  输出：${rule.overwriteOriginal ? "覆盖原文件" : rule.outputDir}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (rule.lastRunAt != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            '上次运行：${formatDateTime(rule.lastRunAt)} · ${rule.lastSummary ?? ""}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: () => _runNow(context, rule),
                              icon: const Icon(Icons.play_arrow, size: 18),
                              label: const Text('立即运行'),
                            ),
                            TextButton(
                              onPressed: () =>
                                  _openRuleEditor(context, existing: rule),
                              child: const Text('编辑'),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (v) async {
                                if (v == 'reset') {
                                  await appState.resetRuleHistory(rule.id);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('已重置该规则的已处理文件记录'),
                                      ),
                                    );
                                  }
                                } else if (v == 'delete') {
                                  await appState.deleteRule(rule.id);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'reset',
                                  child: Text('重置已处理记录'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('删除规则'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openRuleEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('新建规则'),
      ),
    );
  }

  String _accountName(String accountId) {
    final found = appState.accounts.cast<DriveAccount?>().firstWhere(
      (a) => a?.id == accountId,
      orElse: () => null,
    );
    return found?.name ?? '未知网盘';
  }

  Future<void> _runNow(BuildContext context, AutomationRule rule) async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('正在执行规则「${rule.name}」...')),
    );
    try {
      final summary = await appState.runRuleNow(rule);
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('执行完成：$summary')));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('执行失败：$e')));
    }
  }

  Future<void> _openRuleEditor(
    BuildContext context, {
    AutomationRule? existing,
  }) async {
    if (appState.accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在「网盘」页至少添加一个网盘账号')),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            RuleEditorScreen(appState: appState, existing: existing),
      ),
    );
  }
}

class RuleEditorScreen extends StatefulWidget {
  const RuleEditorScreen({super.key, required this.appState, this.existing});

  final AppState appState;
  final AutomationRule? existing;

  @override
  State<RuleEditorScreen> createState() => _RuleEditorScreenState();
}

class _RuleEditorScreenState extends State<RuleEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _srcDirCtrl;
  late TextEditingController _outDirCtrl;
  late TextEditingController _suffixCtrl;
  late TextEditingController _minSizeCtrl;
  late TextEditingController _chunkCtrl;
  late TextEditingController _rangesCtrl;

  late String _accountId;
  late AutomationActionType _actionType;
  late PdfCompressionPreset _compressPreset;
  late PdfSplitMode _splitMode;
  late int _intervalMinutes;
  late bool _overwriteOriginal;
  late bool _wifiOnly;
  late bool _chargingOnly;

  static const _intervalOptions = <int, String>{
    15: '每 15 分钟',
    60: '每小时',
    360: '每 6 小时',
    720: '每 12 小时',
    1440: '每天',
    10080: '每周',
  };

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _accountId = e?.accountId ?? widget.appState.accounts.first.id;
    _actionType = e?.actionType ?? AutomationActionType.compress;
    _compressPreset = e?.compressPreset ?? widget.appState.defaultPreset;
    _splitMode = e?.splitMode ?? PdfSplitMode.everyN;
    _intervalMinutes = e?.intervalMinutes ?? 60;
    _overwriteOriginal = e?.overwriteOriginal ?? false;
    _wifiOnly = e?.wifiOnly ?? true;
    _chargingOnly = e?.chargingOnly ?? false;

    _nameCtrl = TextEditingController(text: e?.name ?? '每日自动压缩大体积 PDF');
    _srcDirCtrl = TextEditingController(text: e?.sourceDir ?? '/待处理PDF');
    _outDirCtrl = TextEditingController(text: e?.outputDir ?? '/已处理PDF');
    _suffixCtrl = TextEditingController(text: e?.outputSuffix ?? '_compressed');
    _minSizeCtrl = TextEditingController(
      text: (e?.minSizeMb ?? 2.0).toString(),
    );
    _chunkCtrl = TextEditingController(
      text: (e?.splitChunkSize ?? 10).toString(),
    );
    _rangesCtrl = TextEditingController(text: e?.splitRanges ?? '1-5');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _srcDirCtrl.dispose();
    _outDirCtrl.dispose();
    _suffixCtrl.dispose();
    _minSizeCtrl.dispose();
    _chunkCtrl.dispose();
    _rangesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final rule = AutomationRule(
      id: widget.existing?.id ?? const Uuid().v4(),
      name: _nameCtrl.text.trim(),
      accountId: _accountId,
      sourceDir: normalizeRemotePath(_srcDirCtrl.text),
      outputDir: normalizeRemotePath(_outDirCtrl.text),
      actionType: _actionType,
      enabled: widget.existing?.enabled ?? true,
      compressPreset: _compressPreset,
      splitMode: _splitMode,
      splitChunkSize: int.tryParse(_chunkCtrl.text.trim()) ?? 10,
      splitRanges: _rangesCtrl.text.trim(),
      minSizeMb: double.tryParse(_minSizeCtrl.text.trim()) ?? 0,
      overwriteOriginal: _overwriteOriginal,
      outputSuffix: _suffixCtrl.text.trim(),
      intervalMinutes: _intervalMinutes,
      wifiOnly: _wifiOnly,
      chargingOnly: _chargingOnly,
      lastRunAt: widget.existing?.lastRunAt,
      lastSummary: widget.existing?.lastSummary,
    );
    await widget.appState.saveRule(rule);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? '新建自动化规则' : '编辑自动化规则'),
        actions: [
          TextButton(onPressed: _save, child: const Text('保存')),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: '规则名称',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? '请输入名称' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _accountId,
              decoration: const InputDecoration(
                labelText: '目标网盘',
                border: OutlineInputBorder(),
              ),
              items: widget.appState.accounts
                  .map(
                    (a) => DropdownMenuItem(value: a.id, child: Text(a.name)),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _accountId = v);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _srcDirCtrl,
              decoration: const InputDecoration(
                labelText: '监控来源目录',
                hintText: '/百度网盘/扫描件',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<AutomationActionType>(
              initialValue: _actionType,
              decoration: const InputDecoration(
                labelText: '自动化动作',
                border: OutlineInputBorder(),
              ),
              items: AutomationActionType.values
                  .map(
                    (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _actionType = v);
              },
            ),
            const SizedBox(height: 12),
            if (_actionType == AutomationActionType.compress) ...[
              DropdownButtonFormField<PdfCompressionPreset>(
                initialValue: _compressPreset,
                decoration: const InputDecoration(
                  labelText: '压缩档位',
                  border: OutlineInputBorder(),
                ),
                items: PdfCompressionPreset.values
                    .map(
                      (p) => DropdownMenuItem(value: p, child: Text(p.label)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _compressPreset = v);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _minSizeCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: '仅压缩大于指定体积的 PDF (MB)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('覆盖原文件'),
                value: _overwriteOriginal,
                onChanged: (v) => setState(() => _overwriteOriginal = v),
              ),
            ],
            if (_actionType == AutomationActionType.split) ...[
              DropdownButtonFormField<PdfSplitMode>(
                initialValue: _splitMode,
                decoration: const InputDecoration(
                  labelText: '拆分方式',
                  border: OutlineInputBorder(),
                ),
                items: PdfSplitMode.values
                    .map(
                      (m) => DropdownMenuItem(value: m, child: Text(m.label)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _splitMode = v);
                },
              ),
              const SizedBox(height: 12),
              if (_splitMode == PdfSplitMode.everyN)
                TextFormField(
                  controller: _chunkCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '每份包含页数',
                    border: OutlineInputBorder(),
                  ),
                ),
              if (_splitMode == PdfSplitMode.ranges ||
                  _splitMode == PdfSplitMode.extractSingle)
                TextFormField(
                  controller: _rangesCtrl,
                  decoration: const InputDecoration(
                    labelText: '页码范围（如 1-5）',
                    border: OutlineInputBorder(),
                  ),
                ),
            ],
            if (!_overwriteOriginal ||
                _actionType != AutomationActionType.compress) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _outDirCtrl,
                decoration: const InputDecoration(
                  labelText: '输出目录',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_actionType == AutomationActionType.compress) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _suffixCtrl,
                  decoration: const InputDecoration(
                    labelText: '输出文件名后缀',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _intervalOptions.containsKey(_intervalMinutes)
                  ? _intervalMinutes
                  : 60,
              decoration: const InputDecoration(
                labelText: '定时扫描周期（WorkManager）',
                border: OutlineInputBorder(),
              ),
              items: _intervalOptions.entries
                  .map(
                    (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _intervalMinutes = v);
              },
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('仅在 Wi-Fi 网络下执行'),
              subtitle: const Text('避免消耗手机蜂窝移动流量'),
              value: _wifiOnly,
              onChanged: (v) => setState(() => _wifiOnly = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('仅在充电时执行'),
              subtitle: const Text('适合大批量扫描件夜间自动压缩'),
              value: _chargingOnly,
              onChanged: (v) => setState(() => _chargingOnly = v),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('保存并启用定时调度'),
            ),
          ],
        ),
      ),
    );
  }
}
