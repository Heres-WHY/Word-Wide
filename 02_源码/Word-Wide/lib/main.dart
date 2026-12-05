import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/core/services.dart';
import 'src/core/data_profile.dart';
import 'src/ui/data_profile_picker.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final profile =
        arguments.where((arg) => arg.startsWith('--data-dir=')).firstOrNull;
    await AppServices.init(
        dataDirectory: profile?.substring('--data-dir='.length));
    runApp(const VocabApp());
  } on DataProfileChoice catch (choice) {
    runApp(MaterialApp(
        title: 'Word Wide',
        theme: ThemeData(
            useMaterial3: true, colorSchemeSeed: const Color(0xFF287CF2)),
        home: DataProfilePicker(profiles: choice.profiles)));
  } catch (error) {
    runApp(MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('Word Wide · 启动失败')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: SelectableText('无法打开本地词库。请关闭窗口后重试。\n\n$error'),
        ),
      ),
    ));
  }
}
