import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import 'courts_section.dart';

final venueDetailProvider = FutureProvider.autoDispose.family<Json, String>((
  ref,
  slug,
) async {
  final data = await ref
      .watch(apiProvider)
      .get<Json>('public/establishments/${Uri.encodeComponent(slug)}');
  if (data['name'] is! String) throw const Failure(Problem.invalidData);
  return data;
}, retry: (_, _) => null);

class VenuePage extends ConsumerWidget {
  const VenuePage({required this.slug, super.key});
  final String slug;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: mist,
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Volver',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: const Text('Establecimiento'),
    ),
    body: ref
        .watch(venueDetailProvider(slug))
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Notice(errorMessage(e)),
                TextButton(
                  onPressed: () => ref.invalidate(venueDetailProvider(slug)),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
          data: (venue) => PageBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  venue['name'] as String,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                for (final field in ['city', 'address', 'description'])
                  if (venue[field] is String &&
                      (venue[field] as String).trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(venue[field] as String),
                    ),
                const SizedBox(height: 24),
                CourtsSection(slug: slug, venueName: venue['name'] as String),
              ],
            ),
          ),
        ),
  );
}
