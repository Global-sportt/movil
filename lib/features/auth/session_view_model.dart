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

  Future<String> requestWhatsAppCode(String identifier) =>
      ref.read(repositoryProvider).requestWhatsAppCode(identifier);

  Future<void> loginWithWhatsAppCode(String identifier, String code) async {
    final session = await ref
        .read(repositoryProvider)
        .loginWithWhatsAppCode(identifier, code);
    if (!ref.mounted) return;
    _retriedUnauthorized = false;
    _schedule(session);
    state = AsyncData(session);
  }

  Future<void> refresh() async {
    if (state.isLoading) return;
    _timer?.cancel();
    state = const AsyncLoading();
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

  Future<Json> nearby(Json params) async {
    final current = state.value;
    try {
      final data = await ref.read(repositoryProvider).nearby(params);
      if (ref.mounted && identical(current, state.value)) {
        _retriedUnauthorized = false;
      }
      return data;
    } on Failure catch (e) {
      if (e.status == 401 &&
          ref.mounted &&
          identical(current, state.value) &&
          !_retriedUnauthorized) {
        _retriedUnauthorized = true;
        await refresh();
      }
      rethrow;
    }
  }
}
