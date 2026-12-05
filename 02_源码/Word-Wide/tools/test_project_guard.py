"""Executable negative cases for the guard; no Flutter, app DB or private profile touched."""
from pathlib import Path
import argparse, importlib.util, json, tempfile, unittest
spec = importlib.util.spec_from_file_location('project_guard', Path(__file__).with_name('project_guard.py'))
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)
parser = argparse.ArgumentParser()
parser.add_argument('--project-root', type=Path, default=Path(__file__).resolve().parents[1])
args, remaining = parser.parse_known_args()
baseline = json.loads(Path(__file__).with_name('project_guard_baseline.json').read_text(encoding='utf-8'))
schema = (args.project_root/'lib/src/data/schema.dart').read_text(encoding='utf-8')

class GuardCases(unittest.TestCase):
 def setUp(self):
  self.temp = tempfile.TemporaryDirectory(prefix='word-wide-guard-')
  self.addCleanup(self.temp.cleanup)
  self.root = Path(self.temp.name)
  (self.root/'lib/src/data').mkdir(parents=True)
  (self.root/'lib/src/ui').mkdir()
  (self.root/'lib/src/data/schema.dart').write_text(schema, encoding='utf-8')
  (self.root/'pubspec.yaml').write_text('name: guard_fixture\n', encoding='utf-8')
 def issues(self): return guard.violations(self.root, baseline)
 def test_current_schema_and_no_new_ui_query_pass(self):
  self.assertEqual(self.issues(), [])
 def test_appending_a_new_migration_is_allowed(self):
  import re
  p=self.root/'lib/src/data/schema.dart'
  updated=schema.replace('const int schemaVersion = 8;', 'const int schemaVersion = 9;')
  updated=re.sub(r'(migrationVersions\s*=\s*\[.*?)(\];)', lambda m: m.group(1).rstrip()+',\n  schemaV9\n];', updated, count=1, flags=re.S)
  updated+='\nconst String schemaV9 = '+chr(34)*3+'CREATE TABLE audit_fixture(id TEXT);'+chr(34)*3+';\n'
  p.write_text(updated,encoding='utf-8')
  self.assertEqual(self.issues(), [])
 def test_editing_a_published_migration_is_rejected(self):
  p=self.root/'lib/src/data/schema.dart'
  p.write_text(schema.replace('headword TEXT NOT NULL', 'headword TEXT', 1), encoding='utf-8')
  self.assertTrue(any('Published migration changed' in x for x in self.issues()))
 def test_new_ui_query_and_oversized_page_are_rejected(self):
  (self.root/'lib/src/ui/new_screen.dart').write_text('AppServices.db;\n'+'// filler\n'*1001, encoding='utf-8')
  result=self.issues()
  self.assertTrue(any('Page line budget exceeded' in x for x in result))
  self.assertTrue(any('New direct UI database access' in x for x in result))
 def test_user_database_and_font_are_rejected(self):
  (self.root/'userdata').mkdir()
  (self.root/'userdata/english_vocab.db').write_bytes(b'not a real DB')
  (self.root/'msyh.ttf').write_bytes(b'not a real font')
  result=self.issues()
  self.assertTrue(any('Private data' in x for x in result))
  self.assertTrue(any('Unapproved font' in x for x in result))
 def test_encrypted_credentials_are_also_private(self):
  (self.root/'credentials').mkdir()
  (self.root/'credentials/ai-key.dpapi').write_bytes(b'encrypted fixture only')
  result=self.issues()
  self.assertTrue(any('Private data' in x for x in result))
 def test_generated_build_files_are_not_mistaken_for_source(self):
  (self.root/'build').mkdir()
  (self.root/'build/generated.ttf').write_bytes(b'build fixture')
  self.assertEqual(self.issues(), [])
 def test_disabled_sync_route_and_private_env_are_rejected(self):
  (self.root/'lib/src/app.dart').write_text("import 'ui/sync_screen.dart';\n", encoding='utf-8')
  (self.root/'.env').write_text('fixture only', encoding='utf-8')
  result=self.issues()
  self.assertTrue(any('Disabled sync UI' in x for x in result))
  self.assertTrue(any('Private data' in x for x in result))

if __name__=='__main__': unittest.main(argv=['test_project_guard.py', *remaining])
