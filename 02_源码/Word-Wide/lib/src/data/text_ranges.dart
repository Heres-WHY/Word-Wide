import 'package:sqflite/sqflite.dart';

/// All offsets use Dart/Flutter UTF-16 indices, never SQLite character counts.
({int start, int end, String status}) moveTextRange(
    String oldText, String newText, int start, int end,
    {bool editable = false}) {
  if (start < 0 || end <= start || end > oldText.length)
    return (start: start, end: end, status: 'unresolved');
  if (oldText == newText) return (start: start, end: end, status: 'active');
  var prefix = 0;
  while (prefix < oldText.length &&
      prefix < newText.length &&
      oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < oldText.length - prefix &&
      suffix < newText.length - prefix &&
      oldText.codeUnitAt(oldText.length - 1 - suffix) ==
          newText.codeUnitAt(newText.length - 1 - suffix)) {
    suffix++;
  }
  final oldEnd = oldText.length - suffix,
      delta = newText.length - oldText.length;
  if (end <= prefix) return (start: start, end: end, status: 'active');
  if (start >= oldEnd)
    return (start: start + delta, end: end + delta, status: 'active');
  if (editable &&
      prefix <= start &&
      oldEnd >= end &&
      newText.length - suffix == prefix)
    return (start: start, end: start, status: 'deleted');
  if (editable && prefix >= start && oldEnd <= end) {
    final stop = end + delta;
    return (
      start: start,
      end: stop,
      status: stop <= start ? 'deleted' : 'active'
    );
  }
  // A changed span never silently moves to an unrelated equal string.
  final selected = oldText.substring(start, end),
      before = oldText.substring((start - 24).clamp(0, start), start),
      after = oldText.substring(end, (end + 24).clamp(end, oldText.length));
  final candidates = <int>[];
  var p = 0;
  while (p <= newText.length - selected.length) {
    final i = newText.indexOf(selected, p);
    if (i < 0) break;
    final left = newText.substring((i - before.length).clamp(0, i), i),
        right = newText.substring(
            i + selected.length,
            (i + selected.length + after.length)
                .clamp(i + selected.length, newText.length));
    if ((before.isNotEmpty || after.isNotEmpty) &&
        left == before &&
        right == after) candidates.add(i);
    p = i + 1;
  }
  if (candidates.length == 1)
    return (
      start: candidates.single,
      end: candidates.single + selected.length,
      status: 'active'
    );
  return (start: start, end: end, status: 'unresolved');
}

Future<void> rebaseUsageItems(DatabaseExecutor db, String scope, String ownerId,
    String oldText, String newText) async {
  if (oldText == newText) return;
  final rows = await db.query('usage_item',
      where: 'scope=? AND owner_id=? AND status=?',
      whereArgs: [scope, ownerId, 'active']);
  for (final row in rows) {
    final moved = moveTextRange(
        oldText, newText, row['start_pos'] as int, row['end_pos'] as int,
        editable: true);
    await db.update(
        'usage_item',
        {
          'start_pos': moved.start,
          'end_pos': moved.end,
          'status': moved.status,
          if (moved.status == 'active')
            'text': newText.substring(moved.start, moved.end)
        },
        where: 'id=?',
        whereArgs: [row['id']]);
  }
}
