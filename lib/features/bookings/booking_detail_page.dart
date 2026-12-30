import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../discovery/courts_repository.dart';
import '../discovery/courts_section.dart';
import 'booking_labels.dart';
import 'my_bookings_repository.dart';

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// Detalle de una reserva propia: `GET /me/bookings/:id` y cancelación con
/// `POST /me/bookings/:id/cancel`.
class BookingDetailPage extends ConsumerStatefulWidget {
  const BookingDetailPage({required this.bookingId, super.key});
  final String bookingId;

  @override
  ConsumerState<BookingDetailPage> createState() => _BookingDetailPageState();
}

class _BookingDetailPageState extends ConsumerState<BookingDetailPage> {
  MyBooking? _updated;
  bool _cancelling = false;
  String? _cancelError;

  bool get _validId => _uuidPattern.hasMatch(widget.bookingId);

  Future<void> _confirmCancel(MyBooking booking) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cancelar la reserva?'),
        content: Text(
          'La reserva ${booking.publicCode} quedará cancelada y la franja '
          'se libera. No se hace un reembolso automático.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sí, cancelar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _cancelling = true;
      _cancelError = null;
    });
    try {
      final cancelled = await ref
          .read(myBookingsRepositoryProvider)
          .cancel(booking.id);
      if (!mounted) return;
      setState(() {
        _cancelling = false;
        _updated = cancelled;
      });
      // Sincroniza listado y disponibilidad con el estado cancelado.
      ref.invalidate(myBookingsProvider);
      ref.invalidate(courtAvailabilityProvider);
    } on Failure catch (error) {
      if (!mounted) return;
      if (error.status == 404 || error.status == 409) {
        setState(() {
          _cancelling = false;
          _cancelError = error.status == 409
              ? 'La reserva cambió de estado y ya no se puede cancelar.'
              : 'Esa reserva ya no está disponible.';
        });
        ref.invalidate(myBookingDetailProvider(widget.bookingId));
        ref.invalidate(myBookingsProvider);
        return;
      }
      setState(() {
        _cancelling = false;
        _cancelError = errorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final back = IconButton(
      tooltip: 'Volver',
      icon: const Icon(Icons.arrow_back),
      onPressed: () => Navigator.of(context).pop(),
    );
    if (!_validId) {
      return Scaffold(
        backgroundColor: mist,
        appBar: AppBar(leading: back, title: const Text('Reserva')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Notice('La reserva no es válida.'),
          ),
        ),
      );
    }
    final detail = ref.watch(myBookingDetailProvider(widget.bookingId));
    final known = _updated ?? detail.value;
    final now = ref.read(calendarClockProvider)();
    return Scaffold(
      backgroundColor: mist,
      appBar: AppBar(
        leading: back,
        title: Text(known == null ? 'Reserva' : 'Reserva ${known.publicCode}'),
      ),
      body: known != null
          ? _content(known, now)
          : detail.when(
              skipLoadingOnRefresh: false,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Notice(bookingErrorMessage(error)),
                    TextButton(
                      onPressed: () => ref.invalidate(
                        myBookingDetailProvider(widget.bookingId),
                      ),
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
              data: (booking) => _content(booking, now),
            ),
    );
  }

  Widget _content(MyBooking booking, DateTime now) {
    final paymentStatus = bookingPaymentStatusLabel(booking.paymentStatus);
    return PageBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Fact(label: 'Código', value: booking.publicCode),
          _Fact(label: 'Sede', value: bookingEstablishmentLabel(booking)),
          _Fact(label: 'Cancha', value: bookingCourtLabel(booking)),
          _Fact(label: 'Fecha', value: bookingDayLabel(booking)),
          _Fact(label: 'Horario', value: bookingTimeRange(booking)),
          _Fact(
            label: 'Estado de la reserva',
            value: bookingStatusLabel(booking.status),
          ),
          _Fact(
            label: 'Medio de pago',
            value: bookingPaymentMethodLabel(booking.paymentMethod),
          ),
          _Fact(
            label: 'Estado del pago',
            value: paymentStatus ?? 'No informado',
          ),
          _Fact(label: 'Valor', value: bookingPriceLabel(booking)),
          if (_cancelError != null) Notice(_cancelError!),
          const SizedBox(height: 12),
          if (canCancelBooking(booking, now))
            FilledButton(
              onPressed: _cancelling ? null : () => _confirmCancel(booking),
              child: Text(_cancelling ? 'Cancelando…' : 'Cancelar reserva'),
            ),
        ],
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
