import 'package:material_ui/material_ui.dart';

import '../../models/task_record.dart';
import '../../state/app_state.dart';
import '../../utils/formatters.dart';

class TasksScreen extends StatelessWidget {
  const TasksScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final active = appState.activeTasks;
    final history = appState.tasks;

    return Scaffold(
      appBar: AppBar(
        title: const Text('任务中心'),
        actions: [
          IconButton(
            tooltip: '同步后台任务记录',
            icon: const Icon(Icons.refresh),
            onPressed: appState.refreshTasksFromDisk,
          ),
          if (history.isNotEmpty)
            IconButton(
              tooltip: '清空历史记录',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: appState.clearTaskHistory,
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: appState.refreshTasksFromDisk,
        child: (active.isEmpty && history.isEmpty)
            ? ListView(
                children: const [
                  SizedBox(height: 140),
                  Center(
                    child: Column(
                      children: [
                        Icon(Icons.task_alt_rounded, size: 64),
                        SizedBox(height: 12),
                        Text('暂无执行中的任务或历史记录'),
                      ],
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (active.isNotEmpty) ...[
                    Text(
                      '正在执行 (${active.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    ...active.map((t) => _ActiveTaskCard(task: t)),
                    const SizedBox(height: 16),
                  ],
                  if (history.isNotEmpty) ...[
                    Text(
                      '历史记录 (${history.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    ...history.map((t) => _HistoryTaskCard(task: t)),
                  ],
                ],
              ),
      ),
    );
  }
}

class _ActiveTaskCard extends StatelessWidget {
  const _ActiveTaskCard({required this.task});

  final TaskRecord task;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    task.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text('${(task.progress * 100).round()}%'),
              ],
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(value: task.progress.clamp(0.0, 1.0)),
            const SizedBox(height: 8),
            Text(
              task.stageMessage,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTaskCard extends StatelessWidget {
  const _HistoryTaskCard({required this.task});

  final TaskRecord task;

  @override
  Widget build(BuildContext context) {
    final isOk = task.status == TaskStatus.succeeded;
    final saved = task.savedRatio;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListTile(
        leading: Icon(
          isOk ? Icons.check_circle_outline : Icons.error_outline,
          color: isOk ? Colors.green : Colors.red,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                task.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (task.isAutomated)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text('定时', style: TextStyle(fontSize: 11)),
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text('${task.accountName} · ${formatDateTime(task.createdAt)}'),
            Text(
              isOk
                  ? task.stageMessage
                  : (task.errorMessage ?? task.stageMessage),
              style: TextStyle(
                color: isOk ? null : Colors.red,
              ),
            ),
            if (isOk && saved != null && saved > 0)
              Text(
                '节省云端空间：${formatPercent(saved)}',
                style: TextStyle(
                  color: Colors.green.shade700,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
