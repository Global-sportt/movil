import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/theme.dart';
import '../auth/session_repository.dart';
import '../auth/session_view_model.dart';
import '../booking/booking_page.dart';
import 'courts_repository.dart';

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

String dateOnly(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String dateLabel(DateTime date) =>
    '${_weekdays[date.weekday - 1]} ${date.day} '
    '${_months[date.month - 1]} ${date.year}';

bool _zonesReady = false;

void _ensureTimeZones() {
  if (_zonesReady) return;
  tzdata.initializeTimeZones();
  _zonesReady = true;
}

String slotTime(DateTime instant, {String? timezone}) {
  var local = instant.toLocal();
  final zone = timezone?.trim();
  if (zone != null && zone.isNotEmpty) {
    _ensureTimeZones();
    try {
      local = tz.TZDateTime.from(instant, tz.getLocation(zone));
    } on tz.LocationNotFoundException {
      // Si la API envía una zona desconocida, conserva la hora del móvil.
    }
  }
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

// ISO 4217 scales, with whole pesos for COP by platform contract.
int currencyExponent(String currency) {
  final code = currency.trim().toUpperCase();
  if ({
    'COP',
    'BIF',
    'CLP',
    'DJF',
    'GNF',
    'ISK',
    'JPY',
    'KMF',
    'KRW',
    'PYG',
    'RWF',
    'UGX',
    'UYI',
    'VND',
    'VUV',
    'XAF',
    'XOF',
    'XPF',
  }.contains(code)) {
    return 0;
  }
  if ({'BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND'}.contains(code)) {
    return 3;
  }
  if ({'CLF', 'UYW'}.contains(code)) return 4;
  return 2;
}

String formatPrice(BigInt minorUnits, String currency) {
  final code = currency.trim().toUpperCase();
  final scale = currencyExponent(code);
  final digits = minorUnits.abs().toString().padLeft(scale + 1, '0');
  final whole = scale == 0
      ? digits
      : digits.substring(0, digits.length - scale);
  final fraction = scale == 0
      ? ''
      : ',${digits.substring(digits.length - scale)}';
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  final sign = minorUnits.isNegative ? '-' : '';
  return '$sign$code $grouped$fraction';
}

final calendarClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

class CourtsSection extends ConsumerStatefulWidget {
  const CourtsSection({required this.slug, this.venueName = '', super.key});
  final String slug;
  final String venueName;

  @override
  ConsumerState<CourtsSection> createState() => _CourtsSectionState();
}

class _CourtsSectionState extends ConsumerState<CourtsSection>
    with WidgetsBindingObserver {
  static const _horizonDays = 60;
  late DateTime _today;
  Timer? _midnight;
  late DateTime _date;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final now = ref.read(calendarClockProvider)();
    _today = DateUtils.dateOnly(now);
    _date = _today;
    _scheduleMidnight(now);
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
      setState(() {
        _today = today;
        _date = _clamp(_date);
      });
    }
    _scheduleMidnight(now);
  }

  DateTime _clamp(DateTime value) {
    final last = _shift(_today, _horizonDays);
    return value.isBefore(_today)
        ? _today
        : value.isAfter(last)
        ? last
        : value;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  DateTime _shift(DateTime date, int days) =>
      DateTime(date.year, date.month, date.day + days);

  CourtQuery get _query =>
      (slug: widget.slug, date: dateOnly(_date), spaceId: null);

  void _select(DateTime date) {
    _refreshDay();
    setState(() => _date = _clamp(DateUtils.dateOnly(date)));
  }

  Future<void> _pickDate() async {
    _refreshDay();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _today,
      lastDate: _shift(_today, _horizonDays),
      helpText: 'Elige la fecha',
    );
    if (picked != null && mounted) _select(picked);
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final canGoBack = _date.isAfter(_today);
    final canGoForward = _date.isBefore(_shift(_today, _horizonDays));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Canchas',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(
              tooltip: 'Día anterior',
              onPressed: canGoBack ? () => _select(_shift(_date, -1)) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(dateLabel(_date)),
              ),
            ),
            IconButton(
              tooltip: 'Día siguiente',
              onPressed: canGoForward ? () => _select(_shift(_date, 1)) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ref
            .watch(courtAvailabilityProvider(query))
            .when(
              skipLoadingOnRefresh: false,
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LinearProgressIndicator(),
              ),
              error: (e, _) => Column(
                children: [
                  Notice(courtErrorMessage(e)),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(courtAvailabilityProvider(query)),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
              data: (availability) => _Availability(
                availability: availability,
                slug: widget.slug,
                venueName: widget.venueName,
                date: _date,
                canBook:
                    ref.watch(sessionProvider).value?.role == Role.customer,
              ),
            ),
      ],
    );
  }
}

class _Availability extends StatelessWidget {
  const _Availability({
    required this.availability,
    required this.slug,
    required this.venueName,
    required this.date,
    required this.canBook,
  });
  final CourtAvailability availability;
  final String slug;
  final String venueName;
  final DateTime date;
  final bool canBook;

  @override
  Widget build(BuildContext context) {
    if (availability.courts.isEmpty) {
      return const Notice(
        'No hay canchas disponibles para esta fecha.',
        error: false,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final court in availability.courts)
          _CourtCard(
            court: court,
            timezone: availability.timezone,
            slug: slug,
            venueName: venueName,
            date: date,
            canBook: canBook,
          ),
      ],
    );
  }
}

class _CourtCard extends StatelessWidget {
  const _CourtCard({
    required this.court,
    required this.timezone,
    required this.slug,
    required this.venueName,
    required this.date,
    required this.canBook,
  });
  final Court court;
  final String timezone;
  final String slug;
  final String venueName;
  final DateTime date;
  final bool canBook;

  @override
  Widget build(BuildContext context) {
    final sport = court.sport?.trim();
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _CourtPhoto(image: court.image),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        court.name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (sport != null && sport.isNotEmpty)
                        Text(
                          sport,
                          style: const TextStyle(color: Color(0xff466184)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (court.slots.isEmpty)
              const Notice(
                'Sin franjas disponibles para esta fecha.',
                error: false,
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final slot in court.slots)
                    _SlotChip(slot: slot, timezone: timezone),
                ],
              ),
            if (canBook) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => BookingPage(
                        slug: slug,
                        spaceId: court.id,
                        spaceName: court.name,
                        venueName: venueName,
                        initialDate: date,
                      ),
                    ),
                  ),
                  child: const Text('Reservar'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CourtPhoto extends StatelessWidget {
  const _CourtPhoto({required this.image});
  final Uri? image;
  static const _fallback = Icon(Icons.sports_soccer, color: blue, size: 30);

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(
      color: mist,
      child: Center(child: _fallback),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 60,
        height: 60,
        child: image == null
            ? placeholder
            : Image.network(
                image.toString(),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({required this.slot, required this.timezone});
  final CourtSlot slot;
  final String timezone;

  @override
  Widget build(BuildContext context) {
    final range =
        '${slotTime(slot.startsAt, timezone: timezone)} – '
        '${slotTime(slot.endsAt, timezone: timezone)}';
    final price = formatPrice(slot.priceMinor, slot.currency);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: slot.available ? lime : mist,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: slot.available ? lime : border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(range, style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(
            price,
            style: TextStyle(
              fontSize: 12,
              decoration: slot.available ? null : TextDecoration.lineThrough,
            ),
          ),
          if (!slot.available)
            const Text('No disponible', style: TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
