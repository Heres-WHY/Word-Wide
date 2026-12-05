"""Collect exact installed package licenses after flutter pub get (Python 3, stdlib only)."""
from pathlib import Path
from urllib.parse import urljoin, urlparse, unquote
import json, re

root = Path(__file__).resolve().parents[1]
config_file = root / '.dart_tool/package_config.json'
config = json.loads(config_file.read_text(encoding='utf-8'))
versions = {}
name = None
for line in (root / 'pubspec.lock').read_text(encoding='utf-8').splitlines():
    match = re.match(r'^  ([a-z0-9_]+):$', line)
    if match: name = match.group(1)
    match = re.match(r'^    version: "([^"]+)"$', line)
    if match and name: versions[name] = match.group(1)

def local_path(uri):
    path = unquote(urlparse(uri).path)
    if re.match(r'^/[A-Za-z]:/', path): path = path[1:]
    return Path(path)

sdk = local_path(config['flutterRoot'])
out = root / 'third_party/licenses'
out.mkdir(parents=True, exist_ok=True)
records, missing = [], []
for package in config['packages']:
    name = package['name']
    if name == 'english_vocab': continue
    package_root = local_path(urljoin(config_file.as_uri(), package['rootUri']))
    candidates = [package_root / filename for filename in ['LICENSE', 'LICENSE.md', 'LICENSE.txt', 'COPYING', 'COPYING.txt']]
    if package_root.is_relative_to(sdk): candidates.append(sdk / 'LICENSE')
    license_file = next((p for p in candidates if p.is_file()), None)
    if license_file is None:
        missing.append(name); continue
    raw = license_file.read_text(encoding='utf-8-sig')
    (out / (name + '.txt')).write_text(raw, encoding='utf-8')
    license_type = ('Apache-2.0' if 'Apache License' in raw else
                    'MIT' if 'Permission is hereby granted, free of charge' in raw else
                    'BSD-style' if 'Redistribution and use' in raw else 'See full license')
    records.append({'name': name, 'version': versions.get(name, config.get('flutterVersion', 'SDK')),
                    'source': 'https://github.com/flutter/flutter' if package_root.is_relative_to(sdk) else 'https://pub.dev/packages/' + name,
                    'license': license_type, 'file': 'licenses/' + name + '.txt'})
# Material Icons is bundled by Flutter separately from Dart packages.
icons = sdk / 'bin/cache/artifacts/material_fonts/materialicons_license.txt'
if icons.is_file():
    (out / 'material_icons.txt').write_bytes(icons.read_bytes())
    records.append({'name': 'Material Icons', 'version': 'Flutter SDK ' + config['flutterVersion'],
                    'source': 'https://github.com/google/material-design-icons', 'license': 'Apache-2.0', 'file': 'licenses/material_icons.txt'})
else: missing.append('Material Icons')
(root / 'third_party/dependencies.json').write_text(json.dumps(records, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
lines = ['# Resolved dependency license inventory', '',
         'Generated from pubspec.lock and installed package LICENSE files; complete texts are preserved. License labels below are descriptive; the complete upstream text controls.', '',
         '| Package | Resolved version | License text | Source |', '|---|---|---|---|']
for row in records:
    lines.append(f"| {row['name']} | {row['version']} | [{row['license']}]({row['file']}) | [upstream]({row['source']}) |")
(root / 'third_party/README.md').write_text('\n'.join(lines) + '\n', encoding='utf-8')
if missing: raise SystemExit('Missing licenses: ' + ', '.join(missing))
print('Preserved licenses for', len(records), 'resolved packages / SDK resources.')
