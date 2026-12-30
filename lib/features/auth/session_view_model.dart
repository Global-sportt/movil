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
    // Con una sesión visible la renovación es silenciosa: cambiar a
    // AsyncLoading haría que el router abandonara la pantalla actual.
    if (state.value == null) state = const AsyncLoading();
    final next = await AsyncValue.guard(ref.read(repositoryProvider).restore);
    if (!ref.mounted) return;
    _schedule(next.value);
    state = next;
  }

  Future<void> logout() async {
    if (state.isLoading) return;
    _timer?.cancel();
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
      final canRenew =
          e.status == 401 &&
          ref.mounted &&
          identical(current, state.value) &&
          !_retriedUnauthorized;
      if (!canRenew) rethrow;
      _retriedUnauthorized = true;
      await refresh();
      if (!ref.mounted) rethrow;
      final renewed = state.value;
      // Solo se repite si la sesión renovada pertenece al mismo usuario.
      if (renewed == null || (current != null && renewed.id != current.id)) {
        rethrow;
      }
      // Una sola repetición con el mismo cuerpo y los mismos encabezados.
      final result = await call(ref.read(repositoryProvider));
      _retriedUnauthorized = false;
      return result;
    }
  }
}
