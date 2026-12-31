import 'package:material_ui/material_ui.dart';

const navy = Color(0xff0b2b51);
const blue = Color(0xff067cbf);
const lime = Color(0xffbcfa26);
const mist = Color(0xfff4f7fb);
const border = Color(0xffd4e1f1);

ThemeData appTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: blue,
      primary: blue,
      onSurface: navy,
      surface: Colors.white,
    ),
  );
  const line = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
    borderSide: BorderSide(color: border),
  );
  return base.copyWith(
    scaffoldBackgroundColor: Colors.white,
    textTheme: base.textTheme.apply(bodyColor: navy, displayColor: navy),
    inputDecorationTheme: const InputDecorationTheme(
      border: line,
      enabledBorder: line,
      filled: true,
      fillColor: Colors.white,
      prefixIconColor: Color(0xff526c89),
      contentPadding: EdgeInsets.all(14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: navy,
        backgroundColor: Colors.white,
        side: const BorderSide(color: border),
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: navy,
      centerTitle: false,
    ),
  );
}

/// Logotipo oficial de Global Sport.
///
/// `dark` usa la versión blanca y lima para fondos azul marino (encabezado del
/// acceso y llamada a la acción); la versión clara usa el lockup azul sobre
/// fondos claros (barras de la app).
class Brand extends StatelessWidget {
  const Brand({super.key, this.dark = false});
  final bool dark;
  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Global Sport',
    child: Image.asset(
      dark ? 'assets/logo-white.png' : 'assets/logo-wordmark.png',
      height: dark ? 30 : 26,
      excludeFromSemantics: true,
      fit: BoxFit.contain,
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(padding: const EdgeInsets.all(24), child: child),
        ),
      ),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.error = true});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        text,
        style: TextStyle(
          color: error ? Theme.of(context).colorScheme.error : navy,
        ),
      ),
    ),
  );
}
