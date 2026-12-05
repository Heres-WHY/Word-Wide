import 'package:flutter/material.dart';

import '../core/services.dart';
import 'articles_screen.dart';

/// Created only after reveal, so the original sentence cannot give away the answer.
class StudyReadingContext extends StatefulWidget {
  const StudyReadingContext({super.key, required this.wordId});
  final String wordId;
  @override
  State<StudyReadingContext> createState() => _StudyReadingContextState();
}

class _StudyReadingContextState extends State<StudyReadingContext> {
  late var _contexts = AppServices.articleLinks.readingContexts(
    widget.wordId,
  );
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _contexts,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('阅读原句暂时无法加载，可在词条详情重试。');
      if (snapshot.connectionState != ConnectionState.done) return const SizedBox.shrink();
      final items = snapshot.data;
      if (items == null || items.isEmpty) return const SizedBox.shrink();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('阅读原句'),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(item.sentence),
                      TextButton.icon(
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: Text('返回原文 · ${item.title}'),
                        onPressed: () async { await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            settings: const RouteSettings(name: '/articles'),
                            builder: (_) => ArticlesScreen(
                              initialArticleId: item.articleId,
                              initialSourceId: item.sourceId,
                            ),
                          ),
                        );
                        if (mounted) setState(() { _contexts = AppServices.articleLinks.readingContexts(widget.wordId); });
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
