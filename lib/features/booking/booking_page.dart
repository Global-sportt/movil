import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../auth/session_repository.dart';
import '../auth/session_view_model.dart';
import '../discovery/courts_repository.dart';
import '../discovery/courts_section.dart';
import 'booking_confirmation_page.dart';
import 'booking_payment_page.dart';
import 'booking_repository.dart';

enum _DayAvailability { unknown, available, unavailable }

class _Attempt {
  _Attempt({
    required this.key,
    required this.signature,
    required this.slot,
    required this.method,
    required this.query,
    required this.timezone,
  });

  final String key;
  final String signature;
  final CourtSlot slot;
  final BookingPaymentMethod method;
  final CourtQuery query;

  /// Zona horaria del establecimiento cuando se creó el intento. Se conserva
  /// para mostrar la reserva recuperada con la hora de la sede aunque la fecha
  /// visible haya cambiado y su disponibilidad no esté cargada.
  final String? timezone;
  bool uncertain = false;
}

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];

/// Nueva reserva de una cancha seleccionada: fecha, horario disponible y
/// medio de pago. La creación usa `Idempotency-Key` por intento y reintenta la
/// misma solicitud ante un fallo de red.
class BookingPage extends ConsumerStatefulWidget {
  const BookingPage({
    required this.slug,
    required this.spaceId,
    required this.spaceName,
    required this.venueName,
    this.initialDate,
    this.initialMethod,
    this.previousStartsAt,
    this.previousEndsAt,
    super.key,
  });

  final String slug;
  final String spaceId;
  final String spaceName;
  final String venueName;

  /// Fecha consultada en la ficha de la sede; se conserva al abrir la reserva.
  final DateTime? initialDate;

  /// Medio de pago preseleccionado al volver desde el pago vencido.
  final BookingPaymentMethod? initialMethod;

  /// Franja anterior para ofrecer «Volver a elegir esta franja» solo cuando la
  /// disponibilidad actualizada confirma que sigue libre.
  final DateTime? previousStartsAt;
  final DateTime? previousEndsAt;

  @override
  ConsumerState<BookingPage> createState() => _BookingPageState();
}

class _BookingPageState extends ConsumerState<BookingPage>
    with WidgetsBindingObserver {
  /// Mismo horizonte que la ficha de la sede.
  static const _horizonDays = 60;
  late DateTime _today;
  late DateTime _date;
  final _dayState = <String, _DayAvailability>{};
  CourtSlot? _slot;
  late BookingPaymentMethod _method;
  bool _submitting = false;
  String? _submitError;
  _Attempt? _attempt;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _method = widget.initialMethod ?? BookingPaymentMethod.cash;
    final now = ref.read(calendarClockProvider)();
    _today = DateUtils.dateOnly(now);
    final initial = widget.initialDate;
    _date = initial == null
        ? _today
        : _clamp(initial.isBefore(_today) ? _today : initial);
    _scheduleMidnight(now);
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  void _scheduleMidnight(DateTime now) {
    _midnight?.cancel();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(tomorrow.difference(now), _refreshDay);
  }

  void _refreshDay() {
    final now = ref.read(calendarClockProvider)();
    final today = DateUtils.dateOnly(now);
    if (today != _today) {
      final previous = _date;
      final last = _shift(today, _horizonDays);
      final adjusted = previous.isBefore(today)
          ? today
          : previous.isAfter(last)
          ? last
          : previous;
      _dayState.removeWhere((key, _) => key.compareTo(dateOnly(today)) < 0);
      setState(() {
        _today = today;
        _date = adjusted;
        if (!adjusted.isAtSameMomentAs(previous)) {
          _slot = null;
          _submitError = null;
        }
      });
    }
    _scheduleMidnight(now);
  }

  DateTime _clamp(DateTime value) {
    final last = _shift(_today, _horizonDays);
    if (value.isBefore(_today)) return _today;
    if (value.isAfter(last)) return last;
    return DateUtils.dateOnly(value);
  }

  DateTime _shift(DateTime date, int days) =>
      DateTime(date.year, date.month, date.day + days);

  CourtQuery _queryFor(DateTime date) =>
      (slug: widget.slug, date: dateOnly(date), spaceId: widget.spaceId);

  Court? _courtIn(CourtAvailability availability) {
    for (final court in availability.courts) {
      if (court.id == widget.spaceId) return court;
    }
    return null;
  }

  List<CourtSlot> _freeSlots(Court? court) => [
    for (final slot in court?.slots ?? const <CourtSlot>[])
      if (slot.available) slot,
  ];

  void _selectDate(DateTime date) {
    if (DateUtils.isSameDay(date, _date)) return;
    final current = ref.read(courtAvailabilityProvider(_queryFor(_date))).value;
    if (current != null) {
      _dayState[dateOnly(_date)] = _freeSlots(_courtIn(current)).isEmpty
          ? _DayAvailability.unavailable
          : _DayAvailability.available;
    }
    setState(() {
      _date = DateUtils.dateOnly(date);
      _slot = null;
      _submitError = null;
    });
  }

  Future<void> _pickDate() async {
    final now = ref.read(calendarClockProvider)();
    final today = DateUtils.dateOnly(now);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: today,
      lastDate: _shift(today, _horizonDays),
      helpText: 'Elige la fecha',
    );
    if (picked == null || !mounted) return;
    // El calendario pudo quedar abierto mientras cambiaba el día: se valida la
    // fecha devuelta contra los límites vigentes antes de consultar.
    _refreshDay();
    final last = _shift(_today, _horizonDays);
    final adjusted = picked.isBefore(_today)
        ? _today
        : picked.isAfter(last)
        ? last
        : picked;
    if (!DateUtils.isSameDay(adjusted, _date)) _selectDate(adjusted);
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(sessionProvider).value?.role;
    final back = IconButton(
      tooltip: 'Volver',
      icon: const Icon(Icons.arrow_back),
      onPressed: () => Navigator.of(context).pop(),
    );
    if (role != Role.customer) {
      return Scaffold(
        backgroundColor: mist,
        appBar: AppBar(leading: back, title: const Text('Nueva reserva')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Notice('Solo el Cliente puede reservar desde la app.'),
          ),
        ),
      );
    }
    final query = _queryFor(_date);
    ref.listen<AsyncValue<CourtAvailability>>(
      courtAvailabilityProvider(query),
      (_, next) => _onAvailability(query.date, next),
    );
    final availability = ref.watch(courtAvailabilityProvider(query));
    return Scaffold(
      backgroundColor: mist,
      appBar: AppBar(leading: back, title: const Text('Nueva reserva')),
      body: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.venueName,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              widget.spaceName,
              style: const TextStyle(color: Color(0xff466184)),
            ),
            const SizedBox(height: 16),
            const Text(
              'Elige la fecha',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var index = 0; index <= _horizonDays; index++)
                    _dayChip(_shift(_today, index)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Elige el horario',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            availability.when(
              skipLoadingOnRefresh: false,
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => Column(
                children: [
                  Notice(courtErrorMessage(error)),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(courtAvailabilityProvider(query)),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
              data: _slots,
            ),
            const SizedBox(height: 16),
            const Text(
              '¿Cómo vas a pagar?',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final option in BookingPaymentMethod.values)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: _method == option,
                    onSelected: _submitting
                        ? null
                        : (_) => _chooseMethod(option),
                  ),
              ],
            ),
            if (_submitError != null) Notice(_submitError!),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _slot == null || _submitting ? null : _submit,
              child: Text(_submitting ? 'Reservando…' : 'Confirmar reserva'),
            ),
          ],
        ),
      ),
    );
  }

  void _onAvailability(String dateKey, AsyncValue<CourtAvailability> next) {
    if (!next.hasValue) return;
    final free = _freeSlots(_courtIn(next.requireValue));
    final state = free.isEmpty
        ? _DayAvailability.unavailable
        : _DayAvailability.available;
    final current = _slot;
    final slotStillFree =
        current != null &&
        free.any(
          (slot) =>
              slot.startsAt.isAtSameMomentAs(current.startsAt) &&
              slot.endsAt.isAtSameMomentAs(current.endsAt),
        );
    if (_dayState[dateKey] == state && (current == null || slotStillFree)) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _dayState[dateKey] = state;
      if (!slotStillFree) _slot = null;
    });
  }

  Widget _slots(CourtAvailability availability) {
    final court = _courtIn(availability);
    if (court == null) {
      return const Notice('La cancha ya no está disponible para esta fecha.');
    }
    final free = _freeSlots(court);
    if (free.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Notice(
            'No quedan horarios disponibles para esta fecha.',
            error: false,
          ),
          TextButton(
            onPressed: _submitting ? null : _pickDate,
            child: const Text('Elegir otra fecha'),
          ),
        ],
      );
    }
    CourtSlot? previous;
    final previousStartsAt = widget.previousStartsAt;
    final previousEndsAt = widget.previousEndsAt;
    if (previousStartsAt != null && previousEndsAt != null) {
      for (final slot in free) {
        if (slot.startsAt.isAtSameMomentAs(previousStartsAt) &&
            slot.endsAt.isAtSameMomentAs(previousEndsAt)) {
          previous = slot;
          break;
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (previous != null) ...[
          _previousSlotButton(previous),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final slot in free) _slotChip(slot, availability)],
        ),
      ],
    );
  }

  Widget _previousSlotButton(CourtSlot slot) => OutlinedButton(
    onPressed: _submitting ? null : () => _chooseSlot(slot),
    child: const Text('Volver a elegir esta franja'),
  );

  Widget _dayChip(DateTime day) {
    final key = dateOnly(day);
    final selected = DateUtils.isSameDay(day, _date);
    final state = _dayState[key] ?? _DayAvailability.unknown;
    final (label, icon, tone) = switch (state) {
      _DayAvailability.available => ('Con horarios', Icons.check_circle, blue),
      _DayAvailability.unavailable => (
        'Sin horarios',
        Icons.block,
        const Color(0xff8a9bb0),
      ),
      _DayAvailability.unknown => (
        'Por consultar',
        Icons.help_outline,
        const Color(0xff8a9bb0),
      ),
    };
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: '${dateLabel(day)}: $label',
        child: InkWell(
          key: ValueKey('booking-day-$key'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => _selectDate(day),
          child: Container(
            width: 74,
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            decoration: BoxDecoration(
              color: selected ? navy : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? navy : border),
            ),
            child: Column(
              children: [
                Text(
                  _weekdays[day.weekday - 1],
                  style: TextStyle(
                    fontSize: 11,
                    color: selected ? Colors.white70 : const Color(0xff466184),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${day.day}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: selected ? Colors.white : navy,
                  ),
                ),
                const SizedBox(height: 2),
                Icon(icon, size: 14, color: selected ? lime : tone),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _slotChip(CourtSlot slot, CourtAvailability availability) {
    final selected =
        _slot != null &&
        _slot!.startsAt.isAtSameMomentAs(slot.startsAt) &&
        _slot!.endsAt.isAtSameMomentAs(slot.endsAt);
    final range =
        '${slotTime(slot.startsAt, timezone: availability.timezone)} – '
        '${slotTime(slot.endsAt, timezone: availability.timezone)}';
    final price = formatPrice(slot.priceMinor, slot.currency);
    return InkWell(
      key: ValueKey('booking-slot-${slot.startsAt.toUtc().toIso8601String()}'),
      borderRadius: BorderRadius.circular(12),
      onTap: _submitting ? null : () => _chooseSlot(slot),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? lime : mist,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? lime : border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(range, style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(price, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }

  String _signatureFor(CourtSlot slot, BookingPaymentMethod method) =>
      '${slot.startsAt.toUtc().toIso8601String()}|'
      '${slot.endsAt.toUtc().toIso8601String()}|${method.wire}';

  String? _timezone() =>
      ref.read(courtAvailabilityProvider(_queryFor(_date))).value?.timezone;

  /// Resuelve un intento con resultado incierto antes de cambiar de franja o
  /// de medio de pago. Devuelve `true` si se puede continuar con el cambio.
  Future<bool> _reconcilePending() async {
    final attempt = _attempt;
    if (attempt == null || !attempt.uncertain) return true;
    final timezone = attempt.timezone;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    Booking? previous;
    try {
      previous = await ref
          .read(bookingRepositoryProvider)
          .findAttempt(
            spaceId: widget.spaceId,
            startsAt: attempt.slot.startsAt,
            endsAt: attempt.slot.endsAt,
            method: attempt.method,
          );
    } on Failure catch (error) {
      if (!mounted) return false;
      setState(() {
        _submitting = false;
        _submitError = bookingErrorMessage(error);
      });
      return false;
    }
    if (!mounted) return false;
    if (previous != null) {
      _attempt = null;
      setState(() => _submitting = false);
      await _openConfirmation(previous, timezone);
      return false;
    }
    _attempt = null;
    setState(() => _submitting = false);
    return true;
  }

  Future<void> _chooseSlot(CourtSlot slot) async {
    if (_submitting) return;
    final query = _queryFor(_date);
    // Tocar la misma franja y el mismo medio de un intento incierto no
    // reconcilia aquí: se conserva el intento y su `Idempotency-Key` para que
    // `_submit` busque la reserva y, si no existe, reintente con la misma clave.
    final pending = _attempt;
    final samePending =
        pending != null &&
        pending.uncertain &&
        pending.query == query &&
        pending.signature == _signatureFor(slot, _method);
    if (!samePending && !await _reconcilePending()) return;
    if (!mounted || _submitting) return;
    // Si la fecha cambió mientras se reconciliaba el intento, la franja ya no
    // pertenece al día visible y no debe seleccionarse.
    if (_queryFor(_date) != query) return;
    setState(() {
      _slot = slot;
      _submitError = null;
    });
  }

  Future<void> _chooseMethod(BookingPaymentMethod method) async {
    if (_submitting || method == _method) return;
    if (!await _reconcilePending()) return;
    if (!mounted || _submitting) return;
    setState(() {
      _method = method;
      _submitError = null;
    });
  }

  Future<void> _submit() async {
    final slot = _slot;
    final method = _method;
    final query = _queryFor(_date);
    if (slot == null || _submitting) return;
    final signature = _signatureFor(slot, method);
    var attempt = _attempt;
    if (attempt != null && attempt.signature != signature) {
      if (attempt.uncertain) {
        if (!await _reconcilePending()) return;
        if (!mounted || _submitting) return;
        // La fecha, la franja o el medio no pueden cambiar durante la espera.
        final currentSlot = _slot;
        if (_queryFor(_date) != query ||
            currentSlot == null ||
            !currentSlot.startsAt.isAtSameMomentAs(slot.startsAt) ||
            !currentSlot.endsAt.isAtSameMomentAs(slot.endsAt) ||
            _method != method) {
          return;
        }
        attempt = _attempt;
        if (attempt != null && attempt.signature != signature) attempt = null;
      } else {
        attempt = null;
        _attempt = null;
      }
    }
    if (attempt == null || attempt.signature != signature) {
      attempt = _Attempt(
        key: newIdempotencyKey(),
        signature: signature,
        slot: slot,
        method: method,
        query: query,
        timezone: _timezone(),
      );
      _attempt = attempt;
    }
    final current = attempt;
    final repository = ref.read(bookingRepositoryProvider);
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      if (current.uncertain) {
        // Resultado incierto del intento anterior: si la reserva ya existe se
        // muestra; si no, se reintenta con la misma clave.
        Booking? previous;
        try {
          previous = await repository.findAttempt(
            spaceId: widget.spaceId,
            startsAt: current.slot.startsAt,
            endsAt: current.slot.endsAt,
            method: current.method,
          );
        } on Failure {
          previous = null;
        }
        if (previous != null) {
          if (!mounted) return;
          _attempt = null;
          await _openConfirmation(previous, current.timezone);
          return;
        }
        if (!mounted) return;
        // Si la fecha, la franja o el medio cambiaron durante la búsqueda, no
        // se envía la creación con los datos de la consulta anterior.
        final currentSlot = _slot;
        if (_queryFor(_date) != current.query ||
            currentSlot == null ||
            !currentSlot.startsAt.isAtSameMomentAs(current.slot.startsAt) ||
            !currentSlot.endsAt.isAtSameMomentAs(current.slot.endsAt) ||
            _method != current.method) {
          setState(() => _submitting = false);
          return;
        }
      }
      final booking = await repository.create(
        spaceId: widget.spaceId,
        startsAt: current.slot.startsAt,
        endsAt: current.slot.endsAt,
        method: current.method,
        idempotencyKey: current.key,
      );
      if (!mounted) return;
      _attempt = null;
      await _openConfirmation(booking, current.timezone);
    } on Failure catch (error) {
      if (!mounted) return;
      await _handleFailure(error, repository, current, current.timezone);
    }
  }

  Future<void> _handleFailure(
    Failure error,
    BookingRepository repository,
    _Attempt attempt,
    String? timezone,
  ) async {
    if (error.code == 'IDEMPOTENCY_KEY_REUSED') {
      // Se conserva la clave y el intento en recuperación hasta encontrar la
      // reserva o reintentar con la misma clave.
      attempt.uncertain = true;
      Booking? previous;
      try {
        previous = await repository.findAttempt(
          spaceId: widget.spaceId,
          startsAt: attempt.slot.startsAt,
          endsAt: attempt.slot.endsAt,
          method: attempt.method,
        );
      } on Failure {
        previous = null;
      }
      if (!mounted) return;
      if (previous != null) {
        _attempt = null;
        await _openConfirmation(previous, timezone);
        return;
      }
      setState(() {
        _submitting = false;
        _submitError = bookingErrorMessage(error);
      });
      return;
    }
    if (error.code == 'SLOT_TAKEN') {
      _attempt = null;
      ref.invalidate(courtAvailabilityProvider(attempt.query));
      if (!mounted) return;
      final sameQuery = attempt.query == _queryFor(_date);
      setState(() {
        _submitting = false;
        if (sameQuery) {
          _slot = null;
          _submitError = bookingErrorMessage(error);
        }
      });
      return;
    }
    if (error.kind == Problem.connection ||
        error.kind == Problem.timeout ||
        error.kind == Problem.invalidData ||
        (error.kind == Problem.http && (error.status ?? 0) >= 500)) {
      // Mismo intento: se conserva la clave para reintentar la misma solicitud.
      // Cualquier fallo de transporte (incluida la conexión genérica), un 5xx o
      // una respuesta 2xx ilegible dejan el resultado en duda, así que el
      // próximo intento comprueba antes si la reserva existe.
      attempt.uncertain = true;
      setState(() {
        _submitting = false;
        _submitError = bookingErrorMessage(error);
      });
      return;
    }
    // Un 4xx definitivo descarta un intento nuevo; si el intento ya era
    // incierto, se conserva su clave porque el primer POST sigue sin resolver.
    if (identical(_attempt, attempt) && !attempt.uncertain) _attempt = null;
    setState(() {
      _submitting = false;
      _submitError = bookingErrorMessage(error);
    });
  }

  BookingPaymentMethod? _methodFromWire(String wire) => switch (wire) {
    'cash' => BookingPaymentMethod.cash,
    'transfer' => BookingPaymentMethod.transfer,
    'card' => BookingPaymentMethod.card,
    _ => null,
  };

  Future<void> _openConfirmation(Booking booking, String? timezone) async {
    setState(() {
      _submitting = false;
      _slot = null;
    });
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => BookingConfirmationPage(
          booking: booking,
          venueName: widget.venueName,
          spaceName: widget.spaceName,
          timezone: timezone ?? '',
          rebookTarget: BookingRebookTarget(
            slug: widget.slug,
            spaceId: widget.spaceId,
            spaceName: widget.spaceName,
            venueName: widget.venueName,
            timezone: timezone,
            paymentMethod: _methodFromWire(booking.paymentMethod) ?? _method,
          ),
        ),
      ),
    );
  }
}
