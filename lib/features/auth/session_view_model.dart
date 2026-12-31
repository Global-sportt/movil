import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import 'session_repository.dart';

final sessionProvider = AsyncNotifierProvider<SessionViewModel, Session?>(
  SessionViewModel.new,
);

class SessionViewModel extends AsyncNotifier<Session?> {
  Timer? _timer;
  bool _retriedUnauthorized = false;

  /// Época de sesión: un cierre de sesión descarta renovaciones pendientes.
  int _epoch = 0;

  @override
  Future<Session?> build() async {
    ref.onDispose(() => _timer?.cancel());
    final session = await ref.watch(repositoryProvider).restore();
    if (ref.mounted) _schedule(session);
    return session;
  }

  void _schedule(Session? session) {
    _timer?.cancel();
    if (session != null) {
      final remaining = session.expires.difference(DateTime.now());
      _timer = Timer(remaining, () => unawaited(refresh()));
    }
  }

  Future<void> login(String email, String password) async {
    final session = await ref.read(repositoryProvider).login(email, password);
    if (!ref.mounted) return;
    _retriedUnauthorized = false;
    _schedule(session);
    state = AsyncData(session);
  }

  Future<void> refresh() async {
    if (state.isLoading) return;
    _timer?.cancel();
    final epoch = _epoch;
    // Con una sesión visible la renovación es silenciosa: cambiar a
    // AsyncLoading haría que el router abandonara la pantalla actual.
    if (state.value == null) state = const AsyncLoading();
    final next = await AsyncValue.guard(ref.read(repositoryProvider).restore);
    // Un cierre de sesión durante la renovación descarta su resultado.
    if (!ref.mounted || epoch != _epoch) return;
    _schedule(next.value);
    state = next;
  }

  Future<void> logout() async {
    if (state.isLoading) return;
    _timer?.cancel();
    _epoch++;
    _retriedUnauthorized = false;
    state = const AsyncLoading();
    final next = await AsyncValue.guard<Session?>(() async {
      await ref.read(repositoryProvider).logout();
      return null;
    });
    if (ref.mounted) state = next;
  }

  Future<Json> nearby(Json params) => get<Json>('me/venues', params: params);

  /// GET autenticado con un único reintento tras renovar la sesión vencida.
  Future<T> get<T>(String path, {Json? params}) => _authorized(
    (repository) => repository.authedGet<T>(path, params: params),
  );

  /// POST autenticado; conserva la sesión y los encabezados al reintentar.
  Future<T> post<T>(String path, Json body, {Map<String, String>? headers}) =>
      _authorized(
        (repository) => repository.authedPost<T>(path, body, headers: headers),
      );

  Future<T> _authorized<T>(
    Future<T> Function(SessionRepository repository) call,
  ) async {
    final current = state.value;
    try {
      final data = await call(ref.read(repositoryProvider));
      if (ref.mounted && identical(current, state.value)) {
        _retriedUnauthorized = false;
      }
      return data;
    } on Failure catch (e) {
      if (e.status != 401 || !ref.mounted || _retriedUnauthorized) rethrow;
      final latest = state.value;
      if (latest == null) rethrow;
      // Un cambio de usuario invalida el reintento de la operación anterior.
      if (current != null && latest.id != current.id) rethrow;
      _retriedUnauthorized = true;
      if (identical(latest, current)) {
        await refresh();
        if (!ref.mounted) rethrow;
        final renewed = state.value;
        if (renewed == null || (current != null && renewed.id != current.id)) {
          rethrow;
        }
      }
      // Si otra renovación ya terminó para el mismo usuario, se repite una
      // sola vez con el token vigente; si no, se repite tras renovar aquí.
      final result = await call(ref.read(repositoryProvider));
      _retriedUnauthorized = false;
      return result;
    }
  }
}
