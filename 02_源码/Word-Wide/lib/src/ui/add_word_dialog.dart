import 'dialog_submit.dart';
import '../core/control_theme.dart';
import 'word_detail_controls.dart';
import 'word_collection_select.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ids.dart';
import '../core/services.dart';
import '../data/models.dart';
import 'meaning_source.dart';
import '../core/definition_parts.dart';

/// 添加单词对话框：支持多个词性+释义、词书分类。
/// 键盘流：英文→回车→词性→回车→释义→回车→词书（↑↓切换、回车保存）。
/// 保存后通过 Navigator 返回创建的 [Word]。
class AddWordDialog extends StatefulWidget {
  const AddWordDialog(
      {super.key,
      this.initialHeadword = '',
      this.editingWord,
      this.initialMeanings = const [],
      this.manualMeanings = const [],
      this.requireMeaning = false,
      this.chooseExisting,
      this.initialBooks = const {},
      this.initialScenes = const {}});
  final bool requireMeaning;
  final Word? editingWord;
  final Future<Word?> Function()? chooseExisting;
  final Set<String> initialBooks, initialScenes;

  final String initialHeadword;
  final List<Sense> initialMeanings;
  final List<Sense> manualMeanings;

  @override
  State<AddWordDialog> createState() => _AddWordDialogState();
}

class _SenseFields {
  _SenseFields([this.original]) {
    posCtrl.text = original?.pos ?? '';
    glossCtrl.text = original?.gloss ?? '';
  }
  final Sense? original;
  final posCtrl = TextEditingController();
  final glossCtrl = TextEditingController();
  final posFocus = FocusNode();
  final glossFocus = FocusNode();

  void dispose() {
    posCtrl.dispose();
    glossCtrl.dispose();
    posFocus.dispose();
    glossFocus.dispose();
  }
}

class _AddWordDialogState extends State<AddWordDialog> {
  final _headwordCtrl = TextEditingController();
  final _headwordFocus = FocusNode();
  final _bookFocus = FocusNode();
  final _sceneFocus = FocusNode();
  final List<_SenseFields> _senses = [];
  final List<_SenseFields> _retiredSenses = [];
  List<Wordbook> _books = const [];
  List<Tag> _scenes = const [];
  List<Sense>? _meaningChoice;
  bool _saving = false;
  String? _error;
  final _selectedBooks = <String>{}, _selectedScenes = <String>{};

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_fieldKey);
    _headwordCtrl.text = widget.initialHeadword;
    _selectedBooks.addAll(widget.initialBooks);
    _selectedScenes.addAll(widget.initialScenes);
    if (widget.manualMeanings.isNotEmpty) {
      _senses.addAll(widget.manualMeanings.map(_SenseFields.new));
      if (widget.initialMeanings.isNotEmpty &&
          widget.initialMeanings.any((s) => s.source != 'manual')) {
        _meaningChoice = widget.initialMeanings;
      }
    } else if (widget.editingWord != null && widget.initialMeanings.isNotEmpty &&
        widget.initialMeanings.every((s) => s.source == 'manual')) {
      _senses.addAll(widget.initialMeanings.map(_SenseFields.new));
    } else {
      _senses.add(_SenseFields());
      if (widget.initialMeanings.isNotEmpty) _meaningChoice = widget.initialMeanings;
    }
    _loadBooks();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_fieldKey);
    _headwordCtrl.dispose();
    _headwordFocus.dispose();
    _bookFocus.dispose();
    _sceneFocus.dispose();
    for (final s in [..._senses, ..._retiredSenses]) {
      s.dispose();
    }
    super.dispose();
  }

  Future<void> _loadBooks() async {
    final books = await AppServices.wordbooks.wordbooks();
    final scenes = await AppServices.wordbooks.allTags();
    if (!mounted) return;
    setState(() {
      _books = books;
      _scenes = scenes;
    });
  }

  void _addSenseRow() {
    setState(() => _senses.add(_SenseFields()));
  }

  KeyEventResult _fieldKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
         event.logicalKey != LogicalKeyboardKey.numpadEnter)) return KeyEventResult.ignored;
    TextEditingController? controller;
    VoidCallback? next;
    if (_headwordFocus.hasFocus) { controller = _headwordCtrl; next = _onHeadwordSubmitted; }
    for (var i = 0; i < _senses.length; i++) {
      final index = i, fields = _senses[i];
      if (fields.posFocus.hasFocus) { controller = fields.posCtrl; next = () => _onPosSubmitted(index); }
      if (fields.glossFocus.hasFocus) {
        controller = fields.glossCtrl;
        next = () {
          if (HardwareKeyboard.instance.isShiftPressed) {
            _addSenseRow();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _senses.last.posFocus.requestFocus();
            });
          } else { _onGlossSubmitted(index); }
        };
      }
    }
    if (next == null || controller == null || !controller.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isControlPressed) { _save(); } else { next(); }
    return KeyEventResult.handled;
  }

  Future<void> _save() async {
    final hw = _headwordCtrl.text.trim();
    if (hw.isEmpty) return;
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // 重复检查：大小写不敏感，行首行尾空格已去掉
      final existing =
          await AppServices.words.findByNormalized(normalizeHeadword(hw));
      if (widget.editingWord == null && existing != null && await AppServices.words.isPersonal(existing.id)) {
        if (!mounted) return;
        if (widget.requireMeaning) {
          Navigator.pop(context, existing);
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('「${existing.headword}」已存在，未重复添加')),
        );
        return;
      }
      if (_meaningChoice == null &&
          widget.requireMeaning &&
          !_senses.any((s) => s.glossCtrl.text.trim().isNotEmpty)) {
        setState(() => _error = '请输入释义，或选择一个词书释义来源');
        return;
      }

      if (widget.editingWord != null) {
        final id = widget.editingWord!.id;
        final imported = _meaningChoice != null;
        final meanings = imported
            ? [for (final sense in _meaningChoice!) Sense(id: newId(), wordId: id,
                pos: sense.pos, gloss: sense.gloss, glossEn: sense.glossEn, source: sense.source)]
            : [for (var i = 0; i < _senses.length; i++)
                if (_senses[i].glossCtrl.text.trim().isNotEmpty || _senses[i].posCtrl.text.trim().isNotEmpty)
                  Sense(id: _senses[i].original?.source == 'manual' ? _senses[i].original!.id : newId(),
                    wordId: id, pos: _senses[i].posCtrl.text.trim(), gloss: _senses[i].glossCtrl.text.trim(),
                    glossEn: _senses[i].original?.glossEn, source: 'manual', rank: i)];
        final result = await AppServices.words.saveEditedWord(id, hw, meanings,
          imported: imported, books: {..._selectedBooks}, scenes: {..._selectedScenes});
        await AppServices.marks.refresh();
        if (mounted) Navigator.pop(context, result);
        return;
      }
      final word = await AppServices.words.addPersonalWord(hw);
      await AppServices.study.cardOf(word.id);
      if (_meaningChoice == null)
        for (final s in _senses) {
          final pos = s.posCtrl.text.trim();
          final gloss = s.glossCtrl.text.trim();
          if (pos.isEmpty && gloss.isEmpty) continue;
          await AppServices.words.addSense(
              Sense(id: newId(), wordId: word.id, pos: pos, gloss: gloss));
        }
      if (_meaningChoice != null) {
        final choices = _meaningChoice!
            .map((s) => Sense(
                id: newId(),
                wordId: word.id,
                pos: s.pos,
                gloss: s.gloss,
                glossEn: s.glossEn,
                source: s.source))
            .toList();
        await AppServices.words.storeMeaningChoice(choices);
        await AppServices.words
            .selectMeaningSource(word.id, choices.first.source);
      } else if (_senses.any((s) => s.glossCtrl.text.trim().isNotEmpty)) {
        await AppServices.words.selectMeaningSource(word.id, 'manual');
      }
      for (final book in _selectedBooks) {
        await AppServices.wordbooks.addEntry(book, word.id);
      }
      for (final scene in _selectedScenes) {
        await AppServices.wordbooks.tagWord(word.id, scene);
      }
      if (mounted) Navigator.pop(context, word);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _newScene() async {
    final name = await requestCollectionName(context, '场景');
    if (name == null) return;
    final tag = await AppServices.wordbooks.ensureTag(name);
    await _loadBooks();
    if (mounted) setState(() => _selectedScenes.add(tag.id));
  }

  void _onHeadwordSubmitted() {
    if (_meaningChoice != null) { _bookFocus.requestFocus(); return; }
    if (_senses.isEmpty) _addSenseRow();
    _senses.first.posFocus.requestFocus();
  }

  void _onPosSubmitted(int i) {
    _senses[i].glossFocus.requestFocus();
  }

  void _onGlossSubmitted(int i) {
    _bookFocus.requestFocus();
  }

  KeyEventResult _onGlossKey(int i, KeyEvent event) {
    if (!_senses[i].glossCtrl.value.composing.isCollapsed) return KeyEventResult.ignored;
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.enter) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        _addSenseRow();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _senses.last.posFocus.requestFocus();
        });
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Future<void> _newBook() async {
    final name = await requestCollectionName(context, '词书');
    if (name == null) return;
    final book = await AppServices.wordbooks.createWordbook(name);
    await _loadBooks();
    if (mounted) setState(() => _selectedBooks.add(book.id));
  }

  Future<void> _chooseBookMeaning() async {
    final hw = _headwordCtrl.text.trim();
    if (hw.isEmpty) return;
    final existing = await AppServices.words.findByNormalized(normalizeHeadword(hw));
    if (!mounted) return;
    final choice = await chooseMeaning(context, hw, existing?.id ?? 'pending');
    if (choice != null && mounted) setState(() => _meaningChoice = choice);
  }

  void _editBookMeaning() {
    final choice = _meaningChoice;
    if (choice == null) return;
    _retiredSenses.addAll(_senses);
    setState(() {
      _senses.clear();
      for (final sense in choice) {
        final fields = _SenseFields(sense);
        _senses.add(fields);
      }
      _meaningChoice = null;
    });
  }

  Widget _senseInputs(int i) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('词性', style: TextStyle(fontSize: 16)), const SizedBox(height: 8),
        TextField(controller: _senses[i].posCtrl, focusNode: _senses[i].posFocus,
          style: controlTextStyle.copyWith(fontSize: 16), textInputAction: TextInputAction.next,
          onSubmitted: (_) => _onPosSubmitted(i),
          decoration: const InputDecoration(hintText: 'n. / v.', isDense: true)),
      ])),
      const SizedBox(width: 12),
      Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('中文释义', style: TextStyle(fontSize: 16)), const SizedBox(height: 8),
        Focus(onKeyEvent: (_, event) => _onGlossKey(i, event),
          child: TextField(controller: _senses[i].glossCtrl, focusNode: _senses[i].glossFocus,
            style: controlTextStyle.copyWith(fontSize: 16), textInputAction: TextInputAction.next,
            onSubmitted: (_) => _onGlossSubmitted(i),
            decoration: const InputDecoration(isDense: true))),
      ])),
      if (_senses.length > 1) Padding(padding: const EdgeInsets.only(left: 8, top: 28),
        child: IconButton(tooltip: '移除此释义', onPressed: () => setState(() {
          _retiredSenses.add(_senses.removeAt(i));
        }), icon: const Icon(Icons.remove, size: 17))),
    ]),
  );

  Widget _heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Text(text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)));

  @override
  Widget build(BuildContext context) => DialogStepScope(child: WordDetailControls(child: AlertDialog(
    title: Builder(builder: (context) {
      final actions = Wrap(spacing: 8, runSpacing: 8, children: [
        if (widget.chooseExisting != null)
          OutlinedButton(onPressed: () async {
            final word = await widget.chooseExisting!();
            if (mounted && word != null) Navigator.pop(context, word);
          }, child: const Text('选择已有词条')),
        OutlinedButton.icon(onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close, size: 17), label: const Text('关闭')),
      ]);
      return MediaQuery.sizeOf(context).width >= 700
        ? Row(children: [Expanded(child: Text(widget.editingWord == null ? '添加单词' : '编辑单词')), actions])
        : Wrap(spacing: 12, runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [Text(widget.editingWord == null ? '添加单词' : '编辑单词'), actions]);
    }),
    content: SizedBox(width: 620, child: SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        _heading('单词与释义'),
        const Text('英文单词 / 短语', style: TextStyle(fontSize: 16)),
        const SizedBox(height: 8),
        TextField(style: controlTextStyle.copyWith(fontSize: 16), controller: _headwordCtrl, focusNode: _headwordFocus,
          key: const ValueKey('add-headword'), autofocus: true,
          textInputAction: TextInputAction.next,
          onChanged: (_) { if (widget.editingWord == null && _meaningChoice != null) setState(() => _meaningChoice = null); },
          onSubmitted: (_) => _onHeadwordSubmitted(),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder())),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ChoiceChip(label: const Text('手动输入释义'), selected: _meaningChoice == null,
            onSelected: (_) => setState(() => _meaningChoice = null)),
          ChoiceChip(label: const Text('选择词书释义'), selected: _meaningChoice != null,
            onSelected: (_) => _chooseBookMeaning()),
        ]),
        const SizedBox(height: 12),
        if (_meaningChoice != null) ...[
          Container(padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12)),
            child: SelectableText(_meaningChoice!.map(definitionLines).join('\n'),
              style: const TextStyle(fontSize: 16, height: 1.6))),
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
            onPressed: _editBookMeaning, icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('在词书释义基础上修改'))),
        ] else ...[
          for (var i = 0; i < _senses.length; i++) _senseInputs(i),
          Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
            onPressed: _addSenseRow, icon: const Icon(Icons.add, size: 17), label: const Text('添加词性'))),
        ],
        const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Divider()),
        _heading('收录位置'),
        WordCollectionSelect(label: '词书', focusNode: _bookFocus,
          options: [for (final b in _books) (id: b.id, name: b.name)],
          selected: _selectedBooks,
          onChanged: (values) => setState(() { _selectedBooks..clear()..addAll(values); }),
          onDone: () => _sceneFocus.requestFocus(), onCreate: _newBook),
        const SizedBox(height: 16),
        WordCollectionSelect(label: '场景', focusNode: _sceneFocus,
          options: [for (final t in _scenes) (id: t.id, name: t.name)],
          selected: _selectedScenes,
          onChanged: (values) => setState(() { _selectedScenes..clear()..addAll(values); }),
          onDone: _save, onCreate: _newScene),
      ]))),
    actions: [SizedBox(width: 620, child: Wrap(
      alignment: WrapAlignment.spaceBetween, runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text('Tab 切换 · Enter 下一项 / 保存 · 空格多选',
          style: controlTextStyle.copyWith(fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant)),
      Row(mainAxisSize: MainAxisSize.min, children: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        const SizedBox(width: 10),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? '保存中…' : '保存')),
      ]),
    ]))],
  )));
}
