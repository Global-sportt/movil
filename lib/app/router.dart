import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/api.dart';
import '../features/auth/login_page.dart';
import '../features/auth/register_page.dart';
import '../features/auth/session_repository.dart';
import '../features/auth/session_view_model.dart';
import '../features/connection/connection.dart';
import '../features/discovery/discovery_repository.dart';
import '../features/discovery/home_page.dart';
import '../features/discovery/location_page.dart';

String? redirectFor(String path, AsyncValue<Session?> session, bool selected) {
  if (path == '/conexion') return null;
  if (session.isLoading || session.hasError) return path == '/' ? null : '/';
  final role = session.value?.role;
  if (role == null) {
    return path == '/login' || path == '/recuperar' || path == '/registro'
        ? null
        : '/login';
  }
  final destination = switch (role) {
    Role.owner => '/dueno',
    Role.staff => '/administrador',
    Role.customer => selected ? '/inicio' : '/ubicacion',
  };
  return path == destination ? null : destination;
}

final routerProvider = Provider<GoRouter>((ref) {
  final changes = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => changes.value++);
  ref.listen(areaProvider, (_, _) => changes.value++);
  final router = GoRouter(
    refreshListenable: changes,
    redirect: (_, state) => redirectFor(
      state.uri.path,
      ref.read(sessionProvider),
      ref.read(areaProvider) != null,
    ),
    routes: [
      GoRoute(path: '/', builder: (_, _) => const _Startup()),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/registro', builder: (_, _) => const RegisterPage()),
      GoRoute(
        path: '/recuperar',
        builder: (_, _) => const LoginPage(recover: true),
      ),
      GoRoute(path: '/conexion', builder: (_, _) => const ConnectionPage()),
      GoRoute(path: '/ubicacion', builder: (_, _) => const LocationPage()),
      for (final route in ['/inicio', '/administrador', '/dueno'])
        GoRoute(path: route, builder: (_, _) => const HomePage()),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    changes.dispose();
  });
  return router;
});

class _Startup extends ConsumerWidget {
  const _Startup();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return Scaffold(
      body: Center(
        child: session.hasError
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(errorMessage(session.error)),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () =>
                          ref.read(sessionProvider.notifier).refresh(),
                      child: const Text('Reintentar'),
                    ),
                    TextButton(
                      onPressed: () =>
                          ref.read(sessionProvider.notifier).logout(),
                      child: const Text('Cerrar sesión'),
                    ),
                  ],
                ),
              )
            : const CircularProgressIndicator(),
      ),
    );
  }
}
