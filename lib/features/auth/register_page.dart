import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../discovery/discovery_repository.dart' show normalizeCity;
import 'register_repository.dart';

/// Catálogo de sexo que acepta `POST auth/register`.
const sexLabels = <String, String>{
  'masculino': 'Masculino',
  'femenino': 'Femenino',
  'otro': 'Otro',
  'no_especifica': 'Prefiero no decir',
};

/// Alta de usuario de Global Sport.
///
/// Espeja el formulario del portal web y el DTO `RegisterDto`: crea la cuenta
/// con `POST auth/register` y recuerda que el primer ingreso exige verificar el
/// correo.
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});
  @override
  ConsumerState<RegisterPage> createState() => _RegisterState();
}

class _RegisterState extends ConsumerState<RegisterPage> {
  final form = GlobalKey<FormState>();
  final firstName = TextEditingController();
  final lastName = TextEditingController();
  final nationalId = TextEditingController();
  final email = TextEditingController();
  final birth = TextEditingController();
  final address = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  String sex = 'masculino';
  ResidenceCity? city;
  bool busy = false, hide = true, created = false;
  String? error;
  String? message;

  @override
  void dispose() {
    firstName.dispose();
    lastName.dispose();
    nationalId.dispose();
    email.dispose();
    birth.dispose();
    address.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  String? _validateFirstName(String? value) {
    final input = value?.trim() ?? '';
    if (input.isEmpty) return 'Ingresa tus nombres.';
    if (input.length > 80) return 'No puede superar 80 caracteres.';
    return null;
  }

  String? _validateLastName(String? value) {
    final input = value?.trim() ?? '';
    if (input.isEmpty) return 'Ingresa tus apellidos.';
    if (input.length > 80) return 'No puede superar 80 caracteres.';
    return null;
  }

  String? _validateNationalId(String? value) =>
      RegExp(r'^\d{6,10}$')
          .hasMatch((value ?? '').replaceAll(RegExp(r'\D'), ''))
      ? null
      : 'Ingresa una cédula de 6 a 10 dígitos.';

  String? _validateEmail(String? value) {
    final input = (value ?? '').trim();
    if (input.isEmpty) return 'Ingresa tu correo.';
    final valid =
        input.length <= 254 &&
        RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(input);
    return valid ? null : 'Ingresa un correo válido.';
  }

  String? _validateAddress(String? value) {
    final input = (value ?? '').trim();
    if (input.isEmpty) return 'Ingresa la dirección.';
    if (input.length > 300) return 'La dirección es demasiado larga.';
    return null;
  }

  String? _validatePassword(String? value) {
    final input = value ?? '';
    if (input.length < 12) {
      return 'La contraseña debe tener al menos 12 caracteres.';
    }
    if (input.length > 128) {
      return 'La contraseña no puede superar 128 caracteres.';
    }
    return null;
  }

  String? _validateConfirm(String? value) {
    if (value == null || value.isEmpty) return 'Confirma la contraseña.';
    return value == password.text ? null : 'Las contraseñas no coinciden.';
  }

  /// Acepta una fecha `AAAA-MM-DD` anterior a hoy y con 13 años cumplidos.
  DateTime? parseBirthDate(String? value) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$')
        .firstMatch((value ?? '').trim());
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (!date.isBefore(today)) return null;
    var age = now.year - year;
    if (now.month < month || (now.month == month && now.day < day)) age -= 1;
    return age >= 13 ? date : null;
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final last = DateTime(now.year - 13, now.month, now.day);
    final first = DateTime(1920);
    final current = parseBirthDate(birth.text);
    final initial =
        current != null && !current.isBefore(first) && !current.isAfter(last)
        ? current
        : DateTime(now.year - 18, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: 'Fecha de nacimiento',
    );
    if (picked == null || !mounted) return;
    setState(() {
      birth.text =
          '${picked.year.toString().padLeft(4, '0')}-'
          '${picked.month.toString().padLeft(2, '0')}-'
          '${picked.day.toString().padLeft(2, '0')}';
    });
  }

  Future<void> _pickCity(List<ResidenceCity> cities) async {
    final picked = await showModalBottomSheet<ResidenceCity>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CitySearchSheet(cities: cities),
    );
    if (picked == null || !mounted) return;
    setState(() => city = picked);
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    final target = city;
    if (target == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await ref
          .read(registerRepositoryProvider)
          .register(
            RegisterInput(
              firstName: firstName.text.trim(),
              lastName: lastName.text.trim(),
              nationalId: nationalId.text.replaceAll(RegExp(r'\D'), ''),
              email: email.text.trim().toLowerCase(),
              residenceAddress: address.text.trim(),
              residenceCityCode: target.code,
              residenceCity: target.name,
              birthDate: birth.text.trim(),
              sex: sex,
              password: password.text,
            ),
          );
      if (mounted) {
        setState(() {
          created = true;
          message = result;
        });
      }
    } on Failure catch (e) {
      if (mounted) setState(() => error = _failureMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _failureMessage(Failure failure) {
    if (failure.kind != Problem.http) return failure.message;
    return switch (failure.status) {
      409 => 'Ya existe una cuenta con esos datos.',
      422 => 'Revisa los datos: la contraseña o algún campo no es válido.',
      429 => 'Demasiados intentos. Espera un momento.',
      _ => failure.message,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (created) return _success(context);
    final cities = ref.watch(residenceCitiesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Brand(),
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
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Crear usuario',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 25,
                  letterSpacing: -.8,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Regístrate para reservar y seguir tus canchas en Global Sport.',
                style: TextStyle(color: Color(0xff476584)),
              ),
              const SizedBox(height: 25),
              _field(
                'Nombres',
                TextFormField(
                  controller: firstName,
                  enabled: !busy,
                  autofillHints: const [AutofillHints.givenName],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.person_outline, size: 19),
                    hintText: 'Ej. Camila',
                  ),
                  validator: _validateFirstName,
                ),
              ),
              _field(
                'Apellidos',
                TextFormField(
                  controller: lastName,
                  enabled: !busy,
                  autofillHints: const [AutofillHints.familyName],
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.person_outline, size: 19),
                    hintText: 'Ej. Ríos',
                  ),
                  validator: _validateLastName,
                ),
              ),
              _field(
                'Cédula',
                TextFormField(
                  controller: nationalId,
                  enabled: !busy,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.badge_outlined, size: 19),
                    hintText: 'Solo números',
                  ),
                  validator: _validateNationalId,
                ),
              ),
              _field(
                'Correo del usuario',
                TextFormField(
                  controller: email,
                  enabled: !busy,
                  autofillHints: const [AutofillHints.email],
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.mail_outline, size: 19),
                    hintText: 'ejemplo@correo.com',
                  ),
                  validator: _validateEmail,
                ),
              ),
              _field(
                'Fecha de nacimiento',
                TextFormField(
                  controller: birth,
                  readOnly: true,
                  enabled: !busy,
                  onTap: busy ? null : _pickBirthDate,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.cake_outlined, size: 19),
                    hintText: 'Elige tu fecha',
                  ),
                  validator: (value) => parseBirthDate(value) == null
                      ? 'Elige una fecha válida (mayor de 13 años).'
                      : null,
                ),
              ),
              _field(
                'Sexo',
                DropdownButtonFormField<String>(
                  initialValue: sex,
                  items: [
                    for (final entry in sexLabels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (value) {
                          if (value != null) setState(() => sex = value);
                        },
                  validator: (value) =>
                      value == null ? 'Selecciona una opción.' : null,
                ),
              ),
              _field(
                'Dirección de residencia',
                TextFormField(
                  controller: address,
                  enabled: !busy,
                  autofillHints: const [AutofillHints.streetAddressLine1],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.location_on_outlined, size: 19),
                    hintText: 'Calle, número, barrio',
                  ),
                  validator: _validateAddress,
                ),
              ),
              FormField<ResidenceCity>(
                validator: (_) =>
                    city == null ? 'Selecciona una ciudad de la lista.' : null,
                builder: (state) => _field(
                  'Ciudad de residencia',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy || cities.isLoading
                            ? null
                            : () => _pickCity(cities.value ?? const []),
                        icon: const Icon(
                          Icons.location_city_outlined,
                          size: 19,
                        ),
                        label: Text(
                          city == null
                              ? cities.isLoading
                                    ? 'Cargando ciudades…'
                                    : 'Elegir ciudad'
                              : '${city!.name}, ${city!.department}',
                        ),
                      ),
                      if (cities.hasError)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () =>
                                ref.invalidate(residenceCitiesProvider),
                            child: const Text('Reintentar ciudades'),
                          ),
                        ),
                      if (state.hasError)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            state.errorText!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              _field(
                'Contraseña',
                TextFormField(
                  controller: password,
                  enabled: !busy,
                  autofillHints: const [AutofillHints.newPassword],
                  obscureText: hide,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.lock_outline, size: 19),
                    hintText: 'Mínimo 12 caracteres',
                    suffixIcon: IconButton(
                      tooltip: hide
                          ? 'Mostrar contraseña'
                          : 'Ocultar contraseña',
                      onPressed: () => setState(() => hide = !hide),
                      icon: Icon(
                        hide
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 20,
                      ),
                    ),
                  ),
                  validator: _validatePassword,
                ),
              ),
              _field(
                'Confirmar contraseña',
                TextFormField(
                  controller: confirm,
                  enabled: !busy,
                  autofillHints: const [AutofillHints.newPassword],
                  obscureText: hide,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.lock_outline, size: 19),
                    hintText: 'Confirma tu contraseña',
                  ),
                  validator: _validateConfirm,
                  onFieldSubmitted: (_) => submit(),
                ),
              ),
              const Notice(
                'El nombre completo se mostrará en la plataforma. Enviaremos un correo para verificar la cuenta antes del primer ingreso.',
                error: false,
              ),
              if (error != null) Notice(error!),
              FilledButton.icon(
                onPressed: busy ? null : submit,
                icon: busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.person_add_alt),
                label: Text(busy ? 'Creando usuario…' : 'Crear usuario'),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: busy ? null : () => context.go('/login'),
                child: const Text('Ya tengo cuenta'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 7),
        child,
      ],
    ),
  );

  Widget _success(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Brand()),
    body: PageBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Revisa tu correo',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 25,
              letterSpacing: -.8,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            message ?? 'Te enviamos un enlace para verificar la cuenta.',
            style: const TextStyle(color: Color(0xff476584)),
          ),
          const SizedBox(height: 10),
          Text(
            'Cuenta: ${email.text.trim().toLowerCase()}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => context.go('/login'),
            child: const Text('Volver a iniciar sesión'),
          ),
        ],
      ),
    ),
  );
}

/// Buscador de municipios DIVIPOLA para el registro.
class CitySearchSheet extends StatelessWidget {
  const CitySearchSheet({super.key, required this.cities});
  final List<ResidenceCity> cities;

  @override
  Widget build(BuildContext context) {
    var filter = '';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .85,
          child: StatefulBuilder(
            builder: (context, update) {
              final options = cities
                  .where(
                    (city) =>
                        normalizeCity('${city.name} ${city.department}')
                            .contains(filter),
                  )
                  .toList();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        labelText: 'Ciudad o departamento',
                      ),
                      onChanged: (text) =>
                          update(() => filter = normalizeCity(text.trim())),
                    ),
                  ),
                  if (options.isEmpty)
                    const Notice('No encontramos ese municipio.', error: false),
                  Expanded(
                    child: ListView.builder(
                      itemCount: options.length,
                      itemBuilder: (_, index) {
                        final option = options[index];
                        return ListTile(
                          title: Text(option.name),
                          subtitle: Text(option.department),
                          onTap: () => Navigator.pop(context, option),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
