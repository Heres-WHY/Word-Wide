import 'selection_menu.dart';
import '../core/word_forms.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/services.dart';
import '../core/ids.dart';
import '../data/models.dart';
import '../data/article_events.dart';
import '../data/repositories/article_repository.dart';
import 'add_word_dialog.dart';
import 'articles_screen.dart';
import 'word_label.dart';
import 'package:http/http.dart' as http;
import '../core/reading_sentence.dart';
import '../learning/reading_recommender.dart';

Future<({String text, String note})> chooseReadingExample(BuildContext context,
    String body, TextSelection selection) async {
  final candidate=readingSentence(body,selection.start,selection.end);
  final fallback=(text:candidate.text,note:candidate.needsAi?'原文片段，可在详情中调整':'原文例句');
  if(!candidate.needsAi || candidate.text.length>2000) return fallback;
  final prefs=AppServices.interfacePrefs;
  final cloud=prefs.text('ai_provider','ollama')=='api';
  final model=prefs.text(cloud?'ai_api_model':'ollama_context_model','');
  if(model.isEmpty || (cloud && prefs.aiApiKey.isEmpty)) return fallback;
  final client=http.Client();
  String? chosen;
  try {
    await showDialog<void>(context:context,builder:(ctx){
      return _ReadingExampleProgress(client:client,model:model,
        contextText:candidate.text,selected:body.substring(selection.start,selection.end),
        api:cloud?AiApiConfig(baseUrl:prefs.text('ai_api_base_url',''),model:model,apiKey:prefs.aiApiKey):null,
        onChosen:(value){chosen=value;});
    });
  } finally {client.close();}
  if(chosen!=null && validReadingExample(body,selection.start,selection.end,chosen!)) {
    return (text:chosen!,note:'AI 辅助选取的原文片段');
  }
  return fallback;
}

class _ReadingExampleProgress extends StatefulWidget {
  const _ReadingExampleProgress({required this.client,required this.model,required this.contextText,
    required this.selected,required this.api,required this.onChosen});
  final http.Client client;
  final String model,contextText,selected;
  final AiApiConfig? api;
  final void Function(String) onChosen;
  @override
  State<_ReadingExampleProgress> createState()=>_ReadingExampleProgressState();
}
class _ReadingExampleProgressState extends State<_ReadingExampleProgress> {
  @override
  void initState(){super.initState();_run();}
  Future<void> _run() async {
    try {
      final quote=await ReadingRecommender(widget.client).selectReadingExample(widget.model,
        widget.contextText,widget.selected,api:widget.api);
      if(!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      widget.onChosen(quote);
    } catch(_) { /* Save a literal source fragment if AI is unavailable. */ }
    if(mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(title:const Text('正在确定原文例句'),
    content:const Row(mainAxisSize:MainAxisSize.min,children:[SizedBox(width:20,height:20,
      child:CircularProgressIndicator()),SizedBox(width:12),Flexible(child:Text('原文较长或不规范，正在使用已配置的 AI 选择合适片段。'))]),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('使用原文片段'))]);
}

Future<Word?> pickArticleWord(BuildContext context, {String initial = ''}) =>
    showDialog<Word>(
        context: context, builder: (_) => _ArticleWordPicker(initial: initial));

class _ArticleWordPicker extends StatefulWidget {
  const _ArticleWordPicker({required this.initial});
  final String initial;
  @override
  State<_ArticleWordPicker> createState() => _ArticleWordPickerState();
}

class _ArticleWordPickerState extends State<_ArticleWordPicker> {
  late final _query = TextEditingController(text: widget.initial);
  List<Word> _words = [];
  Timer? _timer;
  int _generation = 0;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final rows = await AppServices.words
          .search(_query.text.trim(), personalOnly: true);
      if (mounted && generation == _generation)
        setState(() {
          _words = rows;
          _error = null;
        });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('选择已有词条'),
          content: SizedBox(
              width: 480,
              height: 390,
              child: Column(children: [
                TextField(
                    controller: _query,
                    autofocus: true,
                    onChanged: (_) {
                      _timer?.cancel();
                      _timer = Timer(const Duration(milliseconds: 140), _load);
                    },
                    decoration: const InputDecoration(
                        hintText: '搜索单词或释义', prefixIcon: Icon(Icons.search))),
                Expanded(
                    child: _error != null
                        ? Center(child: Text(_error!))
                        : ListView.builder(
                            itemCount: _words.length,
                            itemBuilder: (c, i) => ListTile(
                                title: WordLabel(_words[i].headword,
                                    wordId: _words[i].id),
                                onTap: () =>
                                    Navigator.pop(context, _words[i]))))
              ])),
          actions: [
            TextButton(
                onPressed: () async {
                  final word = await newArticleWord(context, _query.text);
                  if (mounted && word != null) Navigator.pop(context, word);
                },
                child: const Text('新建词条')),
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'))
          ]);
  @override
  void dispose() {
    _timer?.cancel();
    _query.dispose();
    super.dispose();
  }
}

Future<Word?> newArticleWord(BuildContext context, String text,
    {Set<String> books = const {}, Set<String> scenes = const {}}) async {
  var initial = text.length <= 80 ? text.trim() : '';
  if (initial.isNotEmpty) {
    final roots = await WordFormResolver(AppServices.db).resolve(initial);
    if (!context.mounted) return null;
    if (roots.length > 1) {
      final chosen = await showDialog<String>(
          context: context,
          builder: (c) =>
              SimpleDialog(title: const Text('选择要添加的词形'), children: [
                Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                    child: Text('原文：$initial · 存在多个可能，原文保持不变')),
                for (final root in roots)
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(c, root),
                      child: Text(root)),
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(c), child: const Text('取消'))
              ]));
      if (chosen == null) return null;
      initial = chosen;
    } else if (roots.single.toLowerCase() != initial.toLowerCase()) {
      final original = initial;
      initial = roots.single;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('词形还原：$original → $initial，原文不变')));
    }
  }
  if (initial.isNotEmpty) {
    final existing =
        await AppServices.words.findByNormalized(normalizeHeadword(initial));
    if (existing != null && await AppServices.words.isPersonal(existing.id)) {
      if (context.mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已复用现有词条')));
      return existing;
    }
  }
  final meanings=initial.isEmpty?<Sense>[]:await AppServices.words.dictionaryMeaningChoice(initial);
  if (!context.mounted) return null;
  return showDialog<Word>(
      context: context,
      builder: (_) => AddWordDialog(
          initialHeadword: initial,
          initialMeanings: meanings,
          requireMeaning: true,
          chooseExisting: () => pickArticleWord(context),
          initialBooks: books,
          initialScenes: scenes));
}

Future<Set<String>?> pickSourceArticles(BuildContext context) async {
  final articles = await AppServices.articles.list();
  if (!context.mounted) return null;
  final selected = <String>{};
  var query = '';
  return showDialog<Set<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
          builder: (c, update) => AlertDialog(
                  title: const Text('添加到文章'),
                  content: SizedBox(
                      width: 480,
                      height: 420,
                      child: Column(children: [
                        TextField(
                            autofocus: true,
                            decoration: const InputDecoration(hintText: '搜索文章'),
                            onChanged: (v) =>
                                update(() => query = v.toLowerCase())),
                        Expanded(
                            child: articles.isEmpty
                                ? const Center(child: Text('暂无文章，请先在文章精读中新建文章'))
                                : ListView(children: [
                                    for (final a in articles.where((a) =>
                                        a.title.toLowerCase().contains(query)))
                                      CheckboxListTile(
                                          title: Text(a.title),
                                          value: selected.contains(a.id),
                                          onChanged: (v) => update(() {
                                                v == true
                                                    ? selected.add(a.id)
                                                    : selected.remove(a.id);
                                              }))
                                  ]))
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: selected.isEmpty
                            ? null
                            : () => Navigator.pop(c, selected),
                        child: const Text('保存关联'))
                  ])));
}

List<int> wordOccurrences(String body, String headword) {
  if (headword.trim().isEmpty) return [];
  final regex = RegExp('(?<![A-Za-z])${RegExp.escape(headword)}(?![A-Za-z])',
      caseSensitive: false);
  return regex.allMatches(body).map((m) => m.start).toList();
}

Future<String?> chooseArticleAnchor(
    BuildContext context, Article article, Word word) async {
  final existing = (await AppServices.articleLinks.anchors(article.id))
      .where((a) => a['word_id'] == word.id && a['status'] == 'active')
      .toList();
  if (existing.length == 1) return existing.single['id'] as String;
  final positions = wordOccurrences(article.body, word.headword);
  if (positions.isEmpty) {
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '“${article.title}”中未找到 ${word.headword}；已保留来源，请在原文手动选择锚点。')));
    return null;
  }
  int? start = positions.length == 1 ? positions.single : null;
  if (positions.length > 1 && context.mounted) {
    start = await showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(
                title: const Text('选择原文中的具体位置'),
                content: SizedBox(
                    width: 520,
                    height: 350,
                    child: ListView(children: [
                      for (var i = 0; i < positions.length; i++)
                        ListTile(
                            leading: Text('${i + 1}'),
                            title: Text(article.body.substring(
                                (positions[i] - 35).clamp(0, positions[i]),
                                (positions[i] + word.headword.length + 55)
                                    .clamp(positions[i], article.body.length))),
                            onTap: () => Navigator.pop(c, positions[i]))
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('暂不定位'))
                ]));
  }
  if (start == null) return null;
  for (final row in existing) {
    if (row['start_pos'] == start) return row['id'] as String;
  }
  try {
    return await AppServices.articleLinks.link(article.id, word.id,
        start: start,
        end: start + word.headword.length,
        text: article.body.substring(start, start + word.headword.length),
        revision: article.revision);
  } catch (e) {
    if (context.mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('保留来源，正文位置需手动确认：$e')));
    return null;
  }
}

Future<void> addUsageSources(
    BuildContext context, String usage, Word word) async {
  final ids = await pickSourceArticles(context);
  if (ids == null) return;
  for (final id in ids) {
    final article = await AppServices.articles.get(id);
    if (article == null) continue;
    if (!context.mounted) return;
    final anchor = await chooseArticleAnchor(context, article, word);
    await AppServices.articleLinks
        .addSource(usage, id, word.id, anchor: anchor);
  }
}

Future<void> openSourceArticle(
    BuildContext context, Map<String, Object?> source) async {
  await Navigator.push(
      context,
      MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/articles'),
          builder: (_) => ArticlesScreen(
              initialArticleId: source['article_id'] as String,
              initialSourceId: source['id'] as String)));
}

Widget usageSelectionMenu(
    BuildContext context, EditableTextState state, VoidCallback add,
    {VoidCallback? linkWord}) {
  return selectionMenu(
      context: context,
      anchors: state.contextMenuAnchors,
      buttonItems: [
        ...state.contextMenuButtonItems,
        if (!state.textEditingValue.selection.isCollapsed)
          ContextMenuButtonItem(
              label: '添加到文章',
              onPressed: () {
                state.hideToolbar();
                add();
              }),
        if (linkWord != null && !state.textEditingValue.selection.isCollapsed)
          ContextMenuButtonItem(
              label: '链接词条',
              onPressed: () {
                state.hideToolbar();
                linkWord();
              }),
      ]);
}

class UsageSourcesPanel extends StatelessWidget {
  const UsageSourcesPanel(
      {super.key,
      required this.scope,
      required this.owner,
      required this.word,
      required this.onRepair,
      this.beforeOpen});
  final String scope, owner;
  final Word word;
  final Future<void> Function(String) onRepair;
  final Future<bool> Function()? beforeOpen;
  Future<void> _openSource(
      BuildContext context, Map<String, Object?> source) async {
    if (beforeOpen != null && !await beforeOpen!()) return;
    if (context.mounted) await openSourceArticle(context, source);
  }

  Future<void> manage(BuildContext context, Map<String, Object?> item) async {
    await showDialog<void>(
        context: context,
        builder: (c) => ValueListenableBuilder<int>(
            valueListenable: articleDataChanges,
            builder: (c, _, __) => AlertDialog(
                    title: const Text('用法来源'),
                    content: SizedBox(
                        width: 520,
                        height: 400,
                        child: FutureBuilder(
                            future: AppServices.articleLinks
                                .sources(item['id'] as String),
                            builder: (c, s) {
                              if (!s.hasData)
                                return const Center(
                                    child: CircularProgressIndicator());
                              final rows = s.data!;
                              return ListView(children: [
                                SelectableText(item['text'] as String),
                                const Divider(),
                                if (rows.isEmpty) const Text('尚未关联来源文章'),
                                for (final row in rows)
                                  ListTile(
                                      title: Text(row['title'] as String),
                                      subtitle: Text(row['source_status'] ==
                                                  'unresolved' ||
                                              row['anchor_status'] ==
                                                  'unresolved'
                                          ? '原文位置待确认'
                                          : row['anchor_id'] == null &&
                                                  row['source_start'] == null
                                              ? '尚未定位原文'
                                              : '点击打开来源'),
                                      onTap: () async {
                                        Navigator.pop(c);
                                        await _openSource(context, row);
                                      },
                                      trailing: IconButton(
                                          tooltip: '取消这个来源',
                                          onPressed: () => AppServices
                                              .articleLinks
                                              .removeSource(
                                                  row['id'] as String),
                                          icon: const Icon(Icons.link_off)))
                              ]);
                            })),
                    actions: [
                      TextButton(
                          onPressed: () async {
                            Navigator.pop(c);
                            await addUsageSources(
                                context, item['id'] as String, word);
                          },
                          child: const Text('添加来源')),
                      TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('关闭'))
                    ])));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: articleDataChanges,
      builder: (context, _, __) => FutureBuilder(
          future: AppServices.articleLinks.ownerUsages(scope, owner),
          builder: (context, s) {
            if (!s.hasData) return const SizedBox.shrink();
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),
                  for (final item in s.data!)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: .06),
                                borderRadius: BorderRadius.circular(12)),
                            child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      InkWell(
                                          onTap: () {
                                            if (HardwareKeyboard
                                                .instance.isControlPressed)
                                              manage(context, item);
                                          },
                                          child: Text(item['text'] as String,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .primary,
                                                  decoration: TextDecoration
                                                      .underline))),
                                      if (item['status'] != 'active')
                                        Wrap(children: [
                                          const Text('用法位置待确认',
                                              style: TextStyle(
                                                  color: Colors.orange)),
                                          TextButton(
                                              onPressed: () => onRepair(
                                                  item['id'] as String),
                                              child: const Text('用当前选区重新定位'))
                                        ]),
                                      FutureBuilder(
                                          future: AppServices.articleLinks
                                              .sources(item['id'] as String),
                                          builder: (context, s) =>
                                              Wrap(spacing: 6, children: [
                                                for (final row in s.data ??
                                                    <Map<String, Object?>>[])
                                                  ActionChip(
                                                      label: Text(
                                                          '来源：${row['title']}'),
                                                      onPressed: () =>
                                                          HardwareKeyboard
                                                                  .instance
                                                                  .isControlPressed
                                                              ? manage(
                                                                  context, item)
                                                              : _openSource(
                                                                  context,
                                                                  row)),
                                                TextButton(
                                                    onPressed: () =>
                                                        manage(context, item),
                                                    child: const Text('管理来源'))
                                              ]))
                                    ]))))
                ]);
          }));
}
