import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/discovery/courts_repository.dart';

import 'mocks/courts_mock.dart';

Json _court(CourtsMock mock) =>
    (mock.response['spaces'] as List<dynamic>).first as Json;
Json _slot(CourtsMock mock) =>
    (_court(mock)['slots'] as List<dynamic>).first as Json;

void main() {
  test('rechaza sede, cancha o fecha inválidas sin consultar la API', () async {
    final mock = CourtsMock();
    for (final bad in [
      (slug: '', date: query.date, spaceId: null),
      (slug: 'sede/otra', date: query.date, spaceId: null),
      (slug: 'sede..otra', date: query.date, spaceId: null),
      (slug: query.slug, date: query.date, spaceId: '  '),
      (slug: query.slug, date: '', spaceId: null),
      (slug: query.slug, date: '2027-1-4', spaceId: null),
      (slug: query.slug, date: 'sin-fecha', spaceId: null),
    ]) {
      await expectLater(mock.repository.fetch(bad), throwsArgumentError);
    }
    expect(mock.requests, isEmpty);
  });

  test('rechaza listas y elementos con tipos incorrectos', () async {
    final mock = CourtsMock();
    mock.response['spaces'] = 'no-es-lista';
    await expectLater(mock.repository.fetch(query), throwsA(isA<Failure>()));

    final other = CourtsMock();
    other.response['spaces'] = [42];
    await expectLater(other.repository.fetch(query), throwsA(isA<Failure>()));
  });

  test('rechaza franjas con importe o moneda inválidos', () async {
    final badPrice = CourtsMock();
    _slot(badPrice)['priceMinor'] = 'no-numero';
    await expectLater(
      badPrice.repository.fetch(query),
      throwsA(isA<Failure>()),
    );

    final negative = CourtsMock();
    _slot(negative)['priceMinor'] = '-100';
    await expectLater(
      negative.repository.fetch(query),
      throwsA(isA<Failure>()),
    );

    final noCurrency = CourtsMock();
    _slot(noCurrency).remove('currency');
    await expectLater(
      noCurrency.repository.fetch(query),
      throwsA(isA<Failure>()),
    );
  });

  test('rechaza franjas con rango o disponibilidad inválidos', () async {
    final reversed = CourtsMock();
    final slot = _slot(reversed);
    slot['endsAt'] = slot['startsAt'];
    await expectLater(
      reversed.repository.fetch(query),
      throwsA(isA<Failure>()),
    );

    final unavailableType = CourtsMock();
    _slot(unavailableType)['available'] = 'true';
    await expectLater(
      unavailableType.repository.fetch(query),
      throwsA(isA<Failure>()),
    );
  });

  test('ignora imágenes no seguras y deportes que no son texto', () async {
    final mock = CourtsMock();
    final court = _court(mock);
    court['presentationImageUrl'] = 'http://example.test/cancha.png';
    court['sport'] = 12;
    final result = await mock.repository.fetch(query);
    expect(result.courts.single.image, isNull);
    expect(result.courts.single.sport, isNull);

    final withUser = CourtsMock();
    _court(withUser)['presentationImageUrl'] =
        'https://user:pass@example.test/cancha.png';
    expect(
      (await withUser.repository.fetch(query)).courts.single.image,
      isNull,
    );
  });

  test(
    'rechaza una cancha filtrada que no corresponde al identificador',
    () async {
      final mock = CourtsMock();
      await expectLater(
        mock.repository.fetch((
          slug: query.slug,
          date: query.date,
          spaceId: 'otra',
        )),
        throwsA(isA<Failure>()),
      );
    },
  );

  test('mensaje de error distingue el 404 de otros fallos', () {
    expect(
      courtErrorMessage(const Failure(Problem.http, 404)),
      'El establecimiento o la cancha ya no está disponible.',
    );
    const failure = Failure(Problem.connection);
    expect(courtErrorMessage(failure), errorMessage(failure));
    expect(courtErrorMessage(StateError('x')), errorMessage(null));
  });
}
