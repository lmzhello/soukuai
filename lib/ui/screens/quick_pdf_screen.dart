import 'dart:io';

import 'package:flutter/services.dart';
import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../models/task_record.dart';
import '../../services/system_file_bridge.dart';
import '../../state/app_state.dart';
import '../../utils/formatters.dart';
import 'page_organizer_screen.dart';
import 'signature_screen.dart';

class _OutputItem {
  const _OutputItem({
    required this.name,
    required this.localPath,
    required this.sizeBytes,
    this.isImage = false,
    this.savedToSystem = false,
  });

  final String name;
  final String localPath;
  final int sizeBytes;
  final bool isImage;
  final bool savedToSystem;

  _OutputItem copyWith({bool? savedToSystem}) => _OutputItem(
    name: name,
    localPath: localPath,
    sizeBytes: sizeBytes,
    isImage: isImage,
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
  List<_OutputItem> _outputs = [];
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
        SnackBar(content: Text('已载入 ${incoming.length} 个 PDF，可直接使用下方全部工具')),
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
      ).showSnackBar(SnackBar(content: Text('选择 PDF 失败：$e')));
    }
  }

  Future<void> _pickImagesToPdf() async {
    try {
      final images = await widget.fileBridge.pickSystemImages();
      if (images.isEmpty || !mounted) return;

      String pageSizeMode = 'a4';
      final nameCtrl = TextEditingController(
        text: 'images_${DateTime.now().millisecondsSinceEpoch}.pdf',
      );
      final ok = await showModalBottomSheet<bool>(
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
                      '图片转 PDF（已选 ${images.length} 张）',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'a4', label: Text('统一 A4 居中排版')),
                        ButtonSegment(value: 'fit', label: Text('按原图比例')),
                      ],
                      selected: {pageSizeMode},
                      onSelectionChanged: (s) =>
                          setModalState(() => pageSizeMode = s.first),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: '输出 PDF 文件名',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(ctx, true),
                      icon: const Icon(Icons.picture_as_pdf),
                      label: const Text('生成 PDF'),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      if (ok != true || !mounted) return;

      final safeName = nameCtrl.text.trim().toLowerCase().endsWith('.pdf')
          ? nameCtrl.text.trim()
          : '${nameCtrl.text.trim().isEmpty ? "images" : nameCtrl.text.trim()}.pdf';

      await _executeLocalJob(
        opType: TaskOperationType.merge,
        title: '图片转 PDF（${images.length} 张）',
        action: (outDir) async {
          setState(() => _statusText = '正在将 ${images.length} 张图片合成为 PDF...');
          final outPath = p.join(outDir.path, safeName);
          final res = await widget.appState.pdfEngine.imagesToPdf(
            imagePaths: images.map((e) => e.localPath).toList(),
            outputPath: outPath,
            pageSizeMode: pageSizeMode,
          );
          final totalIn = images.fold<int>(0, (s, e) => s + e.sizeBytes);
          return (
            [
              _OutputItem(
                name: safeName,
                localPath: res.outputPath,
                sizeBytes: res.sizeBytes,
              ),
            ],
            totalIn,
            res.sizeBytes,
            '已合成 ${res.pageCount} 页 PDF（${formatBytes(res.sizeBytes)}）',
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('图片转 PDF 失败：$e')));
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
        final outs = <_OutputItem>[];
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
            _OutputItem(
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
        final outs = <_OutputItem>[];
        for (final path in res.outputPaths) {
          final size = await File(path).length();
          totalOut += size;
          outs.add(
            _OutputItem(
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
          _OutputItem(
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

  Future<void> _runPageOrganizer() async {
    if (_files.length != 1) return;
    final target = _files.first;
    final specs = await Navigator.of(context).push<List<PdfPageSpec>>(
      MaterialPageRoute(
        builder: (_) => PageOrganizerScreen(
          appState: widget.appState,
          inputPath: target.localPath,
          fileName: target.name,
        ),
      ),
    );
    if (specs == null || specs.isEmpty || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.split,
      title: '页面整理 ${target.name}',
      action: (outDir) async {
        setState(() => _statusText = '正在按新页序与旋转角度生成 PDF...');
        final outName = '${stripPdfExtension(target.name)}_organized.pdf';
        final outPath = p.join(outDir.path, outName);
        final res = await widget.appState.pdfEngine.organizePages(
          inputPath: target.localPath,
          outputPath: outPath,
          pageSpecs: specs,
        );
        return (
          [
            _OutputItem(
              name: outName,
              localPath: res.outputPath,
              sizeBytes: res.sizeBytes,
            ),
          ],
          target.sizeBytes,
          res.sizeBytes,
          '页面整理完成：共 ${res.pageCount} 页（${formatBytes(res.sizeBytes)}）',
        );
      },
    );
  }

  Future<void> _runPdfToImages() async {
    if (_files.length != 1) return;
    final target = _files.first;
    bool stitchLong = true;

    final ok = await showModalBottomSheet<bool>(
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
                  '导出图片：${target.name}',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('拼成长图（适合发微信）')),
                    ButtonSegment(value: false, label: Text('逐页导出高清 JPG')),
                  ],
                  selected: {stitchLong},
                  onSelectionChanged: (s) =>
                      setModalState(() => stitchLong = s.first),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('开始导出'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.split,
      title: '${stitchLong ? "转长图" : "转逐页图片"} ${target.name}',
      action: (outDir) async {
        setState(() => _statusText = '正在渲染 PDF 为高清图片...');
        final paths = await widget.appState.pdfEngine.pdfToImages(
          inputPath: target.localPath,
          outputDir: outDir.path,
          baseName: stripPdfExtension(target.name),
          dpi: 150,
          stitchLongImage: stitchLong,
        );
        int totalOut = 0;
        final outs = <_OutputItem>[];
        for (final path in paths) {
          final size = await File(path).length();
          totalOut += size;
          outs.add(
            _OutputItem(
              name: p.basename(path),
              localPath: path,
              sizeBytes: size,
              isImage: true,
            ),
          );
        }
        return (
          outs,
          target.sizeBytes,
          totalOut,
          '导出完成：共生成 ${outs.length} 张图片（${formatBytes(totalOut)}）',
        );
      },
    );
  }

  Future<void> _runWatermark() async {
    if (_files.isEmpty) return;
    final textCtrl = TextEditingController(text: '仅供内部查阅 · 请勿外传');
    bool tiled = true;
    double opacity = 0.25;
    String colorHex = '#64748B';

    final ok = await showModalBottomSheet<bool>(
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
                    '添加防盗水印（支持中文）',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: textCtrl,
                    decoration: const InputDecoration(
                      labelText: '水印文字',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      '仅用于办理业务，他用无效',
                      '机密文件',
                      '草稿 DRAFT',
                    ].map(
                      (preset) => ActionChip(
                        label: Text(preset, style: const TextStyle(fontSize: 12)),
                        onPressed: () => textCtrl.text = preset,
                      ),
                    ).toList(),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('全页斜向平铺水印'),
                    subtitle: const Text('关闭则仅在页面正中显示大号水印'),
                    value: tiled,
                    onChanged: (v) => setModalState(() => tiled = v),
                  ),
                  Row(
                    children: [
                      const Text('透明度'),
                      Expanded(
                        child: Slider(
                          min: 0.1,
                          max: 0.7,
                          value: opacity,
                          onChanged: (v) => setModalState(() => opacity = v),
                        ),
                      ),
                      Text('${(opacity * 100).round()}%'),
                    ],
                  ),
                  Row(
                    children: [
                      const Text('颜色：'),
                      ...[
                        ('#64748B', Colors.blueGrey),
                        ('#DC2626', Colors.red),
                        ('#2563EB', Colors.blue),
                      ].map(
                        (pair) => Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: InkWell(
                            onTap: () =>
                                setModalState(() => colorHex = pair.$1),
                            child: CircleAvatar(
                              radius: 13,
                              backgroundColor: pair.$2,
                              child: colorHex == pair.$1
                                  ? const Icon(
                                      Icons.check,
                                      size: 14,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.branding_watermark_outlined),
                    label: Text(
                      _files.length > 1 ? '批量加水印 (${_files.length})' : '应用水印',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (ok != true || textCtrl.text.trim().isEmpty || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.compress,
      title: '添加水印（${_files.length} 个文件）',
      action: (outDir) async {
        final outs = <_OutputItem>[];
        int totalIn = 0;
        int totalOut = 0;
        for (int i = 0; i < _files.length; i++) {
          final f = _files[i];
          setState(() {
            _statusText = '正在加水印 (${i + 1}/${_files.length})：${f.name}...';
          });
          final outName = '${stripPdfExtension(f.name)}_watermarked.pdf';
          final outPath = p.join(outDir.path, '${i}_$outName');
          final res = await widget.appState.pdfEngine.addWatermark(
            inputPath: f.localPath,
            outputPath: outPath,
            text: textCtrl.text.trim(),
            opacity: opacity,
            tiled: tiled,
            colorHex: colorHex,
          );
          totalIn += f.sizeBytes;
          totalOut += res.sizeBytes;
          outs.add(
            _OutputItem(
              name: outName,
              localPath: res.outputPath,
              sizeBytes: res.sizeBytes,
            ),
          );
        }
        return (
          outs,
          totalIn,
          totalOut,
          '水印添加完成：共处理 ${outs.length} 个 PDF',
        );
      },
    );
  }

  Future<void> _runPageNumbers() async {
    if (_files.length != 1) return;
    final target = _files.first;
    String position = 'bottom_center';
    String template = '第 {n} 页 / 共 {total} 页';

    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('批量添加页码', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: position,
                  decoration: const InputDecoration(
                    labelText: '页码位置',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'bottom_center', child: Text('底部居中')),
                    DropdownMenuItem(value: 'bottom_right', child: Text('底部右下角')),
                    DropdownMenuItem(value: 'top_right', child: Text('顶部右上角')),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => position = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: template,
                  decoration: const InputDecoration(
                    labelText: '页码格式',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: '第 {n} 页 / 共 {total} 页',
                      child: Text('第 1 页 / 共 10 页'),
                    ),
                    DropdownMenuItem(value: '{n} / {total}', child: Text('1 / 10')),
                    DropdownMenuItem(value: '- {n} -', child: Text('- 1 -')),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => template = v);
                  },
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.format_list_numbered),
                  label: const Text('写入页码'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.compress,
      title: '添加页码 ${target.name}',
      action: (outDir) async {
        setState(() => _statusText = '正在为每一页写入页码...');
        final outName = '${stripPdfExtension(target.name)}_numbered.pdf';
        final outPath = p.join(outDir.path, outName);
        final res = await widget.appState.pdfEngine.addPageNumbers(
          inputPath: target.localPath,
          outputPath: outPath,
          position: position,
          formatTemplate: template,
        );
        return (
          [
            _OutputItem(
              name: outName,
              localPath: res.outputPath,
              sizeBytes: res.sizeBytes,
            ),
          ],
          target.sizeBytes,
          res.sizeBytes,
          '已为全部 ${res.pageCount} 页添加页码',
        );
      },
    );
  }

  Future<void> _runSignature() async {
    if (_files.length != 1) return;
    final target = _files.first;
    final placement = await Navigator.of(context).push<SignaturePlacementResult>(
      MaterialPageRoute(
        builder: (_) => SignatureScreen(
          appState: widget.appState,
          inputPath: target.localPath,
          fileName: target.name,
        ),
      ),
    );
    if (placement == null || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.compress,
      title: '电子签名 ${target.name}',
      action: (outDir) async {
        setState(() => _statusText = '正在将签名扁平化写入第 ${placement.pageIndex + 1} 页...');
        final outName = '${stripPdfExtension(target.name)}_signed.pdf';
        final outPath = p.join(outDir.path, outName);
        final res = await widget.appState.pdfEngine.stampSignature(
          inputPath: target.localPath,
          outputPath: outPath,
          signaturePngPath: placement.signaturePngPath,
          pageIndex: placement.pageIndex,
          xRatio: placement.xRatio,
          yRatio: placement.yRatio,
          widthRatio: placement.widthRatio,
        );
        return (
          [
            _OutputItem(
              name: outName,
              localPath: res.outputPath,
              sizeBytes: res.sizeBytes,
            ),
          ],
          target.sizeBytes,
          res.sizeBytes,
          '电子签名已盖入第 ${placement.pageIndex + 1} 页（防篡改）',
        );
      },
    );
  }

  Future<void> _runEncryptDecrypt() async {
    if (_files.length != 1) return;
    final target = _files.first;
    bool isEncrypt = true;
    final pwdCtrl = TextEditingController();
    bool allowPrint = true;
    bool allowCopy = false;

    final ok = await showModalBottomSheet<bool>(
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
                  const Text('PDF 加密 / 解密', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('设置打开密码')),
                      ButtonSegment(value: false, label: Text('永久移除密码')),
                    ],
                    selected: {isEncrypt},
                    onSelectionChanged: (s) =>
                        setModalState(() => isEncrypt = s.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pwdCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: isEncrypt ? '设置新密码' : '输入当前 PDF 密码',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (isEncrypt) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('允许打印'),
                      value: allowPrint,
                      onChanged: (v) => setModalState(() => allowPrint = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('允许复制文字'),
                      value: allowCopy,
                      onChanged: (v) => setModalState(() => allowCopy = v),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: Icon(isEncrypt ? Icons.lock : Icons.lock_open),
                    label: Text(isEncrypt ? '执行 AES 加密' : '移除密码保护'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (ok != true || pwdCtrl.text.isEmpty || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.compress,
      title: '${isEncrypt ? "加密" : "解密"} ${target.name}',
      action: (outDir) async {
        setState(() => _statusText = isEncrypt ? '正在加密 PDF...' : '正在解密 PDF...');
        final suffix = isEncrypt ? '_encrypted' : '_unlocked';
        final outName = '${stripPdfExtension(target.name)}$suffix.pdf';
        final outPath = p.join(outDir.path, outName);
        final res = isEncrypt
            ? await widget.appState.pdfEngine.encryptPdf(
                inputPath: target.localPath,
                outputPath: outPath,
                userPassword: pwdCtrl.text,
                allowPrint: allowPrint,
                allowCopy: allowCopy,
              )
            : await widget.appState.pdfEngine.decryptPdf(
                inputPath: target.localPath,
                outputPath: outPath,
                password: pwdCtrl.text,
              );
        return (
          [
            _OutputItem(
              name: outName,
              localPath: res.outputPath,
              sizeBytes: res.sizeBytes,
            ),
          ],
          target.sizeBytes,
          res.sizeBytes,
          isEncrypt ? 'PDF 已加密保护（AES）' : '已永久移除 PDF 密码保护',
        );
      },
    );
  }

  Future<void> _runStripMetadata() async {
    if (_files.length != 1) return;
    final target = _files.first;
    await _executeLocalJob(
      opType: TaskOperationType.compress,
      title: '清理元数据 ${target.name}',
      action: (outDir) async {
        setState(() => _statusText = '正在抹除作者/软件痕迹等隐藏元数据...');
        final outName = '${stripPdfExtension(target.name)}_clean.pdf';
        final outPath = p.join(outDir.path, outName);
        final res = await widget.appState.pdfEngine.stripMetadata(
          inputPath: target.localPath,
          outputPath: outPath,
        );
        return (
          [
            _OutputItem(
              name: outName,
              localPath: res.outputPath,
              sizeBytes: res.sizeBytes,
            ),
          ],
          target.sizeBytes,
          res.sizeBytes,
          '已彻底抹除隐藏元数据（${formatBytes(res.sizeBytes)}）',
        );
      },
    );
  }

  Future<void> _runAnalyzePdf() async {
    if (_files.length != 1) return;
    final target = _files.first;
    setState(() {
      _processing = true;
      _statusText = '正在扫描 PDF 体积与结构组成...';
    });
    try {
      final info = await widget.appState.pdfEngine.analyzePdf(target.localPath);
      if (!mounted) return;
      setState(() => _processing = false);
      final imgPct = info.sizeBytes > 0
          ? (info.estimatedImageBytes / info.sizeBytes).clamp(0.0, 1.0)
          : 0.0;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('PDF 体积与结构诊断'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('文件：${target.name}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text('总页数：${info.pageCount} 页'),
              Text('总体积：${formatBytes(info.sizeBytes)}'),
              Text('内嵌图片：${info.imageCount} 张（约占 ${formatPercent(imgPct)}）'),
              Text('可选文字层：${info.hasSelectableText ? "包含矢量文字" : "纯图片/扫描件"}'),
              Text('加密状态：${info.isEncrypted ? "已加密" : "未加密"}'),
              if (info.author.isNotEmpty || info.creator.isNotEmpty)
                Text('隐藏元数据：${[info.author, info.creator, info.producer].where((s) => s.isNotEmpty).join(" / ")}'),
              const Divider(height: 20),
              Text(
                '智能建议：${info.recommendation}',
                style: TextStyle(
                  color: Theme.of(ctx).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('体检失败：$e')));
    }
  }

  Future<void> _runExtractText() async {
    if (_files.length != 1) return;
    final target = _files.first;
    setState(() {
      _processing = true;
      _statusText = '正在提取 PDF 文字内容...';
    });
    try {
      final res = await widget.appState.pdfEngine.extractText(target.localPath);
      if (!mounted) return;
      setState(() => _processing = false);

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('提取文字（共 ${res.charCount} 字）'),
          content: SizedBox(
            width: double.maxFinite,
            height: 320,
            child: SingleChildScrollView(
              child: SelectableText(
                res.text.isEmpty
                    ? '未检测到可选矢量文字（该文档可能是纯图片扫描件）。'
                    : res.text,
              ),
            ),
          ),
          actions: [
            if (res.text.isNotEmpty)
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: res.text));
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('已复制全文到剪贴板')),
                    );
                  }
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('复制全文'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('提取文字失败：$e')));
    }
  }

  Future<void> _runWorkflowPipeline() async {
    if (_files.isEmpty) return;
    bool stepPageNumbers = true;
    bool stepWatermark = true;
    bool stepCompress = true;
    bool stepStripMeta = true;
    bool stepEncrypt = false;
    final wmCtrl = TextEditingController(text: '机密文件 · 仅供归档');
    final pwdCtrl = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final inset = MediaQuery.of(ctx).viewInsets.bottom;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + inset),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '一键组合流水线',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _files.length > 1
                          ? '将自动先合并 ${_files.length} 个 PDF，再依次执行勾选步骤'
                          : '依次对当前 PDF 执行勾选的全部处理步骤',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ActionChip(
                          label: const Text('合同归档流'),
                          onPressed: () => setModalState(() {
                            stepPageNumbers = true;
                            stepWatermark = true;
                            stepCompress = true;
                            stepStripMeta = true;
                            stepEncrypt = false;
                            wmCtrl.text = '合同归档副本';
                          }),
                        ),
                        ActionChip(
                          label: const Text('证件防盗发件流'),
                          onPressed: () => setModalState(() {
                            stepPageNumbers = false;
                            stepWatermark = true;
                            stepCompress = true;
                            stepStripMeta = true;
                            stepEncrypt = false;
                            wmCtrl.text = '仅用于办理业务，他用无效';
                          }),
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('1. 批量添加连续页码'),
                      value: stepPageNumbers,
                      onChanged: (v) =>
                          setModalState(() => stepPageNumbers = v ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('2. 添加斜向平铺水印'),
                      value: stepWatermark,
                      onChanged: (v) =>
                          setModalState(() => stepWatermark = v ?? false),
                    ),
                    if (stepWatermark)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: wmCtrl,
                          decoration: const InputDecoration(
                            labelText: '水印文字',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('3. 均衡压缩体积'),
                      value: stepCompress,
                      onChanged: (v) =>
                          setModalState(() => stepCompress = v ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('4. 清理隐藏元数据'),
                      value: stepStripMeta,
                      onChanged: (v) =>
                          setModalState(() => stepStripMeta = v ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('5. AES 加密保护'),
                      value: stepEncrypt,
                      onChanged: (v) =>
                          setModalState(() => stepEncrypt = v ?? false),
                    ),
                    if (stepEncrypt)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: pwdCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: '设置打开密码',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(ctx, true),
                      icon: const Icon(Icons.auto_fix_high),
                      label: const Text('一键执行流水线'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (ok != true || !mounted) return;

    await _executeLocalJob(
      opType: TaskOperationType.automation,
      title: '组合流水线（${_files.length} 个文件）',
      action: (outDir) async {
        final totalIn = _files.fold<int>(0, (s, e) => s + e.sizeBytes);
        String currentPath;
        int stepCounter = 0;

        if (_files.length >= 2) {
          setState(() => _statusText = '流水线：正在合并 ${_files.length} 个 PDF...');
          final merged = p.join(outDir.path, 'step_${++stepCounter}.pdf');
          await widget.appState.pdfEngine.mergePdfs(
            inputPaths: _files.map((e) => e.localPath).toList(),
            outputPath: merged,
          );
          currentPath = merged;
        } else {
          currentPath = _files.first.localPath;
        }

        if (stepPageNumbers) {
          setState(() => _statusText = '流水线：正在添加连续页码...');
          final next = p.join(outDir.path, 'step_${++stepCounter}.pdf');
          await widget.appState.pdfEngine.addPageNumbers(
            inputPath: currentPath,
            outputPath: next,
          );
          currentPath = next;
        }

        if (stepWatermark && wmCtrl.text.trim().isNotEmpty) {
          setState(() => _statusText = '流水线：正在叠加防盗水印...');
          final next = p.join(outDir.path, 'step_${++stepCounter}.pdf');
          await widget.appState.pdfEngine.addWatermark(
            inputPath: currentPath,
            outputPath: next,
            text: wmCtrl.text.trim(),
          );
          currentPath = next;
        }

        if (stepCompress) {
          setState(() => _statusText = '流水线：正在均衡压缩体积...');
          final next = p.join(outDir.path, 'step_${++stepCounter}.pdf');
          await widget.appState.pdfEngine.compressPdf(
            inputPath: currentPath,
            outputPath: next,
            preset: PdfCompressionPreset.balanced,
          );
          currentPath = next;
        }

        if (stepStripMeta) {
          setState(() => _statusText = '流水线：正在清理隐藏元数据...');
          final next = p.join(outDir.path, 'step_${++stepCounter}.pdf');
          await widget.appState.pdfEngine.stripMetadata(
            inputPath: currentPath,
            outputPath: next,
          );
          currentPath = next;
        }

        if (stepEncrypt && pwdCtrl.text.isNotEmpty) {
          setState(() => _statusText = '流水线：正在执行 AES 加密...');
          final next = p.join(outDir.path, 'step_${++stepCounter}.pdf');
          await widget.appState.pdfEngine.encryptPdf(
            inputPath: currentPath,
            outputPath: next,
            userPassword: pwdCtrl.text,
          );
          currentPath = next;
        }

        final finalName =
            '${stripPdfExtension(_files.first.name)}_pipeline.pdf';
        final finalPath = p.join(outDir.path, finalName);
        await File(currentPath).copy(finalPath);
        final outBytes = await File(finalPath).length();

        return (
          [
            _OutputItem(
              name: finalName,
              localPath: finalPath,
              sizeBytes: outBytes,
            ),
          ],
          totalIn,
          outBytes,
          '组合流水线执行完成（${formatBytes(totalIn)} → ${formatBytes(outBytes)}）',
        );
      },
    );
  }

  Future<void> _executeLocalJob({
    required TaskOperationType opType,
    required String title,
    required Future<(List<_OutputItem>, int, int, String)> Function(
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
        accountName: '快捷工具箱',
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
        mimeType: item.isImage ? 'image/jpeg' : 'application/pdf',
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

  Future<void> _shareOutputs(List<_OutputItem> items) async {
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
    final hasFiles = _files.isNotEmpty;
    final singleFile = _files.length == 1;

    return Scaffold(
      appBar: AppBar(
        title: const Text('快捷 PDF 处理'),
        actions: [
          if (hasFiles || _outputs.isNotEmpty)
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
                        '免配置 · 全能本地 PDF 工具箱',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '支持从 Google Drive / 百度 / 阿里 / 微信「打开方式/分享」直接调起，100% 本地离线运算，处理完即清缓存。',
                    style: TextStyle(fontSize: 12.5, height: 1.45),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _processing ? null : _pickFromSystemCloud,
                          icon: const Icon(Icons.folder_open_rounded, size: 18),
                          label: const Text('选 PDF'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _processing ? null : _pickImagesToPdf,
                          icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                          label: const Text('图片转 PDF'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_processing) ...[
            const SizedBox(height: 14),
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
          if (hasFiles) ...[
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
                    '长按可拖拽排序',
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
                    onPressed: (_processing || !singleFile) ? null : _runSplit,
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
            const SizedBox(height: 16),
            Text(
              '进阶工具箱',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ToolChip(
                  icon: Icons.grid_view_rounded,
                  label: '页面整理',
                  enabled: !_processing && singleFile,
                  onTap: _runPageOrganizer,
                ),
                _ToolChip(
                  icon: Icons.image_outlined,
                  label: '转图片/长图',
                  enabled: !_processing && singleFile,
                  onTap: _runPdfToImages,
                ),
                _ToolChip(
                  icon: Icons.branding_watermark_outlined,
                  label: '防盗水印',
                  enabled: !_processing && hasFiles,
                  onTap: _runWatermark,
                ),
                _ToolChip(
                  icon: Icons.draw_outlined,
                  label: '手写签名',
                  enabled: !_processing && singleFile,
                  onTap: _runSignature,
                ),
                _ToolChip(
                  icon: Icons.format_list_numbered,
                  label: '添加页码',
                  enabled: !_processing && singleFile,
                  onTap: _runPageNumbers,
                ),
                _ToolChip(
                  icon: Icons.lock_outline,
                  label: '加密/解密',
                  enabled: !_processing && singleFile,
                  onTap: _runEncryptDecrypt,
                ),
                _ToolChip(
                  icon: Icons.privacy_tip_outlined,
                  label: '清元数据',
                  enabled: !_processing && singleFile,
                  onTap: _runStripMetadata,
                ),
                _ToolChip(
                  icon: Icons.analytics_outlined,
                  label: '体积体检',
                  enabled: !_processing && singleFile,
                  onTap: _runAnalyzePdf,
                ),
                _ToolChip(
                  icon: Icons.text_snippet_outlined,
                  label: '提取文字',
                  enabled: !_processing && singleFile,
                  onTap: _runExtractText,
                ),
                _ToolChip(
                  icon: Icons.auto_fix_high,
                  label: '组合流水线',
                  enabled: !_processing && hasFiles,
                  onTap: _runWorkflowPipeline,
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
                      leading: Icon(
                        item.isImage ? Icons.image : Icons.picture_as_pdf,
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

class _ToolChip extends StatelessWidget {
  const _ToolChip({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: Icon(icon, size: 18),
      label: Text(label),
      onPressed: enabled ? onTap : null,
    );
  }
}
