import 'ai_credentials.dart';
import 'performance_probe.dart';
import 'package:sqflite_common/sqflite_logger.dart';
import '../data/repositories/catalog_folder_repository.dart';
import '../data/repositories/usage_word_links_repository.dart';
import '../data/repositories/article_formatting_repository.dart';
import 'interface_preferences.dart';
import 'navigation_order.dart';
import '../data/repositories/article_links_repository.dart';
import 'word_marks.dart';
import '../data/repositories/article_repository.dart';
import 'dart:io';
import 'data_profile.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../data/database.dart';
import '../data/repositories/relation_repository.dart';
import '../data/repositories/study_repository.dart';
import '../data/repositories/word_repository.dart';
import '../data/repositories/wordbook_repository.dart';
import '../import_export/backup.dart';
import '../import_export/markdown_exporter.dart';
import '../import_export/wordbook_importer.dart';
import '../learning/learning_service.dart';
import '../learning/stats_service.dart';

/// 应用服务定位器：初始化数据库与各仓储。
class AppServices {
  AppServices._();

  static InterfacePreferences? _interfacePrefs;
  static InterfacePreferences get interfacePrefs =>
      _interfacePrefs ??= InterfacePreferences();
  static NavigationOrder? _navigationOrder;
  static NavigationOrder get navigationOrder =>
      _navigationOrder ??= NavigationOrder();
  static WordMarks? _marks;
  static WordMarks get marks => _marks!;
  static Database? _db;
  static WordRepository? _words;
  static RelationRepository? _relations;
  static StudyRepository? _study;
  static WordbookRepository? _wordbooks;
  static BackupService? _backup;
  static MarkdownExporter? _markdown;
  static LearningService? _learning;
  static StatsService? _statsService;
  static WordbookImporter? _importer;
  static Future<String>? dailyBackupStatus;

  static Database get db => _db!;
  static CatalogFolderRepository get catalogFolders =>
      CatalogFolderRepository(db);
  static UsageWordLinksRepository get usageWordLinks =>
      UsageWordLinksRepository(db);
  static ArticleRepository get articles => ArticleRepository(db);
  static ArticleFormattingRepository get articleFormatting =>
      ArticleFormattingRepository(db);
  static ArticleLinksRepository get articleLinks => ArticleLinksRepository(db);
  static WordRepository get words => _words!;
  static RelationRepository get relations => _relations!;
  static StudyRepository get study => _study!;
  static WordbookRepository get wordbooks => _wordbooks!;
  static BackupService get backup => _backup!;
  static MarkdownExporter get markdown => _markdown!;
  static LearningService get learning => _learning!;
  static StatsService get statsService => _statsService!;
  static WordbookImporter get importer => _importer!;

  static Future<void> init({String? dataDirectory, AiKeyStore? aiKeyStore}) async {
    if (_db != null) return;
    final String path;
    if (kIsWeb) {
      // 网页端：SQLite 编译为 wasm，运行在主线程，数据存浏览器 IndexedDB。
      databaseFactory = databaseFactoryFfiWebNoWebWorker;
      path = 'english_vocab.db';
    } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final dir = dataDirectory == null
          ? await getApplicationSupportDirectory()
          : Directory(dataDirectory);
      final directory = Platform.isWindows && dataDirectory == null
          ? await resolveWindowsDataDirectory(dir.path,
              executable: Platform.resolvedExecutable)
          : dir.path;
      await Directory(directory).create(recursive: true);
      path = p.join(directory, 'english_vocab.db');
    } else {
      path = p.join(await getDatabasesPath(), 'english_vocab.db');
    }
    if (PerformanceProbe.enabled) {
      databaseFactory = SqfliteDatabaseFactoryLogger(databaseFactory,
          options: SqfliteLoggerOptions(log: (event) {
        if (event is SqfliteLoggerSqlEvent) {
          PerformanceProbe.query(
              event.sql, (event.sw?.elapsedMicroseconds ?? 0) / 1000);
        }
      }));
    }
    _db = await AppDatabase.open(path);
    // Books are now flat in the product. Retain legacy entries for backup and
    // search compatibility, but never silently restrict learning to an old unit.
    await _db!.delete('user_settings',
        where: 'key = ?', whereArgs: ['daily_unit_id']);

    _interfacePrefs = InterfacePreferences(_db!, aiKeyStore ??
        (!kIsWeb && Platform.isWindows ? WindowsAiKeyStore(File(p.join(p.dirname(path), 'credentials', 'ai-key.dpapi'))) : null));
    await _interfacePrefs!.load();
    _navigationOrder = NavigationOrder(_db!);
    await _navigationOrder!.load();
    _marks = WordMarks(_db!);
    await _marks!.refresh();
    _words = WordRepository(_db!);
    _relations = RelationRepository(_db!);
    _study = StudyRepository(_db!);
    _wordbooks = WordbookRepository(_db!, onMarksChanged: _marks!.schedule);
    _backup = BackupService(_db!, onRestored: () {
      _marks!.schedule();
      _navigationOrder!.load();
      _interfacePrefs!.load();
    });
    if (!kIsWeb) await _backup!.loadBackupDirectory();
    _markdown = MarkdownExporter(_db!, _words!, _relations!);
    _learning = LearningService(
        db: _db!,
        study: _study!,
        words: _words!,
        onQuizRecorded: _marks!.schedule);
    _statsService = StatsService(_db!);
    _importer =
        WordbookImporter(_words!, _wordbooks!, _study!, relations: _relations);
    if (!kIsWeb) dailyBackupStatus = _checkDailyBackup();
    // 修复历史单向派生/近义关系（幂等，补齐缺失的反向链接）。
    await _relations!.repairBidirectionalRelations();
  }

  static Future<String> _checkDailyBackup() async {
    try {
      final file = await backup.ensureDailyBackup();
      if (file == null) return '自动备份已关闭';
      final date = await file.lastModified();
      return '最近自动备份 ${date.toLocal().toString().substring(0, 16)}';
    } catch (error) {
      return '自动备份失败：$error';
    }
  }

  static void refreshBackupStatus() {
    if (!kIsWeb) dailyBackupStatus = _checkDailyBackup();
  }
}
