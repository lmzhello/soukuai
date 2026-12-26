import 'dart:io';

import 'package:local_pdf_engine/local_pdf_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../state/app_state.dart';

class _PageTileItem {
  _PageTileItem({
    required this.originalIndex,
    required this.thumbnailPath,
  });

  final int originalIndex;
  final String thumbnailPath;
  int rotation = 0;
}

class PageOrganizerScreen extends StatefulWidget {
  const PageOrganizerScreen({
    super.key,
    required this.appState,
    required this.inputPath,
    required this.fileName,
  });

  final AppState appState;
  final String inputPath;
  final String fileName;

  @override
  State<PageOrganizerScreen> createState() => _PageOrganizerScreenState();
}

class _PageOrganizerScreenState extends State<PageOrganizerScreen> {
  Directory? _thumbDir;
  List<_PageTileItem> _items = [];
  List<_PageTileItem> _initialSnapshot = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadThumbnails();
  }

  @override
  void dispose() {
    widget.appState.cacheManager.deleteJobDir(_thumbDir);
    super.dispose();
  }

  Future<void> _loadThumbnails() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dir = await widget.appState.cacheManager.createJobDir(
        'thumbs_${const Uuid().v4()}',
      );
      _thumbDir = dir;
      final paths = await widget.appState.pdfEngine.renderThumbnails(
        inputPath: widget.inputPath,
        outputDir: dir.path,
        maxWidth: 320,
      );
      final built = List.generate(
        paths.length,
        (i) => _PageTileItem(originalIndex: i, thumbnailPath: paths[i]),
      );
      if (!mounted) return;
      setState(() {
        _items = built;
        _initialSnapshot = built
            .map(
              (e) => _PageTileItem(
                originalIndex: e.originalIndex,
                thumbnailPath: e.thumbnailPath,
              ),
            )
            .toList();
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

  void _resetAll() {
    setState(() {
      _items = _initialSnapshot
          .map(
            (e) => _PageTileItem(
              originalIndex: e.originalIndex,
              thumbnailPath: e.thumbnailPath,
            ),
          )
          .toList();
    });
  }

  void _rotate(int index) {
    setState(() {
      _items[index].rotation = (_items[index].rotation + 90) % 360;
    });
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _items.length) return;
    setState(() {
      final item = _items.removeAt(index);
      _items.insert(target, item);
    });
  }

  void _remove(int index) {
    if (_items.length <= 1) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('至少需要保留 1 页')));
      return;
    }
    setState(() => _items.removeAt(index));
  }

  void _confirmExport() {
    final specs = _items
        .map(
          (e) => PdfPageSpec(
            pageIndex: e.originalIndex,
            rotation: e.rotation,
          ),
        )
        .toList();
    Navigator.pop(context, specs);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('页面整理', style: TextStyle(fontSize: 16)),
            Text(
              '${widget.fileName} · 剩余 ${_items.length} 页',
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          if (_items.isNotEmpty)
            IconButton(
              tooltip: '还原全部页面',
              icon: const Icon(Icons.restore),
              onPressed: _resetAll,
            ),
          if (_items.isNotEmpty)
            FilledButton(
              onPressed: _confirmExport,
              child: const Text('生成 PDF'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('正在渲染页面缩略图...'),
                ],
              ),
            )
          : _error != null
          ? Center(child: Text('加载失败：$_error'))
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.68,
              ),
              itemCount: _items.length,
              itemBuilder: (context, idx) {
                final item = _items[idx];
                return Card(
                  elevation: 0,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: cs.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          color: cs.surfaceContainerLowest,
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          child: RotatedBox(
                            quarterTurns: item.rotation ~/ 90,
                            child: Image.file(
                              File(item.thumbnailPath),
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        color: cs.surfaceContainerLow,
                        child: Row(
                          children: [
                            Text(
                              'P${item.originalIndex + 1}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                            if (item.rotation != 0)
                              Text(
                                ' ${item.rotation}°',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.primary,
                                ),
                              ),
                            const Spacer(),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              tooltip: '前移',
                              icon: const Icon(Icons.chevron_left, size: 18),
                              onPressed: idx == 0
                                  ? null
                                  : () => _move(idx, -1),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              tooltip: '后移',
                              icon: const Icon(Icons.chevron_right, size: 18),
                              onPressed: idx == _items.length - 1
                                  ? null
                                  : () => _move(idx, 1),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              tooltip: '旋转 90°',
                              icon: const Icon(Icons.rotate_right, size: 18),
                              onPressed: () => _rotate(idx),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              tooltip: '删除此页',
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: Colors.redAccent,
                              ),
                              onPressed: () => _remove(idx),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
