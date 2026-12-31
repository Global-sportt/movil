import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import 'session_repository.dart';

final sessionProvider = AsyncNotifierProvider<SessionViewModel, Session?>(
  SessionViewModel.new,
);

class SessionViewModel extends AsyncNotifier<Session?> {
  Timer? _timer;
  bool _renewalBlocked = false;
  Future<bool>? _renewal;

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
    _epoch++;
    _renewalBlocked = false;
    _renewal = null;
    final session = await ref.read(repositoryProvider).login(email, password);
    if (!ref.mounted) return;
    _schedule(session);
    state = AsyncData(session);
  }

  Future<String> requestWhatsAppCode(String identifier) =>
      ref.read(repositoryProvider).requestWhatsAppCode(identifier);

  Future<void> loginWithWhatsAppCode(String identifier, String code) async {
    _epoch++;
    _renewalBlocked = false;
    _renewal = null;
    final session = await ref
        .read(repositoryProvider)
        .loginWithWhatsAppCode(identifier, code);
    if (!ref.mounted) return;
    _schedule(session);
    state = AsyncData(session);
  }

  Future<void> refresh() async {
    await _refreshInternal();
  }

  /// Renueva la sesión y devuelve si quedó una sesión válida.
  Future<bool> _refreshInternal() async {
    if (state.isLoading) return false;
    _timer?.cancel();
    final epoch = _epoch;
    // Con una sesión visible la renovación es silenciosa: cambiar a
    // AsyncLoading o a error haría que el router abandonara la pantalla
    // actual, incluso con una solicitud en curso.
    final visible = state.value != null;
    if (!visible) state = const AsyncLoading();
    final next = await AsyncValue.guard(ref.read(repositoryProvider).restore);
    // Un cierre de sesión durante la renovación descarta su resultado.
    if (!ref.mounted || epoch != _epoch) return false;
    if (next.hasError && visible) {
      // Un fallo transitorio de renovación conserva la sesión visible para no
      // desmontar la pantalla y libera el bloqueo de renovaciones: el fallo no
      // confirma que la sesión sea inválida, así que el próximo 401 debe poder
      // renovar (antes, tras un 401 repetido, este estado dejaba la app sin
      // forma de renovar hasta cerrar sesión).
      _renewalBlocked = false;
      return false;
    }
    if (next.value != null) _renewalBlocked = false;
    _schedule(next.value);
    state = next;
    return next.value != null;
  }

  Future<void> logout() async {
    if (state.isLoading) return;
    _timer?.cancel();
    _epoch++;
    _renewalBlocked = false;
    _renewal = null;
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

  /// Comparte una sola renovación entre las solicitudes que reciben 401.
  Future<bool> _renewSession() {
    final pending = _renewal;
    if (pending != null) return pending;
    late final Future<bool> future;
    future = _refreshInternal().whenComplete(() {
      if (identical(_renewal, future)) _renewal = null;
    });
    _renewal = future;
    return future;
  }

  Future<T> _authorized<T>(
    Future<T> Function(SessionRepository repository) call,
  ) async {
    final current = state.value;
    T result;
    try {
      result = await call(ref.read(repositoryProvider));
    } on Failure catch (e) {
      if (e.status != 401 || !ref.mounted) rethrow;
      final latest = state.value;
      if (latest == null) rethrow;
      // Un cambio de usuario invalida el reintento de la operación anterior.
      if (current != null && latest.id != current.id) rethrow;
      if (identical(latest, current)) {
        if (_renewalBlocked && _renewal == null) rethrow;
        final refreshed = await _renewSession();
        if (!ref.mounted || !refreshed) rethrow;
        final renewed = state.value;
        if (renewed == null || (current != null && renewed.id != current.id)) {
          rethrow;
        }
      }
      // Una sola repetición por solicitud con el token vigente.
      try {
        result = await call(ref.read(repositoryProvider));
      } on Failure catch (repeat) {
        if (repeat.status == 401) _renewalBlocked = true;
        rethrow;
      }
    }
    _renewalBlocked = false;
    return result;
  }
}
