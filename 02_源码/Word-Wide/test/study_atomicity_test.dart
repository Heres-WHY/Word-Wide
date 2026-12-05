import 'package:flutter_test/flutter_test.dart';
import 'package:english_vocab/src/data/repositories/word_repository.dart';
import 'package:english_vocab/src/data/repositories/study_repository.dart';
import 'package:english_vocab/src/learning/learning_service.dart';

import 'test_db.dart';

import 'package:sqflite/sqflite.dart' show Database;
import 'package:english_vocab/src/sync/sync_engine.dart';
import 'package:english_vocab/src/sync/transports/sync_transport.dart';
import 'package:english_vocab/src/learning/srs.dart';

class _NoNetworkTransport extends SyncTransport {
  @override
  Future<List<String>> listFiles() async =>
      throw UnsupportedError('No network in atomicity tests');
  @override
  Future<String> read(String name) async =>
      throw UnsupportedError('No network');
  @override
  Future<void> write(String name, String content) async =>
      throw UnsupportedError('No network');
  @override
  Future<void> delete(String name) async =>
      throw UnsupportedError('No network');
}

Future<
  ({
    Database db,
    StudyRepository study,
    LearningService service,
    String wordId,
    String taskId,
  })
>
_fixture({bool existingCard = true, bool withSync = false}) async {
  final db = await newTestDb();
  addTearDown(db.close);
  final words = WordRepository(db);
  final sync = withSync
      ? SyncEngine(
          db: db,
          deviceId: 'test-transaction',
          transport: _NoNetworkTransport(),
        )
      : null;
  final study = StudyRepository(db, sync: sync);
  final service = LearningService(
    db: db,
    study: study,
    words: words,
    scheduler: SimpleSrsScheduler(now: () => DateTime.utc(2026, 12, 1)),
  );
  final word = await words.addPersonalWord('atomicity');
  if (existingCard) await study.cardOf(word.id);
  await service.generateTodayTasks();
  final task = (await db.query(
    'daily_task',
    where: 'word_id=?',
    whereArgs: [word.id],
  )).single;
  return (
    db: db,
    study: study,
    service: service,
    wordId: word.id,
    taskId: task['id'] as String,
  );
}

Future<Map<String, List<Map<String, Object?>>>> _snapshot(Database db) async =>
    {
      for (final table in [
        'study_card',
        'review_event',
        'daily_task',
        'sync_operation',
      ])
        table: await db.query(table, orderBy: 'id'),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'learning action must roll back card, event and task as one unit',
    () async {
      final db = await newTestDb();
      addTearDown(db.close);
      final words = WordRepository(db), study = StudyRepository(db);
      final learning = LearningService(db: db, study: study, words: words);
      final word = await words.addPersonalWord('atomicity');
      final before = await study.cardOf(word.id);
      await learning.generateTodayTasks();
      final task = (await learning.pendingToday()).single.task!;
      await db.execute(
        "CREATE TRIGGER audit_fail_review BEFORE INSERT ON review_event BEGIN SELECT RAISE(ABORT, 'audit injected event failure'); END",
      );
      await expectLater(
        learning.studyWord(word.id, 'good', taskId: task.id),
        throwsA(anything),
      );
      final after = await study.cardOf(word.id);
      expect(
        after.toMap(),
        before.toMap(),
        reason: 'Failed event insertion must not advance the learning card',
      );
      expect(
        await db.query(
          'review_event',
          where: 'word_id=?',
          whereArgs: [word.id],
        ),
        isEmpty,
      );
      final tasks = await db.query(
        'daily_task',
        where: 'id=?',
        whereArgs: [task.id],
      );
      expect(tasks.single['state'], 'pending');
    },
  );
  for (final failure in [
    'card-update',
    'ignored-card-update',
    'task-update',
    'ignored-task-update',
  ]) {
    test('$failure rolls back the complete learning action', () async {
      final f = await _fixture();
      final before = await _snapshot(f.db);
      final target = failure.endsWith('card-update')
          ? 'study_card'
          : 'daily_task';
      final rejection = failure.startsWith('ignored-')
          ? 'IGNORE'
          : "ABORT, 'audit injected failure'";
      await f.db.execute(
        'CREATE TRIGGER audit_fail BEFORE UPDATE ON $target BEGIN SELECT RAISE($rejection); END',
      );
      await expectLater(
        f.service.studyWord(f.wordId, 'good', taskId: f.taskId),
        throwsA(anything),
      );
      expect(await _snapshot(f.db), before);
      await f.db.execute('DROP TRIGGER audit_fail');
      await f.service.studyWord(f.wordId, 'good', taskId: f.taskId);
      expect((await f.db.query('review_event')).length, 1);
      expect((await f.db.query('daily_task')).single['state'], 'done');
    });
  }
  test('failed first review leaves no lazily created card or event', () async {
    final f = await _fixture(existingCard: false);
    final before = await _snapshot(f.db);
    expect(before['study_card'], isEmpty);
    await f.db.execute(
      "CREATE TRIGGER audit_fail BEFORE INSERT ON review_event BEGIN SELECT RAISE(ABORT, 'fail event'); END",
    );
    await expectLater(
      f.service.studyWord(f.wordId, 'good', taskId: f.taskId),
      throwsA(anything),
    );
    expect(await _snapshot(f.db), before);
    await f.db.execute('DROP TRIGGER audit_fail');
    await f.service.studyWord(f.wordId, 'good', taskId: f.taskId);
    expect((await f.db.query('study_card')).length, 1);
    expect((await f.db.query('review_event')).single['is_first_learning'], 1);
  });
  for (final rating in ['again', 'hard', 'good', 'easy']) {
    test('$rating commits a consistent card, event and task', () async {
      final f = await _fixture();
      await f.service.studyWord(f.wordId, rating, taskId: f.taskId);
      final card = (await f.db.query('study_card')).single;
      final event = (await f.db.query('review_event')).single;
      expect(card['state'], rating == 'again' ? 'learning' : 'reviewing');
      expect(event['rating'], rating);
      expect(event['prev_state'], 'new');
      expect(event['next_state'], card['state']);
      expect(event['next_due_at'], card['due_at']);
      expect(event['is_first_learning'], 1);
      expect((await f.db.query('daily_task')).single['state'], 'done');
    });
  }
  test('invalid rating rolls back creation of a new card', () async {
    final f = await _fixture(existingCard: false);
    final before = await _snapshot(f.db);
    await expectLater(
      f.service.studyWord(f.wordId, 'invalid', taskId: f.taskId),
      throwsArgumentError,
    );
    expect(await _snapshot(f.db), before);
  });
  test('paused card cannot partially record a review', () async {
    final f = await _fixture();
    await f.study.setPaused(f.wordId, true);
    final before = await _snapshot(f.db);
    await expectLater(
      f.service.studyWord(f.wordId, 'good', taskId: f.taskId),
      throwsStateError,
    );
    expect(await _snapshot(f.db), before);
  });
  for (final missing in [true, false]) {
    test(
      missing
          ? 'missing task does not advance a card'
          : 'a task for another word cannot be completed',
      () async {
        final f = await _fixture(existingCard: false);
        final other = await WordRepository(f.db).addPersonalWord('other');
        final before = await _snapshot(f.db);
        await expectLater(
          f.service.studyWord(
            missing ? f.wordId : other.id,
            'good',
            taskId: missing ? 'missing' : f.taskId,
          ),
          throwsStateError,
        );
        expect(await _snapshot(f.db), before);
      },
    );
  }
  test(
    'intentional repeated learning without a task keeps separate events',
    () async {
      final f = await _fixture();
      await f.service.studyWord(f.wordId, 'good');
      await f.service.studyWord(f.wordId, 'good');
      final events = await f.db.query('review_event');
      expect(events.length, 2);
      expect(events.map((e) => e['is_first_learning']).toList(), [1, 0]);
      expect((await f.db.query('study_card')).length, 1);
      expect((await f.db.query('daily_task')).single['state'], 'pending');
    },
  );
  test(
    'legacy sync logs join the transaction and roll back with learning',
    () async {
      final f = await _fixture(withSync: true);
      final before = await _snapshot(f.db);
      await f.db.execute(
        "CREATE TRIGGER audit_fail BEFORE INSERT ON sync_operation WHEN NEW.entity='review_event' BEGIN SELECT RAISE(ABORT, 'fail sync log'); END",
      );
      await expectLater(
        f.service.studyWord(f.wordId, 'good', taskId: f.taskId),
        throwsA(anything),
      );
      expect(await _snapshot(f.db), before);
      await f.db.execute('DROP TRIGGER audit_fail');
      await f.service.studyWord(f.wordId, 'good', taskId: f.taskId);
      expect(
        (await f.db.query('sync_operation')).length,
        before['sync_operation']!.length + 3,
      );
      expect((await f.db.query('review_event')).length, 1);
      expect((await f.db.query('daily_task')).single['state'], 'done');
    },
  );
}
