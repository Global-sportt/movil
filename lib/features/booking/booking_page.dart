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
import 'booking_repository.dart';

enum _DayAvailability { unknown, available, unavailable }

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
    super.key,
  });

  final String slug;
  final String spaceId;
  final String spaceName;
  final String venueName;

  /// Fecha consultada en la ficha de la sede; se conserva al abrir la reserva.
  final DateTime? initialDate;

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
  BookingPaymentMethod _method = BookingPaymentMethod.cash;
  bool _submitting = false;
  String? _submitError;
  String? _attemptKey;
  String? _attemptSignature;
  bool _attemptUncertain = false;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
                        : (_) => setState(() {
                            _method = option;
                            _submitError = null;
                          }),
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
      return const Notice(
        'No hay horarios disponibles para esta fecha.',
        error: false,
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [for (final slot in free) _slotChip(slot, availability)],
    );
  }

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
      onTap: _submitting
          ? null
          : () => setState(() {
              _slot = slot;
              _submitError = null;
            }),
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

  void _clearAttempt() {
    _attemptKey = null;
    _attemptSignature = null;
    _attemptUncertain = false;
  }

  Future<void> _submit() async {
    final slot = _slot;
    if (slot == null || _submitting) return;
    final signature =
        '${slot.startsAt.toUtc().toIso8601String()}|'
        '${slot.endsAt.toUtc().toIso8601String()}|${_method.wire}';
    if (_attemptSignature != signature || _attemptKey == null) {
      _attemptKey = newIdempotencyKey();
      _attemptSignature = signature;
      _attemptUncertain = false;
    }
    final key = _attemptKey!;
    final uncertain = _attemptUncertain;
    final timezone = ref
        .read(courtAvailabilityProvider(_queryFor(_date)))
        .value
        ?.timezone;
    final repository = ref.read(bookingRepositoryProvider);
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      if (uncertain) {
        // Resultado incierto del intento anterior: si la reserva ya existe se
        // muestra; si no, se reintenta con la misma clave.
        Booking? previous;
        try {
          previous = await repository.findAttempt(
            spaceId: widget.spaceId,
            startsAt: slot.startsAt,
            endsAt: slot.endsAt,
            method: _method,
          );
        } on Failure {
          previous = null;
        }
        if (previous != null) {
          if (!mounted) return;
          _clearAttempt();
          await _openConfirmation(previous, timezone);
          return;
        }
      }
      final booking = await repository.create(
        spaceId: widget.spaceId,
        startsAt: slot.startsAt,
        endsAt: slot.endsAt,
        method: _method,
        idempotencyKey: key,
      );
      if (!mounted) return;
      _clearAttempt();
      await _openConfirmation(booking, timezone);
    } on Failure catch (error) {
      if (!mounted) return;
      await _handleFailure(error, repository, slot, timezone);
    }
  }

  Future<void> _handleFailure(
    Failure error,
    BookingRepository repository,
    CourtSlot slot,
    String? timezone,
  ) async {
    if (error.code == 'IDEMPOTENCY_KEY_REUSED') {
      // Se conserva la clave y el intento en recuperación hasta encontrar la
      // reserva o reintentar con la misma clave.
      _attemptUncertain = true;
      Booking? previous;
      try {
        previous = await repository.findAttempt(
          spaceId: widget.spaceId,
          startsAt: slot.startsAt,
          endsAt: slot.endsAt,
          method: _method,
        );
      } on Failure {
        previous = null;
      }
      if (!mounted) return;
      final found = previous;
      if (found != null) {
        _clearAttempt();
        await _openConfirmation(found, timezone);
        return;
      }
      setState(() {
        _submitting = false;
        _submitError = bookingErrorMessage(error);
      });
      return;
    }
    if (error.code == 'SLOT_TAKEN') {
      _clearAttempt();
      setState(() {
        _submitting = false;
        _slot = null;
        _submitError = bookingErrorMessage(error);
      });
      ref.invalidate(courtAvailabilityProvider(_queryFor(_date)));
      return;
    }
    if (error.kind == Problem.connection ||
        error.kind == Problem.timeout ||
        error.kind == Problem.invalidData ||
        (error.kind == Problem.http && (error.status ?? 0) >= 500)) {
      // Mismo intento: se conserva la clave para reintentar la misma solicitud.
      // Un timeout, un 5xx o una respuesta 2xx ilegible dejan el resultado en
      // duda, así que el próximo intento comprueba antes si la reserva existe.
      _attemptUncertain = error.kind != Problem.connection;
      setState(() {
        _submitting = false;
        _submitError = bookingErrorMessage(error);
      });
      return;
    }
    _clearAttempt();
    setState(() {
      _submitting = false;
      _submitError = bookingErrorMessage(error);
    });
  }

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
        ),
      ),
    );
  }
}
