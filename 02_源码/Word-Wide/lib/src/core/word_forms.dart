import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

const _groups =
    'be:is,am,are,was,were,been,being;have:has,had;do:does,did,done;go:goes,went,gone;see:saw,seen;take:took,taken;give:gave,given;make:made;get:got,gotten;come:came;run:ran;write:wrote,written;speak:spoke,spoken;eat:ate,eaten;drink:drank,drunk;begin:began,begun;break:broke,broken;bring:brought;buy:bought;catch:caught;choose:chose,chosen;drive:drove,driven;fall:fell,fallen;feel:felt;find:found;fly:flew,flown;forget:forgot,forgotten;grow:grew,grown;hear:heard;hold:held;keep:kept;know:knew,known;leave:left;lose:lost;meet:met;pay:paid;ride:rode,ridden;rise:rose,risen;say:said;sell:sold;send:sent;sing:sang,sung;sit:sat;sleep:slept;stand:stood;swim:swam,swum;teach:taught;tell:told;think:thought;understand:understood;wear:wore,worn;win:won;build:built;lead:led;draw:drew,drawn;throw:threw,thrown;fight:fought;seek:sought;shake:shook,shaken;wake:woke,woken;hide:hid,hidden;lie:lay,lain;lay:laid;child:children;person:people;man:men;woman:women;mouse:mice;goose:geese;tooth:teeth;foot:feet;ox:oxen;analysis:analyses;crisis:crises;phenomenon:phenomena;criterion:criteria;leaf:leaves;knife:knives;life:lives;wife:wives;wolf:wolves;shelf:shelves;half:halves';
Map<String, Set<String>> get irregularForms {
  final result = <String, Set<String>>{};
  for (final line in _groups.split(';')) {
    final parts = line.split(':');
    for (final form in parts[1].split(',')) {
      result.putIfAbsent(form, () => {}).add(parts[0]);
    }
  }
  return result;
}

Set<String> regularWordRoots(String word) {
  final out = <String>{};
  void strip(String suffix) {
    if (word.endsWith(suffix) && word.length > suffix.length + 2) {
      final stem = word.substring(0, word.length - suffix.length);
      out.add(stem);
      if (suffix == 'ed' || suffix == 'ing') {
        out.add('${stem}e');
        if (stem.length > 2 && stem[stem.length - 1] == stem[stem.length - 2])
          out.add(stem.substring(0, stem.length - 1));
      }
    }
  }

  if (word.endsWith('ies')) out.add('${word.substring(0, word.length - 3)}y');
  if (word.endsWith('ied')) out.add('${word.substring(0, word.length - 3)}y');
  if (word.endsWith('ying')) out.add('${word.substring(0, word.length - 4)}ie');
  strip('s');
  strip('es');
  strip('ed');
  strip('ing');
  out.remove(word);
  return out;
}

class WordFormResolver {
  WordFormResolver(this.db);
  final Database db;
  static Map<String, String>? _lexicon;
  static Future<Map<String, String>> _load() async {
    final result = <String, String>{};
    for (final group in _groups.split(';'))
      result[group.split(':').first] = 'n. / v.';
    for (final word
        in 'study stop play work walk talk look watch listen open close love live move use change try carry ask answer call help learn need want wait start finish turn show push pull jump travel visit enjoy dance smile hope plan bake shop sit cut put hit read set let hurt cost shut speak happen create add save select link read mark type share search fold pin return enter care clean rain snow cook drive wake follow cover offer allow order prefer refer occur join check test draw paint laugh cry reach pass miss wash kiss fill drop nod rub fix mix dream count explain develop improve decide invite notice provide receive agree appear remember believe become stay die tie dry copy apply reply marry hurry worry touch wish dress cross guess buzz go do make have be come get keep know leave find feel hold meet pay sell send build understand wear win'
            .split(' ')) result.putIfAbsent(word, () => 'v.');
    for (final word
        in 'cat dog book word car house tree star student teacher class box bus dish baby city story family friend chair table room school computer day year month week hour eye ear hand leg head idea name letter number picture question problem country job game team person child news'
            .split(' ')) result.putIfAbsent(word, () => 'n.');
    for (final name in ['cet4', 'cet6']) {
      final data =
          jsonDecode(await rootBundle.loadString('assets/wordbooks/$name.json'))
              as List;
      for (final row in data) {
        result[(row['word'] as String).toLowerCase()] =
            row['part_of_speech'] as String? ?? '';
      }
    }
    return result;
  }

  Future<List<String>> resolve(String selected) async {
    final word = selected.trim().toLowerCase();
    if (!RegExp(r'^[a-z]+$').hasMatch(word) || word.length < 2)
      return [selected.trim()];
    final irregular = irregularForms[word] ?? <String>{};
    final candidates = {word, ...irregular, ...regularWordRoots(word)};
    final lexicon = _lexicon ??= await _load();
    final rows = await db.rawQuery(
        'SELECT DISTINCT normalized FROM word WHERE deleted=0 AND normalized IN (${List.filled(candidates.length, '?').join(',')})',
        candidates.toList());
    final own = rows.map((r) => r['normalized'] as String).toSet();
    bool viable(String s) =>
        own.contains(s) ||
        (lexicon.containsKey(s) &&
            RegExp(r'(^|[ /])(?:n|v|vt|vi)\.?').hasMatch(lexicon[s]!));
    final roots =
        {...irregular, ...regularWordRoots(word).where(viable)}.toList();
    if (roots.isEmpty) return [selected.trim()];
    if (own.contains(word) || lexicon.containsKey(word))
      return [word, ...roots];
    return roots;
  }
}
