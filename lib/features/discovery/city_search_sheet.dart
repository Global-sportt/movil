import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'discovery_repository.dart' show normalizeCity;

/// Buscador de municipios por nombre o departamento.
///
/// Recibe las ciudades como `T` con las funciones que leen su nombre y su
/// departamento, así lo comparten el registro (catálogo DIVIPOLA) y la
/// ubicación manual del Cliente sin duplicar la hoja.
class CitySearchSheet<T> extends StatelessWidget {
  const CitySearchSheet({
    super.key,
    required this.cities,
    required this.nameOf,
    required this.departmentOf,
  });

  final List<T> cities;
  final String Function(T city) nameOf;
  final String Function(T city) departmentOf;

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
                        normalizeCity('${nameOf(city)} ${departmentOf(city)}')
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
                          title: Text(nameOf(option)),
                          subtitle: Text(departmentOf(option)),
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
