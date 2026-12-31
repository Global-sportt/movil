import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../discovery/courts_section.dart';
import 'booking_detail_page.dart';
import 'booking_labels.dart';
import 'my_bookings_repository.dart';

enum _Scope { upcoming, history }

/// Mis reservas del Cliente: `GET /me/bookings` con paginación por cursor y
/// pestañas Próximas e Historial.
class MyBookingsPage extends ConsumerStatefulWidget {
  const MyBookingsPage({super.key});

  @override
  ConsumerState<MyBookingsPage> createState() => _MyBookingsPageState();
}

class _MyBookingsPageState extends ConsumerState<MyBookingsPage>
    with WidgetsBindingObserver {
  _Scope _scope = _Scope.upcoming;
  Timer? _boundary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _boundary?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Reclasifica la vista cuando la siguiente reserva activa termina.
  void _scheduleBoundary(List<MyBooking> items) {
    _boundary?.cancel();
    final now = ref.read(calendarClockProvider)();
    final next = nextUpcomingBoundary(items, now);
    if (next == null) return;
    final delay = next.difference(now);
    if (delay.isNegative) return;
    _boundary = Timer(delay, () {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver de crear una reserva o de un pago se refresca el listado.
    if (state != AppLifecycleState.resumed) return;
    if (!ref.read(myBookingsProvider).isLoading) {
      ref.invalidate(myBookingsProvider);
    }
  }

  Future<void> _openDetail(MyBooking booking) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookingDetailPage(bookingId: booking.id),
      ),
    );
    if (!mounted) return;
    // Al volver del detalle el listado se actualiza aunque el cambio haya
    // ocurrido en el servidor.
    ref.invalidate(myBookingsProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(bookingSessionScopeProvider);
    final bookings = ref.watch(myBookingsProvider);
    final now = ref.read(calendarClockProvider)();
    if (bookings.hasValue) {
      _scheduleBoundary(bookings.requireValue.items);
    } else {
      _boundary?.cancel();
    }
    return Scaffold(
      backgroundColor: mist,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Mis reservas'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
            onPressed: bookings.isLoading
                ? null
                : () => ref.read(myBookingsProvider.notifier).refresh(),
          ),
        ],
      ),
      body: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<_Scope>(
              segments: const [
                ButtonSegment<_Scope>(
                  value: _Scope.upcoming,
                  label: Text('Próximas'),
                ),
                ButtonSegment<_Scope>(
                  value: _Scope.history,
                  label: Text('Historial'),
                ),
              ],
              selected: {_scope},
              onSelectionChanged: (selection) =>
                  setState(() => _scope = selection.first),
            ),
            const SizedBox(height: 12),
            bookings.when(
              skipLoadingOnRefresh: false,
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => Column(
                children: [
                  Notice(bookingErrorMessage(error)),
                  TextButton(
                    onPressed: () =>
                        ref.read(myBookingsProvider.notifier).refresh(),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
              data: (state) => _list(state, now),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(MyBookingsState state, DateTime now) {
    final upcoming = _scope == _Scope.upcoming;
    final visible = [
      for (final booking in state.items)
        if (isUpcomingBooking(booking, now) == upcoming) booking,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.loadMoreError != null)
          Notice(errorMessage(state.loadMoreError)),
        if (visible.isEmpty)
          Notice(
            upcoming
                ? (state.hasMore
                      ? 'No hay reservas próximas en lo cargado. Carga más '
                            'para seguir buscando.'
                      : 'No tienes reservas próximas.')
                : (state.hasMore
                      ? 'No hay reservas en el historial cargado. Carga más '
                            'para seguir buscando.'
                      : 'Todavía no tienes reservas en tu historial.'),
            error: false,
          )
        else
          for (final booking in visible)
            _BookingCard(booking: booking, onTap: () => _openDetail(booking)),
        if (state.hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton(
              onPressed: state.loadingMore
                  ? null
                  : () => ref.read(myBookingsProvider.notifier).loadMore(),
              child: Text(
                state.loadingMore ? 'Cargando más…' : 'Cargar más reservas',
              ),
            ),
          ),
      ],
    );
  }
}

class _BookingCard extends StatelessWidget {
  const _BookingCard({required this.booking, required this.onTap});
  final MyBooking booking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    key: ValueKey('booking-card-${booking.id}'),
    margin: const EdgeInsets.only(bottom: 12),
    color: Colors.white,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: border),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    bookingListName(booking),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  bookingStatusLabel(booking.status),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              bookingEstablishmentLabel(booking),
              style: const TextStyle(color: Color(0xff466184)),
            ),
            const SizedBox(height: 4),
            Text('${bookingDayLabel(booking)} · ${bookingTimeRange(booking)}'),
            const SizedBox(height: 4),
            Text(
              bookingPriceLabel(booking),
              style: const TextStyle(color: Color(0xff466184)),
            ),
          ],
        ),
      ),
    ),
  );
}
