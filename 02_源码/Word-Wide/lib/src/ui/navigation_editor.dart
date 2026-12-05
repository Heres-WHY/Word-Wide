import 'package:flutter/material.dart';
import '../core/services.dart';

const workspaceSections = [
  ('/', '工作台', Icons.home_outlined),
  ('/vocabulary', '我的词库', Icons.auto_stories_outlined),
  ('/wordbooks', '词书与场景', Icons.collections_bookmark_outlined),
  ('/families', '词族', Icons.hub_outlined),
  ('/learning', '今日学习', Icons.play_circle_outline),
  ('/reading', '阅读提词', Icons.article_outlined),
  ('/articles', '文章精读', Icons.menu_book_outlined),
  ('/stats', '学习统计', Icons.bar_chart_outlined),
  ('/data', '数据与备份', Icons.inventory_2_outlined),
  ('/ollama', 'AI 管理', Icons.smart_toy_outlined),
  ('/recycle', '回收站', Icons.delete_outline),
  ('/settings', '设置', Icons.settings_outlined)
];
Future<void> editNavigationOrder(BuildContext context) async {
  var learning = AppServices.navigationOrder
          .sorted(workspaceSections.take(8).toList(), (s) => s.$1),
      data = AppServices.navigationOrder
          .sorted(workspaceSections.skip(8).toList(), (s) => s.$1);
  final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
            Widget section(
                    String label, List<(String, String, IconData)> items) =>
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(label,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Expanded(
                          child: ReorderableListView.builder(
                              itemCount: items.length,
                              onReorder: (from, to) => update(() {
                                    if (to > from) to--;
                                    items.insert(to, items.removeAt(from));
                                  }),
                              itemBuilder: (ctx, i) => ListTile(
                                  key: ValueKey(items[i].$1),
                                  leading: Icon(items[i].$3, size: 20),
                                  title: Text(items[i].$2),
                                  trailing: ReorderableDragStartListener(
                                      index: i,
                                      child: const Icon(Icons.drag_handle)),
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8)),
                              buildDefaultDragHandles: false))
                    ]));
            return AlertDialog(
                title: const Text('自定义导航顺序'),
                content: SizedBox(
                    width: 440,
                    height: 570,
                    child: Column(children: [
                      const Text('拖动调整各分组内的顺序'),
                      const SizedBox(height: 12),
                      section('学习空间', learning),
                      const Divider(),
                      SizedBox(
                          height: 160,
                          child: Column(children: [section('数据管理', data)]))
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => update(() {
                            learning = workspaceSections.take(8).toList();
                            data = workspaceSections.skip(8).toList();
                          }),
                      child: const Text('恢复默认')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('保存'))
                ]);
          }));
  if (ok == true)
    await AppServices.navigationOrder
        .save([...learning, ...data].map((s) => s.$1).toList());
}

class WorkspaceDrawer extends StatelessWidget {
  const WorkspaceDrawer({super.key, this.onResume});
  final VoidCallback? onResume;
  @override
  Widget build(BuildContext context) => Drawer(
      child: SafeArea(
          child: AnimatedBuilder(
              animation: AppServices.navigationOrder,
              builder: (context, _) => ListView(children: [
                    ListTile(
                        title: const Text('Word Wide',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        trailing: IconButton(
                            tooltip: '自定义导航顺序',
                            onPressed: () => editNavigationOrder(context),
                            icon: const Icon(Icons.tune))),
                    for (final item in AppServices.navigationOrder
                        .sorted(workspaceSections.toList(), (s) => s.$1))
                      ListTile(
                          leading: Icon(item.$3),
                          title: Text(item.$2),
                          onTap: () async {
                            final nav = Navigator.of(context);
                            nav.pop();
                            if (item.$1 == '/') {
                              nav.popUntil((route) => route.isFirst);
                            } else {
                              await nav.pushNamed(item.$1);
                            }
                            onResume?.call();
                          })
                  ]))));
}
