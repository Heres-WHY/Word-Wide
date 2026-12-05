import 'dart:convert';
import 'dart:io';

abstract class AiKeyStore {
  Future<String> read();
  Future<void> write(String value);
  Future<void> clear();
}

/// Windows DPAPI CurrentUser encryption; never part of SQLite or JSON backups.
class WindowsAiKeyStore implements AiKeyStore {
  WindowsAiKeyStore(this.file);
  final File file;
  Future<String> _protect(String value, {required bool decrypt}) async {
    if (!Platform.isWindows) throw StateError('安全密钥保存目前仅支持 Windows');
    const script = r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Security
$scope = [Security.Cryptography.DataProtectionScope]::CurrentUser
if ($env:WORD_WIDE_KEY_OPERATION -eq 'decrypt') {
  $inputBytes = [Convert]::FromBase64String($env:WORD_WIDE_KEY_DATA)
  $outputBytes = [Security.Cryptography.ProtectedData]::Unprotect($inputBytes,$null,$scope)
} else {
  $inputBytes = [Convert]::FromBase64String($env:WORD_WIDE_KEY_DATA)
  $outputBytes = [Security.Cryptography.ProtectedData]::Protect($inputBytes,$null,$scope)
}
[Console]::Out.Write([Convert]::ToBase64String($outputBytes))
''';
    final result = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-Command',
        script,
      ],
      environment: {
        'WORD_WIDE_KEY_OPERATION': decrypt ? 'decrypt' : 'encrypt',
        'WORD_WIDE_KEY_DATA': decrypt
            ? value
            : base64Encode(utf8.encode(value)),
      },
    );
    if (result.exitCode != 0) throw StateError('无法读取或保存本机加密密钥，请重新导入。');
    final output = (result.stdout as String).trim();
    return decrypt ? utf8.decode(base64Decode(output)) : output;
  }

  @override
  Future<String> read() async {
    if (!await file.exists()) return '';
    return _protect(await file.readAsString(), decrypt: true);
  }

  @override
  Future<void> write(String value) async {
    if (value.isEmpty) return clear();
    final encrypted = await _protect(value, decrypt: false);
    await file.parent.create(recursive: true);
    // Never put plaintext in a file, command argument or error message.
    final pending = File('${file.path}.pending');
    await pending.writeAsString(encrypted, flush: true);
    await pending.rename(file.path);
  }

  @override
  Future<void> clear() async {
    if (await file.exists()) await file.delete();
    final pending = File('${file.path}.pending');
    if (await pending.exists()) await pending.delete();
  }
}

/// For isolated tests and unsupported environments; never claims persistence.
class MemoryAiKeyStore implements AiKeyStore {
  String value = '';
  @override
  Future<String> read() async => value;
  @override
  Future<void> write(String value) async {
    this.value = value;
  }

  @override
  Future<void> clear() async {
    value = '';
  }
}
