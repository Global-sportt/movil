import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../discovery/courts_section.dart';
import 'booking_format.dart';
import 'booking_payment_page.dart';
import 'booking_repository.dart';

String bookingStatusLabel(Booking booking) {
  if (booking.isConfirmed) return 'Confirmada';
  if (booking.isPendingPayment) return 'Pendiente de pago';
  return booking.status;
}

String bookingPaymentLabel(String paymentMethod) => switch (paymentMethod) {
  'cash' => 'Efectivo',
  'transfer' => 'Transferencia',
  'card' => 'Tarjeta',
  _ => paymentMethod,
};

class BookingConfirmationPage extends StatelessWidget {
  const BookingConfirmationPage({
    required this.booking,
    required this.venueName,
    required this.spaceName,
    required this.timezone,
    this.rebookTarget,
    super.key,
  });

  final Booking booking;
  final String venueName;
  final String spaceName;
  final String timezone;
  final BookingRebookTarget? rebookTarget;

  @override
  Widget build(BuildContext context) {
    final start = inVenueZone(booking.startsAt, timezone);
    final date = dateLabel(start);
    final range =
        '${slotTime(booking.startsAt, timezone: timezone)} – '
        '${slotTime(booking.endsAt, timezone: timezone)}';
    return Scaffold(
      backgroundColor: mist,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Reserva'),
      ),
      body: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.check_circle, color: blue, size: 56),
            const SizedBox(height: 8),
            Text(
              booking.isConfirmed ? 'Reserva confirmada' : 'Reserva registrada',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            _Fact(label: 'Código', value: booking.publicCode),
            _Fact(label: 'Estado', value: bookingStatusLabel(booking)),
            _Fact(label: 'Establecimiento', value: venueName),
            _Fact(label: 'Cancha', value: spaceName),
            _Fact(label: 'Fecha', value: date),
            _Fact(label: 'Horario', value: range),
            _Fact(
              label: 'Medio de pago',
              value: bookingPaymentLabel(booking.paymentMethod),
            ),
            _Fact(
              label: 'Total',
              value: formatPrice(booking.totalMinor, booking.currency),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BookingPaymentPage(
                    bookingId: booking.id,
                    timezone: timezone,
                    rebookTarget: rebookTarget,
                  ),
                ),
              ),
              child: Text(
                booking.isPendingPayment ? 'Pagar reserva' : 'Ver pago',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Listo'),
            ),
          ],
        ),
      ),
    );
  }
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
