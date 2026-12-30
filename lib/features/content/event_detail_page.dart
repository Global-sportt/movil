import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import 'content_format.dart';
import 'content_repository.dart';

String eventDateLabel(PublicEvent event) {
  final start = event.startsAt;
  if (start == null) return 'Fecha por confirmar';
  final startDate = contentDateLabel(start);
  final end = event.endsAt;
  if (end != null && end.isAfter(start)) {
    final endDate = contentDateLabel(end);
    final endValue = endDate == startDate
        ? contentTimeLabel(end)
        : '$endDate · ${contentTimeLabel(end)}';
    return '$startDate · ${contentTimeLabel(start)} – $endValue';
  }
  return '$startDate · ${contentTimeLabel(start)}';
}

String eventVenueLabel(EventVenue venue) {
  final city = venue.city;
  return city == null ? venue.name : '${venue.name} · $city';
}

String eventSlotsLabel(int? remainingSlots) {
  if (remainingSlots == null) return '';
  if (remainingSlots == 0) return 'Sin cupos disponibles';
  return remainingSlots == 1
      ? '1 cupo disponible'
      : '$remainingSlots cupos disponibles';
}

class EventDetailPage extends ConsumerWidget {
  const EventDetailPage({required this.eventId, super.key});
  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: mist,
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Volver',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: const Text('Evento'),
    ),
    body: ref
        .watch(eventItemProvider(eventId))
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Notice(contentErrorMessage(e)),
                TextButton(
                  onPressed: () => ref.invalidate(eventItemProvider(eventId)),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
          data: (event) => PageBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  event.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                _Fact(label: 'Deporte', value: event.sport),
                _Fact(label: 'Fecha', value: eventDateLabel(event)),
                _Fact(label: 'Sede', value: eventVenueLabel(event.venue)),
                if (event.remainingSlots != null)
                  _Fact(
                    label: 'Cupos',
                    value: eventSlotsLabel(event.remainingSlots),
                  ),
                if (!event.registrationOpen)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Notice('Inscripciones cerradas.', error: false),
                  ),
              ],
            ),
          ),
        ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xff466184),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: 16)),
      ],
    ),
  );
}
