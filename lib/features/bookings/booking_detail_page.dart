import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../booking/booking_payment_page.dart';
import '../booking/booking_repository.dart'
    show BookingPaymentMethod, BookingPaymentMethodWire;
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

  /// La cancelación falló con un conflicto o un resultado incierto y el detalle
  /// se está releyendo: la reserva anterior no puede seguir ofreciendo cancelar.
  bool _reloadingAfterCancel = false;
  String? _cancelError;
  Timer? _boundary;

  bool get _validId => _uuidPattern.hasMatch(widget.bookingId);

  @override
  void dispose() {
    _boundary?.cancel();
    super.dispose();
  }

  /// Oculta la cancelación en cuanto llega la hora de inicio de la reserva.
  void _scheduleBoundary(MyBooking booking, DateTime now) {
    _boundary?.cancel();
    final next = nextCancelBoundary(booking, now);
    if (next == null) return;
    final delay = next.difference(now);
    if (delay.isNegative) return;
    _boundary = Timer(delay, () {
      if (mounted) setState(() {});
    });
  }

  BookingRebookTarget? _rebookTarget(MyBooking booking) {
    final slug = booking.establishmentSlug;
    if (slug == null || slug.isEmpty) return null;
    BookingPaymentMethod? method;
    for (final value in BookingPaymentMethod.values) {
      if (value.wire == booking.paymentMethod) method = value;
    }
    return BookingRebookTarget(
      slug: slug,
      spaceId: booking.spaceId,
      spaceName: booking.spaceName ?? 'Cancha',
      venueName: booking.establishmentName ?? 'Sede de la reserva',
      timezone: booking.establishmentTimezone,
      paymentMethod: method,
    );
  }

  Future<void> _openPayment(MyBooking booking) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookingPaymentPage(
          bookingId: booking.id,
          initial: booking,
          timezone: booking.establishmentTimezone,
          rebookTarget: _rebookTarget(booking),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _updated = null);
    ref.invalidate(myBookingDetailProvider(widget.bookingId));
    ref.invalidate(myBookingsProvider);
  }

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
    final now = ref.read(calendarClockProvider)();
    if (!canCancelBooking(booking, now)) {
      setState(() {
        _cancelError = 'La reserva ya comenzó y no se puede cancelar.';
      });
      return;
    }
    // La acción vive en un proveedor de la aplicación: la cancelación y su
    // sincronización de datos siguen aunque se cierre esta pantalla.
    final actions = ref.read(bookingActionsProvider);
    setState(() {
      _cancelling = true;
      _cancelError = null;
    });
    try {
      final cancelled = await actions.cancel(booking.id);
      if (!mounted) return;
      setState(() {
        _cancelling = false;
        _updated = cancelled;
      });
    } on Failure catch (error) {
      if (!mounted) return;
      setState(() {
        _cancelling = false;
        // Si el resultado quedó en duda, la acción se oculta hasta que llegue
        // la recarga: no se ofrece cancelar con los datos anteriores.
        _reloadingAfterCancel = cancelOutcomeUncertain(error);
        _cancelError = error.status == 409
            ? 'La reserva cambió de estado y ya no se puede cancelar.'
            : error.status == 404
            ? 'Esa reserva ya no está disponible.'
            : errorMessage(error);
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
    ref.watch(bookingSessionScopeProvider);
    final detail = ref.watch(myBookingDetailProvider(widget.bookingId));
    // Cuando la recarga posterior a la cancelación entrega datos nuevos, se
    // usa ese detalle (puede traer extensiones que la respuesta del POST no) y
    // se vuelve a habilitar la acción con los datos recién leídos.
    ref.listen(myBookingDetailProvider(widget.bookingId), (_, next) {
      final fresh = next.hasValue && !next.isLoading && !next.hasError;
      if (fresh && (_updated != null || _reloadingAfterCancel)) {
        setState(() {
          _updated = null;
          _reloadingAfterCancel = false;
        });
      }
    });
    final known = _updated ?? (detail.hasError ? null : detail.value);
    final now = ref.read(calendarClockProvider)();
    if (known != null) {
      _scheduleBoundary(known, now);
    } else {
      _boundary?.cancel();
    }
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
                    if (_cancelError != null) Notice(_cancelError!),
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
          OutlinedButton(
            onPressed: _reloadingAfterCancel || _cancelling
                ? null
                : () => _openPayment(booking),
            child: Text(
              booking.status == 'pending_payment'
                  ? 'Pagar reserva'
                  : 'Ver pago',
            ),
          ),
          const SizedBox(height: 8),
          if (!_reloadingAfterCancel && canCancelBooking(booking, now))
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
