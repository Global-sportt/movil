import 'package:flutter_test/flutter_test.dart';
import 'package:movil/features/auth/login_identifier.dart';

void main() {
  test('clasifica correo y celular', () {
    expect(
      loginIdentifierKind(' Cliente@Example.Test '),
      LoginIdentifierKind.email,
    );
    expect(loginIdentifierKind('3001234567'), LoginIdentifierKind.phone);
    expect(loginIdentifierKind('+57 300 123 4567'), LoginIdentifierKind.phone);
  });

  test('descarta identificadores incompletos o que no son celular', () {
    expect(loginIdentifierKind(''), isNull);
    expect(loginIdentifierKind('12345'), isNull);
    expect(loginIdentifierKind('30012345'), isNull);
    expect(loginIdentifierKind('1234567890'), isNull);
    expect(loginIdentifierKind('correo@'), isNull);
    expect(loginIdentifierKind('cliente'), isNull);
  });

  test('normaliza el valor que viaja a la API', () {
    expect(
      normalizeLoginIdentifier(' Cliente@Example.Test '),
      'cliente@example.test',
    );
    expect(normalizeLoginIdentifier('+57 (300) 123-4567'), '3001234567');
  });

  test('solo el celular usa el código de WhatsApp', () {
    expect(usesWhatsAppCode(LoginIdentifierKind.phone), isTrue);
    expect(usesWhatsAppCode(LoginIdentifierKind.email), isFalse);
    expect(usesWhatsAppCode(null), isFalse);
  });

  test('la recuperación solo acepta correo', () {
    expect(
      loginIdentifierKind('cliente@example.test', emailOnly: true),
      LoginIdentifierKind.email,
    );
    expect(loginIdentifierKind('3001234567', emailOnly: true), isNull);
    expect(loginIdentifierKind('3001234567'), LoginIdentifierKind.phone);
  });
}
