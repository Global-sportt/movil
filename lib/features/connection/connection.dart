import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';

class ConnectionRepository {
  ConnectionRepository(this._api);
  final Api _api;
  Future<bool> check() async {
    final data = await _api.get<Json>('auth/providers');
    if (data['password'] is! bool) throw const Failure(Problem.invalidData);
    return data['password'] as bool;
  }
}

final connectionProvider = FutureProvider.autoDispose<bool>((ref) {
  return ConnectionRepository(ref.watch(apiProvider)).check();
}, retry: (_, _) => null);

class ConnectionPage extends ConsumerWidget {
  const ConnectionPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(configProvider);
    final result = ref.watch(connectionProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Conexión'),
        leading: IconButton(
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/login');
            }
          },
        ),
      ),
      body: PageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Brand(),
            const SizedBox(height: 24),
            Text(switch (config.environment) {
              Environment.development => 'Desarrollo',
              Environment.testing => 'Pruebas',
              Environment.production => 'Producción',
            }, style: Theme.of(context).textTheme.titleLarge),
            Text(config.base.host),
            const SizedBox(height: 24),
            result.when(
              data: (active) => Notice(
                active ? 'Conexión disponible. Puedes iniciar sesión.' : 'Conexión disponible. El acceso con contraseña está desactivado.',
                error: !active,
              ),
              error: (e, _) => Notice(errorMessage(e)),
              loading: () => const LinearProgressIndicator(),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: result.isLoading
                  ? null
                  : () => ref.invalidate(connectionProvider),
              child: const Text('Volver a comprobar'),
            ),
          ],
        ),
      ),
    );
  }
}
