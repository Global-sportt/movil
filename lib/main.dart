import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/api.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const label = String.fromEnvironment('ENVIRONMENT', defaultValue: 'testing');
  const url = String.fromEnvironment('API_BASE_URL');
  try {
    final config = AppConfig(Environment.values.byName(label), url);
    runApp(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [configProvider.overrideWithValue(config)],
        child: const GlobalSport(),
      ),
    );
  } on ArgumentError {
    _invalidConfiguration();
  } on FormatException {
    _invalidConfiguration();
  }
}

void _invalidConfiguration() {
  runApp(
    const MaterialApp(
      home: Scaffold(
        body: Center(child: Text('Revisa el entorno y la URL de la API.')),
      ),
    ),
  );
}
