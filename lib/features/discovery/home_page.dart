import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../auth/session_repository.dart';
import '../auth/session_view_model.dart';
import '../bookings/my_bookings_page.dart';
import '../content/content_page.dart';
import 'discovery_repository.dart';
import 'venue_banner.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).value;
    if (user == null) return const SizedBox.shrink();
    final customer = user.role == Role.customer;
    final area = ref.watch(areaProvider);
    return Scaffold(
      backgroundColor: mist,
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Brand(),
        ),
        actions: [
          if (customer)
            IconButton(
              tooltip: 'Mis reservas',
              icon: const Icon(Icons.event_note_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const MyBookingsPage()),
              ),
            ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(sessionProvider.notifier).logout(),
          ),
        ],
      ),
      body: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              user.name.isEmpty ? 'Bienvenido' : 'Hola, ${user.name}',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (customer) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const NewsEventsPage(),
                  ),
                ),
                icon: const Icon(Icons.campaign_outlined),
                label: const Text('Noticias y eventos'),
              ),
            ],
            if (customer && area != null) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => ref.read(areaProvider.notifier).reset(),
                  icon: const Icon(Icons.location_on_outlined),
                  label: Text('${area.city} · Cambiar'),
                ),
              ),
              const Text(
                'Dónde jugar',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              ref
                  .watch(venuesProvider)
                  .when(
                    loading: () => const LinearProgressIndicator(),
                    error: (e, _) => Column(
                      children: [
                        Notice(errorMessage(e)),
                        TextButton(
                          onPressed: () => ref.invalidate(venuesProvider),
                          child: const Text('Reintentar'),
                        ),
                      ],
                    ),
                    data: (items) => items.isEmpty
                        ? const Notice(
                            'No hay sedes disponibles para esta ubicación.',
                            error: false,
                          )
                        : Column(
                            children: [
                              for (final venue in items)
                                VenueBanner(venue: venue),
                            ],
                          ),
                  ),
            ] else if (!customer) ...[
              const SizedBox(height: 16),
              Text(
                user.role == Role.owner
                    ? 'Acceso de dueño'
                    : 'Acceso de administrador',
              ),
              const Notice(
                'Puedes gestionar tus sedes desde el portal web.',
                error: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
