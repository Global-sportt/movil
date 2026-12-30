import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import 'content_format.dart';
import 'content_repository.dart';
import 'event_detail_page.dart';
import 'news_detail_page.dart';

/// Sección del Cliente con dos pestañas: Noticias y Eventos.
class NewsEventsPage extends StatelessWidget {
  const NewsEventsPage({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      backgroundColor: mist,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Noticias y eventos'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Noticias'),
            Tab(text: 'Eventos'),
          ],
        ),
      ),
      body: const TabBarView(children: [_NewsTab(), _EventsTab()]),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Notice(message),
          TextButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Notice(message, error: false),
    ),
  );
}

class _NewsTab extends ConsumerWidget {
  const _NewsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(newsFeedProvider)
      .when(
        skipLoadingOnRefresh: false,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _LoadError(
          message: contentErrorMessage(e),
          onRetry: () => ref.invalidate(newsFeedProvider),
        ),
        data: (feed) => feed.items.isEmpty
            ? const _Empty('Todavía no hay noticias publicadas.')
            : PageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in feed.items) _NewsCard(item: item),
                  ],
                ),
              ),
      );
}

class _NewsCard extends StatelessWidget {
  const _NewsCard({required this.item});
  final NewsItem item;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    color: Colors.white,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: border),
    ),
    child: InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NewsDetailPage(newsId: item.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              contentDateLabel(item.publishedAt.toLocal()),
              style: const TextStyle(color: Color(0xff466184)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _EventsTab extends ConsumerWidget {
  const _EventsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(eventsFeedProvider)
      .when(
        skipLoadingOnRefresh: false,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _LoadError(
          message: contentErrorMessage(e),
          onRetry: () => ref.invalidate(eventsFeedProvider),
        ),
        data: (feed) => feed.items.isEmpty
            ? const _Empty('Todavía no hay eventos publicados.')
            : PageBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final event in feed.items) _EventCard(event: event),
                  ],
                ),
              ),
      );
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event});
  final PublicEvent event;

  @override
  Widget build(BuildContext context) {
    final slots = eventSlotsLabel(event.remainingSlots);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: border),
      ),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EventDetailPage(eventId: event.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                event.name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                eventDateLabel(event),
                style: const TextStyle(color: Color(0xff466184)),
              ),
              const SizedBox(height: 2),
              Text(
                event.sport,
                style: const TextStyle(color: Color(0xff466184)),
              ),
              const SizedBox(height: 2),
              Text(
                eventVenueLabel(event.venue),
                style: const TextStyle(color: Color(0xff466184)),
              ),
              if (slots.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  slots,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
