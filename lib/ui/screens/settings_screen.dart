import 'package:material_ui/material_ui.dart';
import 'package:local_pdf_engine/local_pdf_engine.dart';

import '../../state/app_state.dart';
import '../../utils/formatters.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置与接入指引')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: const Text('临时工作缓存（零残留模式）'),
              subtitle: Text(
                '当前占用：${formatBytes(appState.cacheBytes)}\n每个任务在回传网盘后都会立即删除本地临时文件。',
              ),
              isThreeLine: true,
              trailing: OutlinedButton(
                onPressed: () async {
                  await appState.clearCache();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已清空全部临时缓存')),
                    );
                  }
                },
                child: const Text('立即清理'),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '默认压缩档位',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: RadioGroup<PdfCompressionPreset>(
              groupValue: appState.defaultPreset,
              onChanged: (v) {
                if (v != null) appState.setDefaultPreset(v);
              },
              child: Column(
                children: PdfCompressionPreset.values
                    .map(
                      (p) => RadioListTile<PdfCompressionPreset>(
                        value: p,
                        title: Text(p.label),
                        subtitle: Text(p.description),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '如何同时接入百度 / 阿里 / 夸克 / Google Drive / OneDrive？',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '1. 在路由器、NAS、旧电脑或任意云主机运行 OpenList / AList，将你的百度网盘、阿里云盘、夸克网盘、Google Drive、OneDrive 全部挂载进去。',
                  ),
                  SizedBox(height: 8),
                  Text(
                    '2. 回到本 App 的「网盘」页，点击「接入网盘」，填写你的 OpenList WebDAV 地址（通常为 http(s)://你的地址:5244/dav）以及账号密码。',
                  ),
                  SizedBox(height: 8),
                  Text(
                    '3. 如使用坚果云或 Nextcloud，可直接填写官方提供的 WebDAV 地址与应用专用密码。',
                  ),
                  SizedBox(height: 8),
                  Text(
                    '4. 定时自动化说明：Android 后台调度由系统 WorkManager 托管，建议在手机系统设置中将本应用设为「允许后台运行 / 关闭电池优化」，以提升定时准时率。',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
