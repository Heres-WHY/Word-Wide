/// 数据模型层。所有关键记录携带稳定 ID、时间戳与来源（source）。
/// 时间字段统一使用 epoch 毫秒（int）。删除使用 deleted 软删除标记。

int nowMs() => DateTime.now().millisecondsSinceEpoch;

class Word {
  final String id;
  final String headword;
  final String normalized;
  final String kind; // word | phrase
  final String source; // manual | wordbook | ai | dictionary | import
  final int createdAt;
  final int updatedAt;
  final bool deleted;

  const Word({
    required this.id,
    required this.headword,
    required this.normalized,
    this.kind = 'word',
    this.source = 'manual',
    required this.createdAt,
    required this.updatedAt,
    this.deleted = false,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'headword': headword,
        'normalized': normalized,
        'kind': kind,
        'source': source,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted': deleted ? 1 : 0,
      };

  factory Word.fromMap(Map<String, Object?> m) => Word(
        id: m['id'] as String,
        headword: m['headword'] as String,
        normalized: m['normalized'] as String,
        kind: m['kind'] as String? ?? 'word',
        source: m['source'] as String? ?? 'manual',
        createdAt: m['created_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
        deleted: (m['deleted'] as int? ?? 0) == 1,
      );
}

class Sense {
  final String id;
  final String wordId;
  final String pos; // part of speech
  final String gloss;
  final String? glossEn;
  final int rank;
  final String source;

  const Sense({
    required this.id,
    required this.wordId,
    required this.pos,
    required this.gloss,
    this.glossEn,
    this.rank = 0,
    this.source = 'manual',
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'word_id': wordId,
        'pos': pos,
        'gloss': gloss,
        'gloss_en': glossEn,
        'rank': rank,
        'source': source,
      };

  factory Sense.fromMap(Map<String, Object?> m) => Sense(
        id: m['id'] as String,
        wordId: m['word_id'] as String,
        pos: m['pos'] as String,
        gloss: m['gloss'] as String,
        glossEn: m['gloss_en'] as String?,
        rank: m['rank'] as int? ?? 0,
        source: m['source'] as String? ?? 'manual',
      );
}

class Pronunciation {
  final String id;
  final String wordId;
  final String accent; // uk | us
  final String? ipa;
  final String? audioUrl;
  final String source; // dictionary | tts | manual

  const Pronunciation({
    required this.id,
    required this.wordId,
    required this.accent,
    this.ipa,
    this.audioUrl,
    this.source = 'dictionary',
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'word_id': wordId,
        'accent': accent,
        'ipa': ipa,
        'audio_url': audioUrl,
        'source': source,
      };

  factory Pronunciation.fromMap(Map<String, Object?> m) => Pronunciation(
        id: m['id'] as String,
        wordId: m['word_id'] as String,
        accent: m['accent'] as String,
        ipa: m['ipa'] as String?,
        audioUrl: m['audio_url'] as String?,
        source: m['source'] as String? ?? 'dictionary',
      );
}

class Note {
  final String id;
  final String wordId;
  final String markdown;
  final int updatedAt;

  const Note({
    required this.id,
    required this.wordId,
    this.markdown = '',
    required this.updatedAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'word_id': wordId,
        'markdown': markdown,
        'updated_at': updatedAt,
      };

  factory Note.fromMap(Map<String, Object?> m) => Note(
        id: m['id'] as String,
        wordId: m['word_id'] as String,
        markdown: m['markdown'] as String? ?? '',
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

class Example {
  final String id;
  final String wordId;
  final String en;
  final String? zh;
  final String source;
  final String? remark;
  final int addedAt;
  final bool favorite;
  final int sort;
  final bool isPrimary;
  final String? inflectedForm;

  const Example({
    required this.id,
    required this.wordId,
    required this.en,
    this.zh,
    this.source = 'manual',
    this.remark,
    required this.addedAt,
    this.favorite = false,
    this.sort = 0,
    this.isPrimary = false,
    this.inflectedForm,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'word_id': wordId,
        'en': en,
        'zh': zh,
        'source': source,
        'remark': remark,
        'added_at': addedAt,
        'favorite': favorite ? 1 : 0,
        'sort': sort,
        'is_primary': isPrimary ? 1 : 0,
        'inflected_form': inflectedForm,
      };

  factory Example.fromMap(Map<String, Object?> m) => Example(
        id: m['id'] as String,
        wordId: m['word_id'] as String,
        en: m['en'] as String,
        zh: m['zh'] as String?,
        source: m['source'] as String? ?? 'manual',
        remark: m['remark'] as String?,
        addedAt: m['added_at'] as int? ?? 0,
        favorite: (m['favorite'] as int? ?? 0) == 1,
        sort: m['sort'] as int? ?? 0,
        isPrimary: (m['is_primary'] as int? ?? 0) == 1,
        inflectedForm: m['inflected_form'] as String?,
      );
}

/// 词汇关系：派生/近义/反义/搭配/易混/普通双链。direction 表示方向类型（如 base/derived）。
class WordRelation {
  final String id;
  final String fromWordId;
  final String toWordId;
  final String
      type; // derivation | synonym | antonym | collocation | confusable | link
  final String source; // manual | dictionary | ai
  final String? note;
  final String? direction;

  const WordRelation({
    required this.id,
    required this.fromWordId,
    required this.toWordId,
    required this.type,
    this.source = 'manual',
    this.note,
    this.direction,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'from_word_id': fromWordId,
        'to_word_id': toWordId,
        'type': type,
        'source': source,
        'note': note,
        'direction': direction,
      };

  factory WordRelation.fromMap(Map<String, Object?> m) => WordRelation(
        id: m['id'] as String,
        fromWordId: m['from_word_id'] as String,
        toWordId: m['to_word_id'] as String,
        type: m['type'] as String,
        source: m['source'] as String? ?? 'manual',
        note: m['note'] as String?,
        direction: m['direction'] as String?,
      );
}

class WordFamily {
  final String id;
  final String name;
  final String markdown; // 词族共享用法，单一逻辑副本
  final int createdAt;
  final int updatedAt;
  final bool deleted;

  const WordFamily({
    required this.id,
    required this.name,
    this.markdown = '',
    required this.createdAt,
    required this.updatedAt,
    this.deleted = false,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'markdown': markdown,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted': deleted ? 1 : 0,
      };

  factory WordFamily.fromMap(Map<String, Object?> m) => WordFamily(
        id: m['id'] as String,
        name: m['name'] as String,
        markdown: m['markdown'] as String? ?? '',
        createdAt: m['created_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
        deleted: (m['deleted'] as int? ?? 0) == 1,
      );
}

class WordFamilyMember {
  final String id;
  final String familyId;
  final String wordId;
  final int createdAt;

  const WordFamilyMember({
    required this.id,
    required this.familyId,
    required this.wordId,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'family_id': familyId,
        'word_id': wordId,
        'created_at': createdAt,
      };

  factory WordFamilyMember.fromMap(Map<String, Object?> m) => WordFamilyMember(
        id: m['id'] as String,
        familyId: m['family_id'] as String,
        wordId: m['word_id'] as String,
        createdAt: m['created_at'] as int? ?? 0,
      );
}

/// 用法笔记。scope = word（单词专属，word_id 关联）| family（词族共享，family_id 关联）。
class UsageNote {
  final String id;
  final String scope;
  final String? wordId;
  final String? familyId;
  final String markdown;
  final String source; // manual | dictionary | ai
  final int updatedAt;

  const UsageNote({
    required this.id,
    required this.scope,
    this.wordId,
    this.familyId,
    this.markdown = '',
    this.source = 'manual',
    required this.updatedAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'scope': scope,
        'word_id': wordId,
        'family_id': familyId,
        'markdown': markdown,
        'source': source,
        'updated_at': updatedAt,
      };

  factory UsageNote.fromMap(Map<String, Object?> m) => UsageNote(
        id: m['id'] as String,
        scope: m['scope'] as String,
        wordId: m['word_id'] as String?,
        familyId: m['family_id'] as String?,
        markdown: m['markdown'] as String? ?? '',
        source: m['source'] as String? ?? 'manual',
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

class Wordbook {
  final String id;
  final String name;
  final String? description;
  final String source;

  const Wordbook({
    required this.id,
    required this.name,
    this.description,
    this.source = 'builtin',
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'description': description,
        'source': source,
      };

  factory Wordbook.fromMap(Map<String, Object?> m) => Wordbook(
        id: m['id'] as String,
        name: m['name'] as String,
        description: m['description'] as String?,
        source: m['source'] as String? ?? 'builtin',
      );
}

class Unit {
  final String id;
  final String wordbookId;
  final String name;
  final int sort;

  const Unit({
    required this.id,
    required this.wordbookId,
    required this.name,
    this.sort = 0,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'wordbook_id': wordbookId,
        'name': name,
        'sort': sort,
      };

  factory Unit.fromMap(Map<String, Object?> m) => Unit(
        id: m['id'] as String,
        wordbookId: m['wordbook_id'] as String,
        name: m['name'] as String,
        sort: m['sort'] as int? ?? 0,
      );
}

class WordbookEntry {
  final String id;
  final String wordbookId;
  final String? unitId;
  final String wordId;
  final int sort;
  final int? originalOrder;

  const WordbookEntry({
    required this.id,
    required this.wordbookId,
    this.unitId,
    required this.wordId,
    this.sort = 0,
    this.originalOrder,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'wordbook_id': wordbookId,
        'unit_id': unitId,
        'word_id': wordId,
        'sort': sort,
        'original_order': originalOrder,
      };

  factory WordbookEntry.fromMap(Map<String, Object?> m) => WordbookEntry(
        id: m['id'] as String,
        wordbookId: m['wordbook_id'] as String,
        unitId: m['unit_id'] as String?,
        wordId: m['word_id'] as String,
        sort: m['sort'] as int? ?? 0,
        originalOrder: m['original_order'] as int?,
      );
}

class Tag {
  final String id;
  final String name;
  final int? color;

  const Tag({required this.id, required this.name, this.color});

  Map<String, Object?> toMap() => {'id': id, 'name': name, 'color': color};

  factory Tag.fromMap(Map<String, Object?> m) => Tag(
        id: m['id'] as String,
        name: m['name'] as String,
        color: m['color'] as int?,
      );
}

/// 学习卡片（记忆卡片 + 复习状态）。与 Word / QuizAttempt 严格区分。
class StudyCard {
  final String id;
  final String wordId;
  final String state; // new | learning | reviewing | mastered | paused
  final String? srsData; // 算法状态（JSON），算法可替换
  final int? dueAt;
  final int? lastReviewedAt;
  final int lapses;

  const StudyCard({
    required this.id,
    required this.wordId,
    this.state = 'new',
    this.srsData,
    this.dueAt,
    this.lastReviewedAt,
    this.lapses = 0,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'word_id': wordId,
        'state': state,
        'srs_data': srsData,
        'due_at': dueAt,
        'last_reviewed_at': lastReviewedAt,
        'lapses': lapses,
      };

  factory StudyCard.fromMap(Map<String, Object?> m) => StudyCard(
        id: m['id'] as String,
        wordId: m['word_id'] as String,
        state: m['state'] as String? ?? 'new',
        srsData: m['srs_data'] as String?,
        dueAt: m['due_at'] as int?,
        lastReviewedAt: m['last_reviewed_at'] as int?,
        lapses: m['lapses'] as int? ?? 0,
      );
}

class DailyTask {
  final String id;
  final String date; // yyyy-MM-dd
  final String wordId;
  final String kind; // new | review | manual
  final String state; // pending | done | skipped
  final int sort;

  const DailyTask({
    required this.id,
    required this.date,
    required this.wordId,
    required this.kind,
    this.state = 'pending',
    this.sort = 0,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'date': date,
        'word_id': wordId,
        'kind': kind,
        'state': state,
        'sort': sort,
      };

  factory DailyTask.fromMap(Map<String, Object?> m) => DailyTask(
        id: m['id'] as String,
        date: m['date'] as String,
        wordId: m['word_id'] as String,
        kind: m['kind'] as String,
        state: m['state'] as String? ?? 'pending',
        sort: m['sort'] as int? ?? 0,
      );
}

class ReviewEvent {
  final String id;
  final String wordId;
  final int reviewedAt;
  final String mode; // learn | review | quiz
  final String rating; // again | hard | good | easy
  final bool isFirstLearning;
  final String? prevState;
  final String? nextState;
  final int? nextDueAt;

  const ReviewEvent({
    required this.id,
    required this.wordId,
    required this.reviewedAt,
    required this.mode,
    required this.rating,
    this.isFirstLearning = false,
    this.prevState,
    this.nextState,
    this.nextDueAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'word_id': wordId,
        'reviewed_at': reviewedAt,
        'mode': mode,
        'rating': rating,
        'is_first_learning': isFirstLearning ? 1 : 0,
        'prev_state': prevState,
        'next_state': nextState,
        'next_due_at': nextDueAt,
      };

  factory ReviewEvent.fromMap(Map<String, Object?> m) => ReviewEvent(
        id: m['id'] as String,
        wordId: m['word_id'] as String,
        reviewedAt: m['reviewed_at'] as int,
        mode: m['mode'] as String,
        rating: m['rating'] as String,
        isFirstLearning: (m['is_first_learning'] as int? ?? 0) == 1,
        prevState: m['prev_state'] as String?,
        nextState: m['next_state'] as String?,
        nextDueAt: m['next_due_at'] as int?,
      );
}

class QuizSession {
  final String id;
  final int startedAt;
  final int? finishedAt;
  final String scope;
  final int total;
  final int correct;

  const QuizSession({
    required this.id,
    required this.startedAt,
    this.finishedAt,
    this.scope = '',
    this.total = 0,
    this.correct = 0,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'started_at': startedAt,
        'finished_at': finishedAt,
        'scope': scope,
        'total': total,
        'correct': correct,
      };
}

class QuizAttempt {
  final String id;
  final String sessionId;
  final String wordId;
  final String optionsJson;
  final String? selectedId;
  final String correctId;
  final bool isCorrect;
  final int answeredAt;

  const QuizAttempt({
    required this.id,
    required this.sessionId,
    required this.wordId,
    required this.optionsJson,
    this.selectedId,
    required this.correctId,
    this.isCorrect = false,
    required this.answeredAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'session_id': sessionId,
        'word_id': wordId,
        'options_json': optionsJson,
        'selected_id': selectedId,
        'correct_id': correctId,
        'is_correct': isCorrect ? 1 : 0,
        'answered_at': answeredAt,
      };
}

class SyncOperation {
  final String id;
  final String entity;
  final String entityId;
  final String op; // upsert | delete
  final int baseVersion;
  final int timestamp;
  final String deviceId;
  final String? payload;

  const SyncOperation({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.op,
    required this.baseVersion,
    required this.timestamp,
    required this.deviceId,
    this.payload,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'entity': entity,
        'entity_id': entityId,
        'op': op,
        'base_version': baseVersion,
        'timestamp': timestamp,
        'device_id': deviceId,
        'payload': payload,
      };

  factory SyncOperation.fromMap(Map<String, Object?> m) => SyncOperation(
        id: m['id'] as String,
        entity: m['entity'] as String,
        entityId: m['entity_id'] as String,
        op: m['op'] as String,
        baseVersion: m['base_version'] as int? ?? 0,
        timestamp: m['timestamp'] as int? ?? 0,
        deviceId: m['device_id'] as String,
        payload: m['payload'] as String?,
      );
}
