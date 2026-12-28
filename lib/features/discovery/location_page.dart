import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/api.dart';
import '../auth/session_view_model.dart';
import 'discovery_repository.dart';

class LocationPage extends ConsumerStatefulWidget {
  const LocationPage({super.key});
  @override
  ConsumerState<LocationPage> createState() => _LocationState();
}

class _LocationState extends ConsumerState<LocationPage> {
  bool busy = false, manual = false, unavailable = false;
  Future<void> locate() async {
    setState(() => busy = true);
    Area? result;
    try {
      result = await ref.read(discoveryProvider).locate();
    } on Exception {
      // La selección manual también funciona sin GPS ni permiso.
      result = null;
    }
    if (!mounted) return;
    if (result == null) {
      setState(() {
        busy = false;
        manual = true;
        unavailable = true;
      });
    } else {
      ref.read(areaProvider.notifier).select(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: mist,
      appBar: AppBar(
        title: const Brand(),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: busy
                ? null
                : () => ref.read(sessionProvider.notifier).logout(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(24),
                  sliver: SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(22),
                          child: AspectRatio(
                            aspectRatio: 1.42,
                            child: CustomPaint(
                              painter: _MapPainter(),
                              child: const Center(
                                child: CircleAvatar(
                                  radius: 26,
                                  backgroundColor: Colors.white,
                                  child: CircleAvatar(
                                    radius: 23,
                                    backgroundColor: blue,
                                    child: Icon(
                                      Icons.location_on_outlined,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          manual
                              ? 'Elige tu ciudad'
                              : 'Encuentra canchas\ncerca de ti',
                          style: const TextStyle(
                            fontSize: 29,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (unavailable)
                          const Notice(
                            'No pudimos obtener tu ubicación. Puedes elegir una ciudad.',
                            error: false,
                          ),
                        if (!manual)
                          const Text(
                            'Usamos tu ubicación para recomendarte establecimientos deportivos cercanos.',
                            style: TextStyle(
                              fontSize: 16,
                              color: Color(0xff466184),
                            ),
                          ),
                        if (manual)
                          ref
                              .watch(citiesProvider)
                              .when(
                                loading: () => const LinearProgressIndicator(),
                                error: (e, _) => Column(
                                  children: [
                                    Notice(errorMessage(e)),
                                    TextButton(
                                      onPressed: () =>
                                          ref.invalidate(citiesProvider),
                                      child: const Text('Reintentar'),
                                    ),
                                  ],
                                ),
                                data: (cities) => cities.isEmpty
                                    ? const Notice(
                                        'Todavía no hay ciudades disponibles.',
                                        error: false,
                                      )
                                    : OutlinedButton.icon(
                                        icon: const Icon(Icons.search),
                                        label: const Text('Buscar ciudad'),
                                        onPressed: () async {
                                          final city =
                                              await showModalBottomSheet<City>(
                                                context: context,
                                                isScrollControlled: true,
                                                builder: (_) =>
                                                    CityPicker(cities: cities),
                                              );
                                          if (!mounted || city == null) return;
                                          ref
                                              .read(areaProvider.notifier)
                                              .select((
                                                city: city.name,
                                                latitude: null,
                                                longitude: null,
                                              ));
                                        },
                                      ),
                              ),
                        const Spacer(),
                        const SizedBox(height: 24),
                        if (!manual)
                          FilledButton.icon(
                            onPressed: busy ? null : locate,
                            icon: const Icon(Icons.location_on_outlined),
                            label: Text(
                              busy
                                  ? 'Buscando tu ubicación…'
                                  : 'Permitir ubicación',
                            ),
                          ),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  manual = !manual;
                                  unavailable = false;
                                }),
                          child: Text(
                            manual ? 'Volver' : 'Elegir ciudad manualmente',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawColor(const Color(0xffe5f2fa), BlendMode.src);
    final road = Paint()
      ..strokeWidth = 13
      ..color = Colors.white;
    for (double i = -size.width; i < size.width * 2; i += 78) {
      canvas.drawLine(
        Offset(i, 0),
        Offset(i + size.height * .65, size.height),
        road,
      );
      canvas.drawLine(
        Offset(0, i),
        Offset(size.width, i - size.width * .5),
        road,
      );
    }
    for (final radius in [.36, .27]) {
      canvas.drawCircle(
        center,
        size.height * radius,
        Paint()..color = const Color(0x1572cbe9),
      );
    }
    for (final dot in [
      const Offset(.19, .23),
      const Offset(.32, .8),
      const Offset(.81, .63),
    ]) {
      final point = Offset(size.width * dot.dx, size.height * dot.dy);
      canvas.drawCircle(point, 7, Paint()..color = Colors.white);
      canvas.drawCircle(point, 5, Paint()..color = const Color(0xff74ce00));
    }
  }

  @override
  bool shouldRepaint(_MapPainter oldDelegate) => false;
}

class CityPicker extends StatelessWidget {
  const CityPicker({super.key, required this.cities});
  final List<City> cities;
  @override
  Widget build(BuildContext context) {
    var filter = '';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .85,
          child: StatefulBuilder(
            builder: (context, update) {
              final options = cities
                  .where(
                    (city) =>
                        normalizeCity('${city.name} ${city.department}')
                            .contains(filter),
                  )
                  .toList();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        labelText: 'Ciudad o departamento',
                      ),
                      onChanged: (text) =>
                          update(() => filter = normalizeCity(text.trim())),
                    ),
                  ),
                  if (options.isEmpty)
                    const Notice('No encontramos ese municipio.', error: false),
                  Expanded(
                    child: ListView.builder(
                      itemCount: options.length,
                      itemBuilder: (_, index) {
                        final option = options[index];
                        return ListTile(
                          title: Text(option.name),
                          subtitle: Text(option.department),
                          onTap: () => Navigator.pop(context, option),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
