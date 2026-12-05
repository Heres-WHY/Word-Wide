import 'package:flutter/material.dart';
import '../core/services.dart';
import '../core/search_query.dart';

class SearchAliasSettings extends StatelessWidget {
  const SearchAliasSettings({super.key});
  Future<void> edit(BuildContext context, {String? key}) async {
    final p = AppServices.interfacePrefs;
    final name = TextEditingController(text: key ?? ''),
        target = TextEditingController(
            text: key == null ? '#我的词库' : p.searchAliases[key]);
    String? error;
    await showDialog<void>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, update) => AlertDialog(
                    title: const Text('搜索标签别名'),
                    content: SizedBox(
                        width: 430,
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          TextField(
                              controller: name,
                              decoration: const InputDecoration(
                                  labelText: '别名',
                                  prefixText: '#',
                                  hintText: '我的')),
                          const SizedBox(height: 12),
                          TextField(
                              controller: target,
                              decoration: InputDecoration(
                                  labelText: '对应分类标签',
                                  hintText: '#我的词库',
                                  errorText: error)),
                          const SizedBox(height: 8),
                          const Text('可对应一个或多个分类标签，例如 #四级 #我的词库。')
                        ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () async {
                            final n = name.text
                                .trim()
                                .replaceFirst(RegExp(r'^#'), '')
                                .toLowerCase();
                            final t = target.text.trim();
                            final parsed = SearchQuery.parse(t);
                            final aliases = {...p.searchAliases};
                            if (key != null) aliases.remove(key);
                            aliases[n] = t;
                            bool cycle(String k, Set<String> seen) {
                              if (seen.contains(k)) return true;
                              if (!aliases.containsKey(k)) return false;
                              return SearchQuery.parse(aliases[k]!)
                                  .categories
                                  .any((v) => cycle(v, {...seen, k}));
                            }

                            if (n.isEmpty ||
                                RegExp(r'[\s#]').hasMatch(n) ||
                                parsed.terms.isNotEmpty ||
                                parsed.categories.isEmpty ||
                                cycle(n, {})) {
                              update(() => error = '别名不能有空格；目标需为 #分类，不能循环引用');
                              return;
                            }
                            await p.set('search_aliases', aliases);
                            if (c.mounted) Navigator.pop(c);
                          },
                          child: const Text('保存'))
                    ])));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      name.dispose();
      target.dispose();
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: AppServices.interfacePrefs,
      builder: (context, _) => _content(context));
  Widget _content(BuildContext context) {
    final p = AppServices.interfacePrefs;
    return Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(Icons.tag),
            title: const Text('搜索标签别名'),
            subtitle: const Text('例如 #我的 对应 #我的词库'),
            children: [
              for (final e in p.searchAliases.entries)
                ListTile(
                    title: Text('#${e.key} → ${e.value}'),
                    onTap: () => edit(context, key: e.key),
                    trailing: IconButton(
                        tooltip: '删除别名',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          final next = {...p.searchAliases}..remove(e.key);
                          p.set('search_aliases', next);
                        })),
              TextButton.icon(
                  onPressed: () => edit(context),
                  icon: const Icon(Icons.add),
                  label: const Text('新增别名'))
            ]));
  }
}
