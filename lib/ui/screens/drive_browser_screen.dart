import 'package:material_ui/material_ui.dart';
import 'package:local_pdf_engine/local_pdf_engine.dart';

import '../../models/drive_account.dart';
import '../../models/remote_file.dart';
import '../../state/app_state.dart';
import '../../utils/formatters.dart';

class DriveBrowserScreen extends StatefulWidget {
  const DriveBrowserScreen({
    super.key,
    required this.appState,
    required this.account,
  });

  final AppState appState;
  final DriveAccount account;

  @override
  State<DriveBrowserScreen> createState() => _DriveBrowserScreenState();
}

class _DriveBrowserScreenState extends State<DriveBrowserScreen> {
  late String _currentPath;
  List<RemoteFile> _entries = [];
  bool _loading = true;
  String? _error;
  bool _pdfOnly = false;
  String _searchQuery = '';
  final Set<String> _selectedPaths = {};

  @override
  void initState() {
    super.initState();
    _currentPath = normalizeRemotePath(widget.account.rootPath);
    _loadDir();
  }

  Future<void> _loadDir() async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedPaths.clear();
    });
    try {
      final list = await widget.appState.listRemoteDir(
        widget.account,
        _currentPath,
      );
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  List<RemoteFile> get _visibleEntries {
    return _entries.where((e) {
      if (_pdfOnly && !e.isDirectory && !e.isPdf) return false;
      if (_searchQuery.isNotEmpty &&
          !e.name.toLowerCase().contains(_searchQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
  }

  List<RemoteFile> get _selectedPdfFiles {
    return _entries
        .where((e) => e.isPdf && _selectedPaths.contains(e.path))
        .toList();
  }

  void _navigateTo(String path) {
    _currentPath = normalizeRemotePath(path);
    _loadDir();
  }

  void _goUp() {
    final parent = parentRemoteDir(_currentPath);
    if (parent != _currentPath) {
      _navigateTo(parent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedPdfFiles;
    final visible = _visibleEntries;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.account.name, style: const TextStyle(fontSize: 16)),
            Text(
              _currentPath,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          if (_currentPath != '/')
            IconButton(
              tooltip: '上级目录',
              icon: const Icon(Icons.arrow_upward),
              onPressed: _goUp,
            ),
          IconButton(
            tooltip: _pdfOnly ? '显示全部文件' : '仅显示 PDF',
            icon: Icon(
              _pdfOnly ? Icons.filter_alt : Icons.filter_alt_outlined,
              color: _pdfOnly ? Theme.of(context).colorScheme.primary : null,
            ),
            onPressed: () => setState(() => _pdfOnly = !_pdfOnly),
          ),
          IconButton(
            tooltip: '刷新目录',
            icon: const Icon(Icons.refresh),
            onPressed: _loadDir,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                hintText: '搜索当前目录文件名...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (v) => setState(() => _searchQuery = v.trim()),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            size: 48,
                            color: Colors.red,
                          ),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _loadDir,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ),
                  )
                : visible.isEmpty
                ? const Center(child: Text('当前目录没有符合条件的文件'))
                : RefreshIndicator(
                    onRefresh: _loadDir,
                    child: ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final item = visible[index];
                        final isSelected = _selectedPaths.contains(item.path);
                        return ListTile(
                          leading: item.isDirectory
                              ? const Icon(
                                  Icons.folder_rounded,
                                  color: Colors.amber,
                                  size: 32,
                                )
                              : Icon(
                                  item.isPdf
                                      ? Icons.picture_as_pdf_rounded
                                      : Icons.insert_drive_file_outlined,
                                  color: item.isPdf ? Colors.redAccent : null,
                                  size: 30,
                                ),
                          title: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            item.isDirectory
                                ? '文件夹'
                                : '${formatBytes(item.sizeBytes)} · ${formatDateTime(item.modifiedAt)}',
                          ),
                          trailing: item.isPdf
                              ? Checkbox(
                                  value: isSelected,
                                  onChanged: (checked) {
                                    setState(() {
                                      if (checked == true) {
                                        _selectedPaths.add(item.path);
                                      } else {
                                        _selectedPaths.remove(item.path);
                                      }
                                    });
                                  },
                                )
                              : item.isDirectory
                              ? const Icon(Icons.chevron_right)
                              : null,
                          onTap: () {
                            if (item.isDirectory) {
                              _navigateTo(item.path);
                            } else if (item.isPdf) {
                              if (_selectedPaths.isNotEmpty) {
                                setState(() {
                                  if (isSelected) {
                                    _selectedPaths.remove(item.path);
                                  } else {
                                    _selectedPaths.add(item.path);
                                  }
                                });
                              } else {
                                _showSinglePdfActions(item);
                              }
                            }
                          },
                          onLongPress: item.isPdf
                              ? () {
                                  setState(() {
                                    if (isSelected) {
                                      _selectedPaths.remove(item.path);
                                    } else {
                                      _selectedPaths.add(item.path);
                                    }
                                  });
                                }
                              : null,
                        );
                      },
                    ),
                  ),
          ),
          if (selected.isNotEmpty)
            Material(
              elevation: 8,
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Text(
                        '已选 ${selected.length} 个 PDF',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      FilledButton.tonalIcon(
                        onPressed: () => _openCompressDialog(selected),
                        icon: const Icon(Icons.compress, size: 18),
                        label: const Text('压缩'),
                      ),
                      const SizedBox(width: 8),
                      if (selected.length == 1)
                        FilledButton.tonalIcon(
                          onPressed: () => _openSplitDialog(selected.first),
                          icon: const Icon(Icons.call_split, size: 18),
                          label: const Text('拆分'),
                        )
                      else
                        FilledButton.icon(
                          onPressed: () => _openMergeDialog(selected),
                          icon: const Icon(Icons.merge_type, size: 18),
                          label: const Text('合并'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showSinglePdfActions(RemoteFile file) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(
                Icons.picture_as_pdf_rounded,
                color: Colors.redAccent,
              ),
              title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(formatBytes(file.sizeBytes)),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.compress),
              title: const Text('压缩 PDF'),
              subtitle: const Text('流式拉取 → 压缩 → 回传网盘 → 自动清缓存'),
              onTap: () {
                Navigator.pop(ctx);
                _openCompressDialog([file]);
              },
            ),
            ListTile(
              leading: const Icon(Icons.call_split),
              title: const Text('拆分 PDF'),
              subtitle: const Text('按页码范围、固定页数或逐页拆分为多个 PDF'),
              onTap: () {
                Navigator.pop(ctx);
                _openSplitDialog(file);
              },
            ),
            ListTile(
              leading: const Icon(Icons.checklist),
              title: const Text('进入多选（用于批量压缩或合并）'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _selectedPaths.add(file.path));
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCompressDialog(List<RemoteFile> files) async {
    PdfCompressionPreset preset = widget.appState.defaultPreset;
    bool overwrite = false;
    final suffixCtrl = TextEditingController(text: '_compressed');
    final targetDirCtrl = TextEditingController(text: _currentPath);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final inset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + inset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    files.length == 1
                        ? '压缩 ${files.first.name}'
                        : '批量压缩 ${files.length} 个 PDF',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('直接覆盖网盘原文件'),
                    subtitle: const Text('关闭则保留原文件并生成新文件'),
                    value: overwrite,
                    onChanged: (v) => setModalState(() => overwrite = v),
                  ),
                  if (!overwrite) ...[
                    TextField(
                      controller: targetDirCtrl,
                      decoration: const InputDecoration(
                        labelText: '输出目录',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: suffixCtrl,
                      decoration: const InputDecoration(
                        labelText: '输出文件名后缀',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('开始云端压缩'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;
    _runAndNotify(
      () => widget.appState.runCompress(
        account: widget.account,
        files: files,
        preset: preset,
        overwriteOriginal: overwrite,
        targetDir: overwrite ? null : targetDirCtrl.text.trim(),
        suffix: suffixCtrl.text.trim(),
      ),
    );
  }

  Future<void> _openSplitDialog(RemoteFile file) async {
    PdfSplitMode mode = PdfSplitMode.ranges;
    final rangesCtrl = TextEditingController(text: '1-3, 4-6');
    final chunkCtrl = TextEditingController(text: '5');
    final targetDirCtrl = TextEditingController(text: _currentPath);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final inset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + inset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '拆分 ${file.name}',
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
                        labelText: '页码范围（例如 1-3, 5, 7-9）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  if (mode == PdfSplitMode.everyN)
                    TextField(
                      controller: chunkCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: '每个文件包含页数',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: targetDirCtrl,
                    decoration: const InputDecoration(
                      labelText: '输出目录',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.call_split),
                    label: const Text('开始拆分并回传'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;
    _runAndNotify(
      () => widget.appState.runSplit(
        account: widget.account,
        file: file,
        mode: mode,
        ranges: rangesCtrl.text.trim(),
        chunkSize: int.tryParse(chunkCtrl.text.trim()) ?? 5,
        targetDir: targetDirCtrl.text.trim(),
      ),
    );
  }

  Future<void> _openMergeDialog(List<RemoteFile> initialFiles) async {
    final ordered = List<RemoteFile>.from(initialFiles);
    final outNameCtrl = TextEditingController(
      text: 'merged_${DateTime.now().millisecondsSinceEpoch}.pdf',
    );
    final targetDirCtrl = TextEditingController(text: _currentPath);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final inset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + inset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '合并 ${ordered.length} 个 PDF（可长按拖动排序）',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    itemCount: ordered.length,
                    onReorderItem: (oldIdx, newIdx) {
                      setModalState(() {
                        final moved = ordered.removeAt(oldIdx);
                        ordered.insert(newIdx, moved);
                      });
                    },
                    itemBuilder: (_, idx) {
                      final f = ordered[idx];
                      return ListTile(
                        key: ValueKey(f.path),
                        dense: true,
                        leading: Text('${idx + 1}.'),
                        title: Text(
                          f.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.drag_handle),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: outNameCtrl,
                  decoration: const InputDecoration(
                    labelText: '合并后文件名',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: targetDirCtrl,
                  decoration: const InputDecoration(
                    labelText: '输出目录',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.merge_type),
                  label: const Text('开始合并并回传'),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;
    _runAndNotify(
      () => widget.appState.runMerge(
        account: widget.account,
        files: ordered,
        outputFileName: outNameCtrl.text.trim(),
        targetDir: targetDirCtrl.text.trim(),
      ),
    );
  }

  Future<void> _runAndNotify(Future<dynamic> Function() action) async {
    setState(() => _selectedPaths.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('任务已启动，可在「任务」页查看实时进度')),
    );
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('处理完成并已回传网盘，本地临时缓存已清空')),
      );
      await _loadDir();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('处理失败: $e')),
      );
    }
  }
}
