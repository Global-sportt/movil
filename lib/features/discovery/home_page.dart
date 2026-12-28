import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/api.dart';
import '../auth/session_repository.dart';
import '../auth/session_view_model.dart';
import 'discovery_repository.dart';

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
        title: const Brand(),
        actions: [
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
                'Descubre sedes',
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
                                Card(
                                  clipBehavior: Clip.antiAlias,
                                  child: Column(
                                    children: [
                                      if (venue.photo != null)
                                        Image.network(
                                          venue.photo!,
                                          height: 130,
                                          width: double.infinity,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              const SizedBox.shrink(),
                                        ),
                                      ListTile(
                                        title: Text(venue.name),
                                        subtitle: venue.address == null
                                            ? null
                                            : Text(venue.address!),
                                        trailing: venue.distance == null
                                            ? null
                                            : Text(
                                                '${venue.distance!.toStringAsFixed(1)} km',
                                              ),
                                      ),
                                    ],
                                  ),
                                ),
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
