import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import 'content_format.dart';
import 'content_repository.dart';

class NewsDetailPage extends ConsumerWidget {
  const NewsDetailPage({required this.newsId, super.key});
  final String newsId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: mist,
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Volver',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: const Text('Noticia'),
    ),
    body: ref
        .watch(newsItemProvider(newsId))
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Notice(contentErrorMessage(e)),
                TextButton(
                  onPressed: () => ref.invalidate(newsItemProvider(newsId)),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
          data: (news) => PageBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  news.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  contentDateLabel(news.publishedAt),
                  style: const TextStyle(color: Color(0xff466184)),
                ),
                if (news.endsAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Vigente hasta ${contentDateLabel(news.endsAt!)}',
                      style: const TextStyle(color: Color(0xff466184)),
                    ),
                  ),
                const SizedBox(height: 16),
                Text(news.body, style: const TextStyle(height: 1.4)),
              ],
            ),
          ),
        ),
  );
}
