import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/discovery/courts_repository.dart';

import 'mocks/courts_mock.dart';

void main() {
  late CourtsMock mock;
  setUp(() => mock = CourtsMock());
  test(
    'consulta pública conserva sede, fecha, zona, moneda e importe exacto',
    () async {
      final data = await mock.repository.fetch(query);
      expect(
        mock.requests.single.path,
        'public/establishments/${query.slug}/availability',
      );
      expect(mock.requests.single.queryParameters, {'date': query.date});
      expect(
        mock.requests.single.headers.containsKey('Authorization'),
        isFalse,
      );
      expect(data.query, query);
      expect(data.timezone, timezone);
      expect(data.currency, currency);
      expect(data.courts.single.id, courtId);
      expect(
        data.courts.single.slots.single.priceMinor.toString(),
        availability()['spaces'][0]['slots'][0]['priceMinor'],
      );
    },
  );
  test('filtra la cancha sin perder su identificador', () async {
    final selected = (slug: query.slug, date: query.date, spaceId: courtId);
    final data = await mock.repository.fetch(selected);
    expect(data.query, selected);
    expect(mock.requests.single.queryParameters['spaceId'], courtId);
  });
  test('lista vacía es un resultado válido', () async {
    mock.response['spaces'] = <Json>[];
    expect((await mock.repository.fetch(query)).courts, isEmpty);
  });
  test('fecha imposible no envía ninguna petición', () async {
    await expectLater(
      mock.repository.fetch((
        slug: query.slug,
        date: invalidDate,
        spaceId: null,
      )),
      throwsArgumentError,
    );
    expect(mock.requests, isEmpty);
  });
  test('respuesta sin canchas es inválida', () async {
    mock.response.remove('spaces');
    await expectLater(mock.repository.fetch(query), throwsA(isA<Failure>()));
  });
  test('rechaza una respuesta de otra fecha', () async {
    mock.response['date'] = invalidDate;
    await expectLater(mock.repository.fetch(query), throwsA(isA<Failure>()));
  });
  test('rechaza franjas con datos incompletos', () async {
    (mock.response['spaces'][0]['slots'][0] as Json).remove('startsAt');
    await expectLater(mock.repository.fetch(query), throwsA(isA<Failure>()));
  });
  test('conserva el error 404 y ofrece mensaje específico', () async {
    mock.status = 404;
    await expectLater(
      mock.repository.fetch(query),
      throwsA(isA<Failure>().having((e) => e.status, 'status', 404)),
    );
    expect(
      courtErrorMessage(const Failure(Problem.http, 404)),
      contains('ya no está disponible'),
    );
  });
  for (final kind in [
    DioExceptionType.connectionError,
    DioExceptionType.receiveTimeout,
  ]) {
    test('propaga ${kind.name} para permitir reintentar', () async {
      mock.error = kind;
      await expectLater(mock.repository.fetch(query), throwsA(isA<Failure>()));
      mock.error = null;
      expect((await mock.repository.fetch(query)).courts, isNotEmpty);
    });
  }
}
