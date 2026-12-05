"""Read-only architectural/release guard. Python 3.9+, stdlib only."""
from pathlib import Path
import argparse, hashlib, json, re, subprocess

IGNORED = {'.git', '.dart_tool', 'build', 'dist', '.idea', '__pycache__'}

def violations(root, baseline, public=False):
    root = Path(root)
    issues = []
    def fail(message): issues.append(message)
    for path in root.rglob('*'):
        if not path.is_file(): continue
        relative = path.relative_to(root)
        if any(part in IGNORED for part in relative.parts): continue
        name = relative.as_posix()
        if path.suffix.lower() in {'.db', '.sqlite', '.sqlite3', '.gguf', '.safetensors', '.pem', '.key', '.dpapi', '.pending'} or 'credentials' in relative.parts or 'userdata' in relative.parts or (path.name.startswith('.env') and path.name != '.env.example'):
            fail('Private data or model artifact: ' + name)
        if path.suffix.lower() in {'.ttf', '.ttc', '.otf'} and name not in baseline.get('allowed_font_files', []):
            fail('Unapproved font file: ' + name)
    pubspec = root / 'pubspec.yaml'
    if pubspec.exists() and re.search(r'assets/fonts/msyh', pubspec.read_text(encoding='utf-8'), re.I):
        fail('pubspec registers a bundled Windows font')
    schema = root / 'lib/src/data/schema.dart'
    if schema.exists():
        content = schema.read_text(encoding='utf-8')
        versions = {name: body for name, quote, body in re.findall(r"const String (schemaV\d+) = ([\"']{3})(.*?)\2;", content, re.S)}
        for name, expected in baseline.get('migrations', {}).items():
            actual = versions.get(name)
            if actual is None or hashlib.sha256(actual.encode('utf-8')).hexdigest() != expected:
                fail('Published migration changed: ' + name + '; append a migration instead')
        match = re.search(r'const int schemaVersion = (\d+);', content)
        version = int(match.group(1)) if match else 0
        migration_list = re.search(r'migrationVersions\s*=\s*\[(.*?)\];', content, re.S)
        declared = re.findall(r'\bschemaV\d+\b', migration_list.group(1)) if migration_list else []
        if version < baseline.get('schema_version', 0) or declared != ['schemaV' + str(i) for i in range(1, version + 1)] or set(versions) != set(declared):
            fail('Schema version, declarations and migration list are inconsistent')
    for path in (root / 'lib/src/ui').rglob('*.dart'):
        content = path.read_text(encoding='utf-8')
        name = path.relative_to(root).as_posix()
        budget = baseline.get('page_line_budgets', {}).get(name, 1000)
        if len(content.splitlines()) > budget:
            fail('Page line budget exceeded: ' + name + ' (prefer a cohesive extraction; document any justified baseline adjustment)')
        old = baseline.get('ui_database_access', {}).get(name, 0)
        if content.count('AppServices.db') > old:
            fail('New direct UI database access: ' + name + ' (move the query into an existing repository/query object)')
    app = root / 'lib/src/app.dart'
    if app.exists() and re.search(r'SyncScreen|sync_screen\.dart', app.read_text(encoding='utf-8')):
        fail('Disabled sync UI has been wired into app.dart')
    if public:
        result = subprocess.run(['git', '-C', str(root), 'rev-list', '--objects', '--all'], capture_output=True, text=True, encoding='utf-8', errors='replace')
        if result.returncode:
            fail('Public-history check requires an accessible Git repository')
        elif re.search(r' assets/fonts/| userdata/| \.env(?:\s|\.)', result.stdout):
            fail('Public Git history still references private data or bundled Windows fonts; sanitize a separate export, never rewrite the private development repository')
    return issues

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--baseline', type=Path, help='Explicit trusted baseline for read-only audit/testing of another checkout')
    parser.add_argument('--public', action='store_true', help='Also inspect reachable Git history; private development history may intentionally fail this check.')
    args = parser.parse_args()
    baseline = json.loads((args.baseline or (args.root / 'tools/project_guard_baseline.json')).read_text(encoding='utf-8'))
    issues = violations(args.root, baseline, args.public)
    for issue in issues: print('[FAIL]', issue)
    if issues: return 1
    print('Project guard passed. This is a lexical/schema/asset guard, not proof of runtime correctness.')
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
