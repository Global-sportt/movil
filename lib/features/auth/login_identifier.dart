/// Tipo de identificador aceptado en el acceso.
///
/// El correo ingresa con contraseña; el celular ingresa con un código de un
/// solo uso enviado por WhatsApp. La API recibe solo el celular en
/// `POST auth/whatsapp/code`, así que una cédula no abre ese flujo.
enum LoginIdentifierKind { email, phone }

/// Limpia el identificador: el correo en minúsculas y el celular en sus diez
/// dígitos nacionales (descarta `+57`, espacios, paréntesis y guiones).
String normalizeLoginIdentifier(String raw) {
  final trimmed = raw.trim();
  if (trimmed.contains('@')) return trimmed.toLowerCase();
  final digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('57')) {
    return digits.substring(2);
  }
  return digits;
}

/// Correo o celular colombiano de diez dígitos que empieza por 3.
///
/// Devuelve `null` mientras el texto todavía no es un identificador válido.
/// Con `emailOnly` (recuperación de contraseña) solo se acepta correo.
LoginIdentifierKind? loginIdentifierKind(String raw, {bool emailOnly = false}) {
  final value = normalizeLoginIdentifier(raw);
  if (value.isEmpty) return null;
  if (RegExp(r'[a-zA-Z@]').hasMatch(value)) {
    final email =
        value.length <= 254 &&
        RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
    return email ? LoginIdentifierKind.email : null;
  }
  if (emailOnly) return null;
  return RegExp(r'^3\d{9}$').hasMatch(value) ? LoginIdentifierKind.phone : null;
}

/// Solo el celular usa el código por WhatsApp.
bool usesWhatsAppCode(LoginIdentifierKind? kind) =>
    kind == LoginIdentifierKind.phone;
