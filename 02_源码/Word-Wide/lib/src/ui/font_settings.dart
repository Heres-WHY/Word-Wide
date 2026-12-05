import 'package:flutter/material.dart';
import '../core/interface_preferences.dart';
import '../core/services.dart';

Future<String?> chooseFont(BuildContext context, String current) async {
  final input = TextEditingController(text: current);
  String? error;
  final result = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
          builder: (c, update) => AlertDialog(
                  title: const Text('选择字体'),
                  content: SizedBox(
                      width: 460,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        DropdownButtonFormField<String>(
                            initialValue: current,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: '常用字体'),
                            items: [
                              for (final font in fontChoices(current))
                                DropdownMenuItem(
                                    value: font,
                                    child: Text(fontLabels[font] ?? font,
                                        style: TextStyle(fontFamily: font),
                                        overflow: TextOverflow.ellipsis))
                            ],
                            onChanged: (v) {
                              if (v != null) update(() => input.text = v);
                            }),
                        const SizedBox(height: 14),
                        TextField(
                            controller: input,
                            decoration: InputDecoration(
                                labelText: '本机字体名称',
                                helperText: '可填写已安装字体的名称；缺失的字形使用后备字体',
                                errorText: error),
                            onChanged: (_) => update(() => error = null),
                            onSubmitted: (v) {
                              if (validFontFamily(v))
                                Navigator.pop(c, v.trim());
                              else
                                update(() => error = '请输入有效字体名称');
                            }),
                        const SizedBox(height: 18),
                        Text('Word Wide · activate\n英语词汇 · 大群；大堆；大量',
                            style: TextStyle(
                                fontFamily: input.text,
                                fontFamilyFallback: const [
                                  'Microsoft YaHei',
                                  'Segoe UI'
                                ],
                                fontSize: 22,
                                height: 1.8)),
                        const SizedBox(height: 8),
                        const Text('截图无法唯一确定字体；可在预览中选择相近样式。',
                            style: TextStyle(fontSize: 12))
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () {
                          if (validFontFamily(input.text))
                            Navigator.pop(c, input.text.trim());
                          else
                            update(() => error = '请输入有效字体名称');
                        },
                        child: const Text('应用'))
                  ])));
  WidgetsBinding.instance.addPostFrameCallback((_) => input.dispose());
  return result;
}

class FontSettingsPanel extends StatelessWidget {
  const FontSettingsPanel({super.key});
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
            title: const Text('字体设置'),
            leading: const Icon(Icons.font_download_outlined),
            subtitle: const Text('全局、文章、单词与用法/例句中英文字体，支持本机字体'),
            children: [
              for (final item in [
                ('全局字体', 'global_family', p.globalFont),
                ('文章字体', 'reading_family', p.readingFont),
                ('单词字体', 'word_family', p.wordFont),
                ('文章名字字体', 'article_title_family', p.articleTitleFont),
                ('单词用法 · 英文', 'usage_en_family', p.contentFont('usage')),
                ('单词用法 · 中文', 'usage_zh_family', p.contentFont('usage', chinese: true)),
                ('例句 · 英文', 'example_en_family', p.contentFont('example')),
                ('例句 · 中文译文', 'example_zh_family', p.contentFont('example', chinese: true))
              ])
                Column(children: [
                  ListTile(
                      title: Text(item.$1),
                      subtitle: Text(fontLabels[item.$3] ?? item.$3),
                      trailing: const Icon(Icons.edit_outlined, size: 18),
                      onTap: () async {
                        final value = await chooseFont(context, item.$3);
                        if (value != null) await p.set(item.$2, value);
                      }),
                  if (!item.$2.startsWith('usage_') && !item.$2.startsWith('example_')) Wrap(children: [
                    for (final f in [
                      ('bold', Icons.format_bold, '粗体'),
                      ('italic', Icons.format_italic, '斜体'),
                      ('underline', Icons.format_underlined, '下划线')
                    ])
                      IconButton(
                          tooltip: '${item.$1} · ${f.$3}',
                          isSelected: p.flag(
                              '${item.$2.replaceFirst('_family', '')}_${f.$1}',
                              fallback: f.$1 == 'bold' &&
                                  (item.$2 == 'word_family' ||
                                      item.$2 == 'article_title_family')),
                          icon: Icon(f.$2, size: 19),
                          onPressed: () {
                            final key =
                                '${item.$2.replaceFirst('_family', '')}_${f.$1}';
                            p.set(
                                key,
                                !p.flag(key,
                                    fallback: f.$1 == 'bold' &&
                                        (item.$2 == 'word_family' ||
                                            item.$2 ==
                                                'article_title_family')));
                          })
                  ])
                ])
            ]));
  }
}
