import 'package:sqflite/sqflite.dart';
import '../../core/ids.dart';

class CatalogFolderRepository {
  CatalogFolderRepository(this.db);
  final Database db;
  void _kind(String kind) {
    if (kind != 'book' && kind != 'scene') throw ArgumentError('未知分类');
  }

  String _table(String kind) {
    _kind(kind);
    return 'catalog_folder_$kind';
  }

  String _column(String kind) => kind == 'book' ? 'wordbook_id' : 'tag_id';
  Future<List<Map<String, Object?>>> list(String kind) {
    _kind(kind);
    return db.rawQuery(
        'SELECT f.*, (SELECT count(*) FROM ${_table(kind)} m WHERE m.folder_id=f.id) AS count FROM catalog_folder f WHERE kind=? ORDER BY created_at,id',
        [kind]);
  }

  Future<Map<String, String>> assignments(String kind) async => {
        for (final r in await db.query(_table(kind)))
          r[_column(kind)] as String: r['folder_id'] as String
      };
  Future<String> create(String kind, String name) async {
    _kind(kind);
    if (name.trim().isEmpty) throw ArgumentError('文件夹名称不能为空');
    final id = newId();
    await db.insert('catalog_folder', {
      'id': id,
      'kind': kind,
      'name': name.trim(),
      'created_at': DateTime.now().millisecondsSinceEpoch
    });
    return id;
  }

  Future<void> rename(String id, String name) async {
    if (name.trim().isEmpty) throw ArgumentError('文件夹名称不能为空');
    await db.update('catalog_folder', {'name': name.trim()},
        where: 'id=?', whereArgs: [id]);
  }

  Future<void> move(String kind, String item, String? folder) async {
    await db.transaction((t) async {
      if (folder != null &&
          (await t.query('catalog_folder',
                  where: 'id=? AND kind=?', whereArgs: [folder, kind]))
              .isEmpty) {
        throw StateError('文件夹不存在或类型不匹配');
      }
      await t
          .delete(_table(kind), where: '${_column(kind)}=?', whereArgs: [item]);
      if (folder != null)
        await t
            .insert(_table(kind), {_column(kind): item, 'folder_id': folder});
    });
  }

  /// Deleting a folder moves its contents to the root; catalog entries remain.
  Future<void> delete(String id) async {
    await db.delete('catalog_folder', where: 'id=?', whereArgs: [id]);
  }
}
