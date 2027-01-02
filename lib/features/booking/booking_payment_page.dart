import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/api.dart';
import '../../core/theme.dart';
import '../auth/session_view_model.dart';
import '../bookings/booking_labels.dart';
import '../bookings/my_bookings_repository.dart';
import '../discovery/courts_repository.dart';
import '../discovery/courts_section.dart';
import 'booking_page.dart';
import 'booking_payment.dart';
import 'booking_repository.dart' hide bookingErrorMessage;

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// Datos de la selección de horario para volver a elegir una franja cuando
/// vence el bloqueo de pago con tarjeta.
class BookingRebookTarget {
  const BookingRebookTarget({
    required this.slug,
    required this.spaceId,
    required this.spaceName,
    required this.venueName,
    this.initialDate,
    this.timezone,
    this.paymentMethod,
  });

  final String slug;
  final String spaceId;
  final String spaceName;
  final String venueName;
  final DateTime? initialDate;
  final String? timezone;
  final BookingPaymentMethod? paymentMethod;
}

/// Vista de pago de una reserva propia.
///
/// Según el medio guardado por la API:
/// - Tarjeta: enlace al portal web (`/pagar/reserva/:id`), cuenta regresiva
///   desde `expiresAt`, refresco al volver a la app y bloqueo al vencer.
/// - Transferencia: llave congelada de `GET /me/bookings/:id/transfer-instructions`
///   con acción para copiarla.
/// - Efectivo: valor e indicaciones para pagar en el establecimiento.
class BookingPaymentPage extends ConsumerStatefulWidget {
  const BookingPaymentPage({
    required this.bookingId,
    this.initial,
    this.rebookTarget,
    this.timezone,
    super.key,
  });

  final String bookingId;
  final MyBooking? initial;
  final BookingRebookTarget? rebookTarget;
  final String? timezone;

  @override
  ConsumerState<BookingPaymentPage> createState() => _BookingPaymentPageState();
}

class _BookingPaymentPageState extends ConsumerState<BookingPaymentPage>
    with WidgetsBindingObserver {
  Timer? _tick;
  bool _opening = false;
  bool _polling = false;
  bool _refreshPending = false;
  bool _countdownActive = false;
  bool _dropInitial = false;
  bool _detailUnavailable = false;
  bool _copied = false;
  String? _notice;

  bool get _validId => _uuidPattern.hasMatch(widget.bookingId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_countdownActive && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _refreshPending = true;
    unawaited(_refreshAfterReturn());
  }

  DateTime _now() => ref.read(calendarClockProvider)();

  String? _sessionUserId() => ref.read(sessionProvider).value?.id;

  bool _sameSession(String? userId) => mounted && _sessionUserId() == userId;

  String _zone(MyBooking booking) {
    final extension = booking.establishmentTimezone?.trim();
    if (extension != null && extension.isNotEmpty) return extension;
    final passed = widget.timezone?.trim();
    if (passed != null && passed.isNotEmpty) return passed;
    return bookingTimezone(booking);
  }

  String _venueName(MyBooking booking) =>
      booking.establishmentName ??
      widget.rebookTarget?.venueName ??
      'Sede de la reserva';

  String _spaceName(MyBooking booking) =>
      booking.spaceName ?? widget.rebookTarget?.spaceName ?? 'Cancha';

  void _syncAfterRefresh(MyBooking? previous, MyBooking next) {
    if (previous == null) return;
    if (previous.status != next.status ||
        previous.paymentStatus != next.paymentStatus) {
      ref.invalidate(myBookingsProvider);
      ref.invalidate(courtAvailabilityProvider);
    }
  }

  /// Única fuente de verdad del detalle: refresca el proveedor y devuelve el
  /// valor anterior para detectar transiciones de estado.
  Future<({MyBooking? previous, MyBooking fresh})> _fetchFreshDetail() async {
    final family = myBookingDetailProvider(widget.bookingId);
    final current = ref.read(family);
    final previous = current.hasValue ? current.value : null;
    ref.invalidate(family);
    final fresh = await ref.read(family.future);
    return (previous: previous, fresh: fresh);
  }

  void _leavePaymentAction() {
    if (_refreshPending && !_polling) {
      _refreshPending = false;
      unawaited(_refreshAfterReturn());
    }
  }

  /// Consulta acotada del estado real después de volver del portal o del
  /// segundo plano. El retorno del navegador nunca confirma un pago por sí
  /// solo: solo la respuesta de la API decide.
  Future<void> _refreshAfterReturn() async {
    if (_polling) {
      // El sondeo en curso atenderá el evento al terminar.
      return;
    }
    if (_opening) return;
    _refreshPending = false;
    _polling = true;
    if (mounted) setState(() => _notice = null);
    try {
      final delays = ref.read(bookingPaymentPollDelaysProvider);
      final sessionUserId = _sessionUserId();
      for (final delay in delays) {
        if (delay > Duration.zero) {
          await Future<void>.delayed(delay);
        }
        if (!mounted) return;
        try {
          final fetched = await _fetchFreshDetail();
          if (!_sameSession(sessionUserId)) return;
          _syncAfterRefresh(fetched.previous, fetched.fresh);
          if (mounted) {
            setState(() {
              _notice = null;
              _copied = false;
            });
          }
          if (fetched.fresh.status != 'pending_payment') return;
        } on Failure {
          // El proveedor conserva el error para mostrar el aviso con reintento.
          return;
        }
      }
    } finally {
      _polling = false;
      if (mounted) {
        _leavePaymentAction();
      } else {
        _refreshPending = false;
      }
    }
  }

  Future<void> _openPaymentLink(MyBooking booking) async {
    if (_opening || _polling) return;
    final now = _now();
    if (booking.status != 'pending_payment') {
      setState(() => _notice = 'La reserva ya no está pendiente de pago.');
      return;
    }
    if (booking.expiresAt == null ||
        bookingHoldExpired(booking.expiresAt, now)) {
      setState(() => _notice = 'El plazo para pagar venció.');
      return;
    }
    setState(() {
      _opening = true;
      _notice = null;
    });
    try {
      final sessionUserId = _sessionUserId();
      // Antes de abrir o reabrir el enlace se comprueba en la API que el
      // bloqueo exclusivo de la reserva sigue vigente y a nombre del jugador.
      final fetched = await _fetchFreshDetail();
      if (!_sameSession(sessionUserId)) return;
      final fresh = fetched.fresh;
      _syncAfterRefresh(fetched.previous, fresh);
      if (fresh.status != 'pending_payment') return;
      if (fresh.expiresAt == null ||
          bookingHoldExpired(fresh.expiresAt, _now())) {
        return;
      }
      final Uri uri;
      try {
        uri = ref.read(configProvider).bookingPaymentUri(fresh.id);
      } on FormatException {
        if (mounted) {
          setState(() => _notice = 'No pudimos abrir el enlace de pago.');
        }
        return;
      }
      final launched = await ref.read(externalLinkLauncherProvider)(uri);
      if (!mounted) return;
      if (!launched) {
        setState(
          () =>
              _notice = 'No pudimos abrir el enlace de pago. Intenta de nuevo.',
        );
      }
    } on Failure {
      // El error de la API queda en el proveedor y se muestra con reintento.
    } on Exception {
      if (mounted) {
        setState(
          () =>
              _notice = 'No pudimos abrir el enlace de pago. Intenta de nuevo.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _opening = false);
        _leavePaymentAction();
      } else {
        _opening = false;
      }
    }
  }

  Future<void> _copyKey(String key) async {
    try {
      await ref.read(clipboardCopierProvider)(key);
      if (!mounted) return;
      setState(() {
        _copied = true;
        _notice = null;
      });
    } on Exception {
      if (!mounted) return;
      setState(
        () => _notice = 'No pudimos copiar la llave. Inténtalo de nuevo.',
      );
    }
  }

  bool _zonesReady = false;

  DateTime _bookingLocalDate(MyBooking booking, String zone) {
    if (!_zonesReady) {
      tzdata.initializeTimeZones();
      _zonesReady = true;
    }
    try {
      final local = tz.TZDateTime.from(booking.startsAt, tz.getLocation(zone));
      return DateTime(local.year, local.month, local.day);
    } on tz.LocationNotFoundException {
      final local = booking.startsAt.toLocal();
      return DateTime(local.year, local.month, local.day);
    }
  }

  void _rebook(MyBooking booking) {
    final target = widget.rebookTarget;
    if (target == null) {
      setState(
        () =>
            _notice = 'Vuelve a la ficha de la sede para elegir otro horario.',
      );
      return;
    }
    final zone = _zone(booking);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => BookingPage(
          slug: target.slug,
          spaceId: target.spaceId,
          spaceName: target.spaceName,
          venueName: target.venueName,
          initialDate: target.initialDate ?? _bookingLocalDate(booking, zone),
          initialMethod: target.paymentMethod,
          previousStartsAt: booking.startsAt,
          previousEndsAt: booking.endsAt,
        ),
      ),
    );
  }

  Future<void> _refreshOnce() async {
    if (_polling || _opening) return;
    final sessionUserId = _sessionUserId();
    _polling = true;
    if (mounted) setState(() => _notice = null);
    try {
      final fetched = await _fetchFreshDetail();
      if (!_sameSession(sessionUserId)) return;
      _syncAfterRefresh(fetched.previous, fetched.fresh);
    } on Failure {
      // El error queda en el proveedor y se muestra con reintento.
    } finally {
      _polling = false;
      if (mounted) {
        setState(() {});
        _leavePaymentAction();
      } else {
        _refreshPending = false;
      }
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
        appBar: AppBar(leading: back, title: const Text('Pago de la reserva')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Notice('La reserva no es válida.'),
          ),
        ),
      );
    }
    ref.watch(bookingSessionScopeProvider);
    ref.listen(sessionProvider.select((state) => state.value?.id), (
      previous,
      next,
    ) {
      // La carga inicial de la sesión (null -> usuario) no es un cambio de
      // cuenta; sí lo es un cierre (usuario -> null) o un usuario distinto.
      if (previous == next || !mounted || (previous == null && next != null)) {
        return;
      }
      setState(() {
        _dropInitial = true;
        _notice = null;
        _copied = false;
      });
      ref.invalidate(bookingTransferInstructionsProvider(widget.bookingId));
    });
    final detail = ref.watch(myBookingDetailProvider(widget.bookingId));
    final error = detail.error;
    final unavailable =
        error is Failure &&
        (error.status == 401 || error.status == 403 || error.status == 404);
    // A definitive rejection remains authoritative through later network
    // errors/loading. Only a fresh successful detail can restore the booking.
    if (unavailable) {
      _detailUnavailable = true;
    } else if (!detail.isLoading && !detail.hasError && detail.hasValue) {
      _detailUnavailable = false;
    }
    final providerBooking =
        _detailUnavailable ||
            (_dropInitial && (detail.isLoading || detail.hasError))
        ? null
        : detail.value;
    final booking =
        providerBooking ??
        (_dropInitial || _detailUnavailable ? null : widget.initial);
    final loadError = detail.hasError
        ? bookingErrorMessage(detail.error)
        : null;
    if (booking == null) {
      return Scaffold(
        backgroundColor: mist,
        appBar: AppBar(leading: back, title: const Text('Pago de la reserva')),
        body: detail.when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Notice(bookingErrorMessage(error)),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(myBookingDetailProvider(widget.bookingId)),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
          data: (value) => _body(value, loadError: null),
        ),
      );
    }
    return Scaffold(
      backgroundColor: mist,
      appBar: AppBar(leading: back, title: const Text('Pago de la reserva')),
      body: _body(booking, loadError: loadError),
    );
  }

  Widget _body(MyBooking booking, {String? loadError}) {
    final now = _now();
    final zone = _zone(booking);
    final pendingCard =
        booking.paymentMethod == 'card' && booking.status == 'pending_payment';
    final expired = pendingCard && bookingHoldExpired(booking.expiresAt, now);
    _countdownActive = pendingCard && !expired && booking.expiresAt != null;
    final section = switch (booking.paymentMethod) {
      'card' => _cardSection(booking, now, expired),
      'transfer' => _transferSection(booking),
      'cash' => _cashSection(booking),
      _ => const <Widget>[Notice('Medio de pago no reconocido.', error: false)],
    };
    return PageBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PaymentFact(label: 'Código', value: booking.publicCode),
          _PaymentFact(label: 'Establecimiento', value: _venueName(booking)),
          _PaymentFact(label: 'Cancha', value: _spaceName(booking)),
          _PaymentFact(
            label: 'Fecha',
            value: bookingDayLabel(booking, timezone: zone),
          ),
          _PaymentFact(
            label: 'Horario',
            value: bookingTimeRange(booking, timezone: zone),
          ),
          _PaymentFact(label: 'Valor', value: bookingPriceLabel(booking)),
          _PaymentFact(
            label: 'Estado de la reserva',
            value: bookingStatusLabel(booking.status),
          ),
          _PaymentFact(
            label: 'Estado del pago',
            value: bookingPaymentStatusText(booking),
          ),
          const SizedBox(height: 8),
          if (_notice != null) Notice(_notice!),
          if (loadError != null) ...[
            Notice(loadError),
            TextButton(
              onPressed: () =>
                  ref.invalidate(myBookingDetailProvider(widget.bookingId)),
              child: const Text('Reintentar'),
            ),
          ],
          ...section,
        ],
      ),
    );
  }

  List<Widget> _cardSection(MyBooking booking, DateTime now, bool expired) {
    const header = Text(
      'Pago con tarjeta',
      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
    );
    if (booking.status != 'pending_payment') {
      final message = switch (booking.status) {
        'confirmed' || 'checked_in' || 'completed' =>
          booking.paymentStatus == 'paid'
              ? 'El pago de la reserva fue confirmado.'
              : 'La reserva está confirmada.',
        'expired' =>
          'La reserva venció; el enlace de pago ya no está disponible.',
        'cancelled' =>
          'La reserva fue cancelada; el enlace de pago ya no está disponible.',
        _ => 'La reserva ya no está pendiente de pago.',
      };
      final canRebook =
          booking.status == 'expired' || booking.status == 'cancelled';
      return [
        header,
        const SizedBox(height: 8),
        Notice(message, error: false),
        if (canRebook) ...[
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () => _rebook(booking),
            child: const Text('Elegir horario'),
          ),
        ],
      ];
    }
    if (expired) {
      return [
        header,
        const SizedBox(height: 8),
        const Notice('El plazo para pagar venció.', error: false),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () => _rebook(booking),
          child: const Text('Elegir horario'),
        ),
        TextButton(
          onPressed: _polling || _opening ? null : _refreshOnce,
          child: Text(_polling ? 'Actualizando estado…' : 'Actualizar estado'),
        ),
      ];
    }
    final remaining = bookingPaymentRemaining(booking.expiresAt, now);
    return [
      header,
      const SizedBox(height: 8),
      const Text('Pago en curso'),
      if (remaining != null)
        Text(
          'Tiempo restante: ${formatBookingCountdown(remaining)}',
          key: const ValueKey('booking-payment-countdown'),
        )
      else
        const Text(
          'No se pudo verificar el plazo de pago. Actualiza el estado.',
        ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _opening || _polling || remaining == null
            ? null
            : () => _openPaymentLink(booking),
        child: Text(
          _opening ? 'Abriendo enlace de pago…' : 'Abrir enlace de pago',
        ),
      ),
      TextButton(
        onPressed: _polling || _opening ? null : _refreshOnce,
        child: Text(_polling ? 'Actualizando estado…' : 'Actualizar estado'),
      ),
    ];
  }

  List<Widget> _transferSection(MyBooking booking) {
    const header = Text(
      'Pago por transferencia',
      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
    );
    if (booking.status == 'checked_in') {
      return [
        header,
        const SizedBox(height: 8),
        Notice(
          booking.paymentStatus == 'paid'
              ? 'El pago de la reserva ya está registrado.'
              : 'La reserva está en cancha; consulta el estado del pago en la sede.',
          error: false,
        ),
      ];
    }
    final active =
        booking.status == 'pending_payment' || booking.status == 'confirmed';
    if (!active) {
      return [
        header,
        const SizedBox(height: 8),
        const Notice('La reserva ya no está activa.', error: false),
      ];
    }
    if (booking.paymentStatus == 'paid') {
      return [
        header,
        const SizedBox(height: 8),
        const Notice('El pago de la reserva ya está registrado.', error: false),
      ];
    }
    final instructions = ref.watch(
      bookingTransferInstructionsProvider(booking.id),
    );
    return [
      header,
      const SizedBox(height: 8),
      const Text(
        'Realiza la transferencia con la llave de la sede antes de tu reserva.',
      ),
      const SizedBox(height: 8),
      instructions.when(
        skipLoadingOnRefresh: false,
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Notice(transferInstructionsError(error)),
            TextButton(
              onPressed: () => ref.invalidate(
                bookingTransferInstructionsProvider(booking.id),
              ),
              child: const Text('Reintentar'),
            ),
          ],
        ),
        data: (data) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PaymentFact(
              label: 'Llave de transferencia',
              value: data.transferKey,
            ),
            OutlinedButton.icon(
              onPressed: () => _copyKey(data.transferKey),
              icon: const Icon(Icons.copy),
              label: const Text('Copiar llave'),
            ),
            if (_copied)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Llave copiada.',
                  style: TextStyle(color: blue, fontWeight: FontWeight.w600),
                ),
              ),
            const SizedBox(height: 8),
            Notice(
              booking.status == 'pending_payment'
                  ? 'La reserva está pendiente de pago; guarda la llave y realiza la transferencia. Esto no es un comprobante de pago.'
                  : 'La reserva está confirmada; guarda la llave y realiza la transferencia. Esto no es un comprobante de pago.',
              error: false,
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _cashSection(MyBooking booking) {
    final active =
        booking.status == 'pending_payment' ||
        booking.status == 'confirmed' ||
        booking.status == 'checked_in';
    if (booking.paymentStatus == 'paid') {
      return [
        const Text(
          'Pago en efectivo',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        const Notice('El pago de la reserva ya está registrado.', error: false),
      ];
    }
    if (!active) {
      return [
        const Text(
          'Pago en efectivo',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        const Notice('La reserva ya no está activa.', error: false),
      ];
    }
    return [
      const Text(
        'Pago en efectivo',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
      const SizedBox(height: 8),
      Text('Valor a pagar: ${bookingPriceLabel(booking)}'),
      const SizedBox(height: 4),
      const Text(
        'Paga directamente en el establecimiento antes de tu reserva.',
      ),
      const SizedBox(height: 8),
      Notice(
        active
            ? 'El pago se registra al recibirlo en la sede; esta vista no es un comprobante de pago.'
            : 'La reserva ya no está activa.',
        error: false,
      ),
    ];
  }
}

class _PaymentFact extends StatelessWidget {
  const _PaymentFact({required this.label, required this.value});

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
