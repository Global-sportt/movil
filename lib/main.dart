import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/api.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const label = String.fromEnvironment('ENVIRONMENT', defaultValue: 'testing');
  const url = String.fromEnvironment('API_BASE_URL');
  const webUrl = String.fromEnvironment('WEB_APP_URL');
  try {
    if (webUrl.trim().isEmpty) {
      throw const FormatException('Configura WEB_APP_URL para este entorno.');
    }
    final config = AppConfig(
      Environment.values.byName(label),
      url,
      webUrl: webUrl,
    );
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
        body: Center(
          child: Text('Revisa el entorno, la URL de la API y la del portal.'),
        ),
      ),
    ),
  );
}
