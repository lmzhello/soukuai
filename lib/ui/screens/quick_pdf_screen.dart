import 'dart:io';

import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../models/task_record.dart';
import '../../services/system_file_bridge.dart';
import '../../state/app_state.dart';
import '../../utils/formatters.dart';

class _OutputPdfItem {
  const _OutputPdfItem({
    required this.name,
    required this.localPath,
    required this.sizeBytes,
    this.savedToSystem = false,
  });

  final String name;
  final String localPath;
  final int sizeBytes;
  final bool savedToSystem;

  _OutputPdfItem copyWith({bool? savedToSystem}) => _OutputPdfItem(
    name: name,
    localPath: localPath,
    sizeBytes: sizeBytes,
    savedToSystem: savedToSystem ?? this.savedToSystem,
  );
}

class QuickPdfScreen extends StatefulWidget {
  const QuickPdfScreen({
    super.key,
    required this.appState,
    required this.fileBridge,
    required this.incomingFiles,
    required this.onClearIncoming,
  });

  final AppState appState;
  final SystemFileBridge fileBridge;
  final List<IncomingPdfFile> incomingFiles;
  final VoidCallback onClearIncoming;

  @override
  State<QuickPdfScreen> createState() => _QuickPdfScreenState();
}

class _QuickPdfScreenState extends State<QuickPdfScreen> {
  final List<IncomingPdfFile> _files = [];
  List<_OutputPdfItem> _outputs = [];
  bool _processing = false;
  String _statusText = '';
  String? _summaryText;
  Directory? _currentOutDir;

  @override
  void initState() {
    super.initState();
    _absorbIncoming();
  }

  @override
  void didUpdateWidget(covariant QuickPdfScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.incomingFiles.isNotEmpty) {
      _absorbIncoming();
    }
  }

  void _absorbIncoming() {
    if (widget.incomingFiles.isEmpty) return;
    final incoming = List<IncomingPdfFile>.from(widget.incomingFiles);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _files.addAll(incoming);
        _outputs = [];
        _summaryText = null;
      });
      widget.onClearIncoming();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已载入 ${incoming.length} 个 PDF，可直接压缩、拆分或合并')),
      );
    });
  }

  Future<void> _pickFromSystemCloud() async {
    try {
      final picked = await widget.fileBridge.pickSystemPdfs();
      if (picked.isEmpty || !mounted) return;
      setState(() {
        _files.addAll(picked);
        _outputs = [];
        _summaryText = null;
      });
      await widget.appState.refreshCacheSize();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('选择文件失败：$e')));
    }
  }

  Future<void> _clearWorkspace() async {
    await widget.appState.cacheManager.deleteJobDir(_currentOutDir);
    for (final f in _files) {
      try {
        final file = File(f.localPath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _files.clear();
      _outputs = [];
      _summaryText = null;
      _statusText = '';
      _currentOutDir = null;
    });
    await widget.appState.refreshCacheSize();
  }

  Future<void> _runCompress() async {
    if (_files.isEmpty) return;
    PdfCompressionPreset preset = widget.appState.defaultPreset;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _files.length == 1
                      ? '压缩 ${_files.first.name}'
                      : '批量压缩 ${_files.length} 个 PDF',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                RadioGroup<PdfCompressionPreset>(
                  groupValue: preset,
                  onChanged: (v) {
                    if (v != null) setModalState(() => preset = v);
                  },
                  child: Column(
                    children: PdfCompressionPreset.values
                        .map(
                          (p) => RadioListTile<PdfCompressionPreset>(
                            contentPadding: EdgeInsets.zero,
                            value: p,
                            title: Text(p.label),
                            subtitle: Text(p.description),
                          ),
                        )
                        .toList(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.compress),
                  label: const Text('开始压缩'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.compress,
      title: _files.length == 1
          ? '快捷压缩 ${_files.first.name}'
          : '快捷批量压缩 ${_files.length} 个 PDF',
      action: (outDir) async {
        int totalIn = 0;
        int totalOut = 0;
        final outs = <_OutputPdfItem>[];
        for (int i = 0; i < _files.length; i++) {
          final f = _files[i];
          setState(() {
            _statusText = '正在压缩 (${i + 1}/${_files.length})：${f.name}...';
          });
          final outName = '${stripPdfExtension(f.name)}_compressed.pdf';
          final outPath = p.join(outDir.path, '${i}_$outName');
          final res = await widget.appState.pdfEngine.compressPdf(
            inputPath: f.localPath,
            outputPath: outPath,
            preset: preset,
          );
          totalIn += res.originalBytes;
          totalOut += res.compressedBytes;
          outs.add(
            _OutputPdfItem(
              name: outName,
              localPath: res.outputPath,
              sizeBytes: res.compressedBytes,
            ),
          );
        }
        final ratio = totalIn > 0 ? (totalIn - totalOut) / totalIn : 0.0;
        final summary =
            '压缩完成：${formatBytes(totalIn)} → ${formatBytes(totalOut)}（节省 ${formatPercent(ratio)}）';
        return (outs, totalIn, totalOut, summary);
      },
    );
  }

  Future<void> _runSplit() async {
    if (_files.length != 1) return;
    final target = _files.first;
    PdfSplitMode mode = PdfSplitMode.ranges;
    final rangesCtrl = TextEditingController(text: '1-3, 4-6');
    final chunkCtrl = TextEditingController(text: '5');

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final inset = MediaQuery.of(ctx).viewInsets.bottom;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + inset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '拆分 ${target.name}',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<PdfSplitMode>(
                    initialValue: mode,
                    decoration: const InputDecoration(
                      labelText: '拆分方式',
                      border: OutlineInputBorder(),
                    ),
                    items: PdfSplitMode.values
                        .map(
                          (m) =>
                              DropdownMenuItem(value: m, child: Text(m.label)),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => mode = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  if (mode == PdfSplitMode.ranges ||
                      mode == PdfSplitMode.extractSingle)
                    TextField(
                      controller: rangesCtrl,
                      decoration: const InputDecoration(
                        labelText: '页码范围（如 1-3, 5, 7-9）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  if (mode == PdfSplitMode.everyN)
                    TextField(
                      controller: chunkCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: '每份包含页数',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.call_split),
                    label: const Text('开始拆分'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.split,
      title: '快捷拆分 ${target.name}',
      action: (outDir) async {
        setState(() => _statusText = '正在拆分 ${target.name}...');
        final res = await widget.appState.pdfEngine.splitPdf(
          inputPath: target.localPath,
          outputDir: outDir.path,
          baseName: stripPdfExtension(target.name),
          mode: mode,
          ranges: rangesCtrl.text.trim(),
          chunkSize: int.tryParse(chunkCtrl.text.trim()) ?? 5,
        );
        int totalOut = 0;
        final outs = <_OutputPdfItem>[];
        for (final path in res.outputPaths) {
          final size = await File(path).length();
          totalOut += size;
          outs.add(
            _OutputPdfItem(
              name: p.basename(path),
              localPath: path,
              sizeBytes: size,
            ),
          );
        }
        final summary =
            '拆分完成：源文档共 ${res.totalPages} 页，生成 ${outs.length} 个 PDF 文件';
        return (outs, target.sizeBytes, totalOut, summary);
      },
    );
  }

  Future<void> _runMerge() async {
    if (_files.length < 2) return;
    final nameCtrl = TextEditingController(
      text: 'merged_${DateTime.now().millisecondsSinceEpoch}.pdf',
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('合并 ${_files.length} 个 PDF'),
        content: TextField(
          controller: nameCtrl,
          decoration: const InputDecoration(
            labelText: '合并后文件名',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('开始合并'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final rawName = nameCtrl.text.trim();
    final safeName = rawName.isEmpty
        ? 'merged.pdf'
        : (rawName.toLowerCase().endsWith('.pdf') ? rawName : '$rawName.pdf');

    await _executeLocalJob(
      opType: TaskOperationType.merge,
      title: '快捷合并 ${_files.length} 个 PDF',
      action: (outDir) async {
        setState(() => _statusText = '正在无损合并 ${_files.length} 个文档...');
        final outPath = p.join(outDir.path, safeName);
        final res = await widget.appState.pdfEngine.mergePdfs(
          inputPaths: _files.map((e) => e.localPath).toList(),
          outputPath: outPath,
        );
        final totalIn = _files.fold<int>(0, (sum, f) => sum + f.sizeBytes);
        final outs = [
          _OutputPdfItem(
            name: safeName,
            localPath: res.outputPath,
            sizeBytes: res.sizeBytes,
          ),
        ];
        final summary =
            '合并完成：共 ${res.totalPages} 页（${formatBytes(res.sizeBytes)}）';
        return (outs, totalIn, res.sizeBytes, summary);
      },
    );
  }

  Future<void> _executeLocalJob({
    required TaskOperationType opType,
    required String title,
    required Future<(List<_OutputPdfItem>, int, int, String)> Function(
      Directory outDir,
    )
    action,
  }) async {
    setState(() {
      _processing = true;
      _outputs = [];
      _summaryText = null;
    });

    await widget.appState.cacheManager.deleteJobDir(_currentOutDir);
    final jobId = const Uuid().v4();
    final outDir = await widget.appState.cacheManager.createJobDir(
      'quick_$jobId',
    );
    _currentOutDir = outDir;

    try {
      final (outs, inputBytes, outputBytes, summary) = await action(outDir);
      final record = TaskRecord(
        id: jobId,
        title: title,
        operationType: opType,
        accountName: '系统云盘 / 打开方式',
        status: TaskStatus.succeeded,
        progress: 1.0,
        stageMessage: summary,
        inputBytes: inputBytes,
        outputBytes: outputBytes,
        outputPaths: outs.map((e) => e.name).toList(),
        createdAt: DateTime.now(),
        finishedAt: DateTime.now(),
      );
      await widget.appState.storage.prependTask(record);
      await widget.appState.refreshTasksFromDisk();

      if (!mounted) return;
      setState(() {
        _outputs = outs;
        _summaryText = summary;
        _statusText = '';
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('处理失败：$e')));
    } finally {
      if (mounted) setState(() => _processing = false);
      await widget.appState.refreshCacheSize();
    }
  }

  Future<void> _saveOutputToCloud(int index) async {
    final item = _outputs[index];
    try {
      final saved = await widget.fileBridge.saveFileToSystem(
        sourcePath: item.localPath,
        suggestedName: item.name,
      );
      if (!mounted) return;
      if (saved) {
        setState(() {
          _outputs[index] = item.copyWith(savedToSystem: true);
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已保存 ${item.name} 到目标云盘/文件夹')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存失败：$e')));
    }
  }

  Future<void> _shareOutputs(List<_OutputPdfItem> items) async {
    try {
      await widget.fileBridge.shareFiles(items.map((e) => e.localPath).toList());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('分享失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('快捷 PDF 处理'),
        actions: [
          if (_files.isNotEmpty || _outputs.isNotEmpty)
            IconButton(
              tooltip: '清空并释放缓存',
              icon: const Icon(Icons.cleaning_services_outlined),
              onPressed: _processing ? null : _clearWorkspace,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: cs.primaryContainer.withValues(alpha: 0.35),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.bolt_rounded, color: cs.primary),
                      const SizedBox(width: 8),
                      Text(
                        '免配置 · 直接从你的网盘打开',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '• 在 Google Drive / 百度 / 阿里 / 夸克 / 微信中点 PDF 的「打开方式」或「分享」→ 选 CloudPDF Pilot。\n'
                    '• 或直接点下方按钮，免登录调起系统文件器选择手机里已登录的 Google Drive 云盘 PDF。',
                    style: TextStyle(fontSize: 13, height: 1.45),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _processing ? null : _pickFromSystemCloud,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: Text(
                        _files.isEmpty
                            ? '从 Google Drive / 系统文件选择 PDF'
                            : '继续添加更多 PDF（用于批量/合并）',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_processing) ...[
            const SizedBox(height: 16),
            Card(
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LinearProgressIndicator(),
                    const SizedBox(height: 10),
                    Text(_statusText.isEmpty ? '正在处理 PDF...' : _statusText),
                  ],
                ),
              ),
            ),
          ],
          if (_files.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  '待处理文件 (${_files.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                if (_files.length >= 2)
                  Text(
                    '可长按拖动排序',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: cs.outlineVariant),
              ),
              child: ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _files.length,
                onReorderItem: (oldIdx, newIdx) {
                  setState(() {
                    final moved = _files.removeAt(oldIdx);
                    _files.insert(newIdx, moved);
                  });
                },
                itemBuilder: (_, idx) {
                  final f = _files[idx];
                  return ListTile(
                    key: ValueKey('${f.localPath}_$idx'),
                    leading: const Icon(
                      Icons.picture_as_pdf_rounded,
                      color: Colors.redAccent,
                    ),
                    title: Text(
                      f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(formatBytes(f.sizeBytes)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_files.length >= 2)
                          const Icon(Icons.drag_handle, size: 20),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: _processing
                              ? null
                              : () => setState(() => _files.removeAt(idx)),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _processing ? null : _runCompress,
                    icon: const Icon(Icons.compress, size: 18),
                    label: Text(_files.length > 1 ? '批量压缩' : '压缩'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: (_processing || _files.length != 1)
                        ? null
                        : _runSplit,
                    icon: const Icon(Icons.call_split, size: 18),
                    label: const Text('拆分'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: (_processing || _files.length < 2)
                        ? null
                        : _runMerge,
                    icon: const Icon(Icons.merge_type, size: 18),
                    label: const Text('合并'),
                  ),
                ),
              ],
            ),
          ],
          if (_outputs.isNotEmpty) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.check_circle, color: Colors.green),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _summaryText ?? '处理完成',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Colors.green.shade800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ...List.generate(_outputs.length, (idx) {
                    final item = _outputs[idx];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: const Icon(
                        Icons.picture_as_pdf,
                        color: Colors.green,
                      ),
                      title: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${formatBytes(item.sizeBytes)}${item.savedToSystem ? " · 已存回云盘" : ""}',
                      ),
                      trailing: FilledButton.tonal(
                        onPressed: () => _saveOutputToCloud(idx),
                        child: const Text('存回云盘'),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _shareOutputs(_outputs),
                          icon: const Icon(Icons.share_outlined, size: 18),
                          label: Text(
                            _outputs.length > 1
                                ? '全部分享回网盘 (${_outputs.length})'
                                : '分享回网盘 / 微信',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _clearWorkspace,
                        child: const Text('完成并清缓存'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
