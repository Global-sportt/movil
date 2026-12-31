import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'discovery_repository.dart' show normalizeCity;

/// Buscador de municipios por nombre o departamento.
///
/// Recibe las ciudades como `T` con las funciones que leen su nombre y su
/// departamento, así lo comparten el registro (catálogo DIVIPOLA) y la
/// ubicación manual del Cliente sin duplicar la hoja.
class CitySearchSheet<T> extends StatefulWidget {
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
  State<CitySearchSheet<T>> createState() => _CitySearchSheetState<T>();
}

class _CitySearchSheetState<T> extends State<CitySearchSheet<T>> {
  /// Filtro normalizado; vive en el `State` para sobrevivir a las
  /// reconstrucciones que provoca el teclado (`viewInsetsOf`).
  String filter = '';

  @override
  Widget build(BuildContext context) {
    final options = widget.cities
        .where(
          (city) => normalizeCity(
            '${widget.nameOf(city)} ${widget.departmentOf(city)}',
          ).contains(filter),
        )
        .toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .85,
          child: Column(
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
                      setState(() => filter = normalizeCity(text.trim())),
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
                      title: Text(widget.nameOf(option)),
                      subtitle: Text(widget.departmentOf(option)),
                      onTap: () => Navigator.pop(context, option),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
