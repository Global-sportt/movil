import 'package:material_ui/material_ui.dart';

/// Título de las pantallas de acceso y registro.
const authTitleStyle = TextStyle(
  fontWeight: FontWeight.w800,
  fontSize: 25,
  letterSpacing: -.8,
);

/// Texto secundario de las pantallas de acceso y registro.
const authMutedStyle = TextStyle(color: Color(0xff476584));

/// Indicador de carga pequeño para los botones de acceso y registro.
class AuthSpinner extends StatelessWidget {
  const AuthSpinner({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}

/// Botón de ojo para mostrar u ocultar la contraseña de un campo.
class PasswordVisibilityToggle extends StatelessWidget {
  const PasswordVisibilityToggle({
    super.key,
    required this.visible,
    required this.onPressed,
  });

  final bool visible;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: visible ? 'Ocultar contraseña' : 'Mostrar contraseña',
    onPressed: onPressed,
    icon: Icon(
      visible ? Icons.visibility_outlined : Icons.visibility_off_outlined,
      size: 20,
    ),
  );
}
