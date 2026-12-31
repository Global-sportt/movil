import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import 'header.dart';
import 'login_identifier.dart';
import 'session_repository.dart';
import 'session_view_model.dart';

/// Acceso a Global Sport.
///
/// El campo de identificador acepta correo (contraseña) o celular, que ingresa
/// con un código de un solo uso enviado por WhatsApp.
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.recover = false});
  final bool recover;
  @override
  ConsumerState<LoginPage> createState() => _LoginState();
}

class _LoginState extends ConsumerState<LoginPage> {
  final form = GlobalKey<FormState>();
  final identifier = TextEditingController();
  final password = TextEditingController();
  final code = TextEditingController();
  bool busy = false, hide = true, sent = false, codeSent = false;
  String? error;
  String? notice;

  @override
  void initState() {
    super.initState();
    identifier.addListener(_onIdentifierChanged);
  }

  @override
  void dispose() {
    identifier.removeListener(_onIdentifierChanged);
    identifier.dispose();
    password.dispose();
    code.dispose();
    super.dispose();
  }

  LoginIdentifierKind? get kind => loginIdentifierKind(identifier.text);
  bool get whatsapp => !widget.recover && usesWhatsAppCode(kind);

  void _onIdentifierChanged() {
    // Cambiar a correo (o corregir el número) descarta el código en curso.
    if (!whatsapp && (codeSent || code.text.isNotEmpty)) {
      code.clear();
      codeSent = false;
      notice = null;
    }
    setState(() {});
  }

  String? _validateIdentifier(String? value) {
    final input = value ?? '';
    if (input.trim().isEmpty) {
      return widget.recover
          ? 'Ingresa tu correo.'
          : 'Ingresa tu correo o tu celular.';
    }
    if (loginIdentifierKind(input) != null) return null;
    return widget.recover
        ? 'Ingresa un correo válido.'
        : 'Ingresa un correo válido o un celular de 10 dígitos que empiece por 3.';
  }

  String _failureMessage(Failure failure, {required bool code}) {
    if (failure.kind != Problem.http) return failure.message;
    return switch (failure.status) {
      400 || 401 || 422 =>
        code
            ? 'Código incorrecto o vencido.'
            : 'Correo o contraseña incorrectos.',
      403 =>
        code
            ? 'Tu cuenta no puede ingresar con código.'
            : 'Verifica tu correo y el estado de tu cuenta.',
      404 || 501 => 'El acceso con código por WhatsApp aún no está disponible.',
      429 => 'Demasiados intentos. Espera un momento.',
      502 || 503 => 'No pudimos enviar el código por WhatsApp. Intenta de nuevo en unos minutos.',
      _ => failure.message,
    };
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      notice = null;
      sent = false;
    });
    try {
      if (widget.recover) {
        await ref.read(repositoryProvider).forgot(identifier.text);
        if (mounted) setState(() => sent = true);
      } else {
        await ref
            .read(sessionProvider.notifier)
            .login(normalizeLoginIdentifier(identifier.text), password.text);
      }
    } on Failure catch (e) {
      if (mounted) setState(() => error = _failureMessage(e, code: false));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> sendCode() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final message = await ref
          .read(sessionProvider.notifier)
          .requestWhatsAppCode(normalizeLoginIdentifier(identifier.text));
      if (mounted) {
        setState(() {
          codeSent = true;
          notice = message;
        });
      }
    } on Failure catch (e) {
      if (mounted) setState(() => error = _failureMessage(e, code: true));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verifyCode() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .loginWithWhatsAppCode(
            normalizeLoginIdentifier(identifier.text),
            code.text,
          );
    } on Failure catch (e) {
      if (mounted) setState(() => error = _failureMessage(e, code: true));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recover = widget.recover;
    final withWhatsApp = whatsapp;
    return Scaffold(
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SportHeader(),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: form,
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              recover ? 'Recupera tu cuenta' : 'Iniciar sesión',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 25,
                                letterSpacing: -.8,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              recover
                                  ? 'Te enviaremos un enlace para restablecer tu contraseña.'
                                  : 'Ingresa con tu correo o tu celular.',
                              style: const TextStyle(color: Color(0xff476584)),
                            ),
                            const SizedBox(height: 25),
                            Text(
                              recover
                                  ? 'Correo electrónico'
                                  : 'Correo o celular',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 7),
                            TextFormField(
                              controller: identifier,
                              enabled: !busy,
                              autofillHints: recover
                                  ? const [AutofillHints.email]
                                  : const [AutofillHints.username],
                              keyboardType: recover
                                  ? TextInputType.emailAddress
                                  : TextInputType.text,
                              autocorrect: false,
                              textInputAction: withWhatsApp || recover
                                  ? TextInputAction.done
                                  : TextInputAction.next,
                              decoration: InputDecoration(
                                prefixIcon: Icon(
                                  withWhatsApp
                                      ? Icons.badge_outlined
                                      : Icons.mail_outline,
                                  size: 19,
                                ),
                                hintText: recover
                                    ? 'tu@correo.com'
                                    : 'Correo o celular',
                              ),
                              validator: _validateIdentifier,
                              onFieldSubmitted: withWhatsApp
                                  ? (_) => sendCode()
                                  : recover
                                  ? (_) => submit()
                                  : null,
                            ),
                            if (withWhatsApp) ...[
                              if (!codeSent) ...[
                                const SizedBox(height: 16),
                                const Text(
                                  'Te enviaremos un código de 6 dígitos por WhatsApp para ingresar.',
                                  style: TextStyle(color: Color(0xff476584)),
                                ),
                                const SizedBox(height: 18),
                                FilledButton.icon(
                                  onPressed: busy ? null : sendCode,
                                  iconAlignment: IconAlignment.end,
                                  icon: busy
                                      ? const _Spinner()
                                      : const Icon(Icons.chat_outlined),
                                  label: Text(
                                    busy
                                        ? 'Enviando…'
                                        : 'Enviar código por WhatsApp',
                                  ),
                                ),
                              ] else ...[
                                const SizedBox(height: 18),
                                const Text(
                                  'Código de WhatsApp',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 7),
                                TextFormField(
                                  controller: code,
                                  enabled: !busy,
                                  autofillHints: const [
                                    AutofillHints.oneTimeCode,
                                  ],
                                  keyboardType: TextInputType.number,
                                  maxLength: 6,
                                  decoration: const InputDecoration(
                                    prefixIcon: Icon(
                                      Icons.lock_outline,
                                      size: 19,
                                    ),
                                    hintText: '••••••',
                                    counterText: '',
                                  ),
                                  validator: (value) =>
                                      RegExp(r'^\d{6}$')
                                          .hasMatch(value?.trim() ?? '')
                                      ? null
                                      : 'Ingresa el código de 6 dígitos.',
                                  onFieldSubmitted: (_) => verifyCode(),
                                ),
                                const SizedBox(height: 6),
                                FilledButton.icon(
                                  onPressed: busy ? null : verifyCode,
                                  iconAlignment: IconAlignment.end,
                                  icon: busy
                                      ? const _Spinner()
                                      : const Icon(Icons.arrow_forward),
                                  label: Text(
                                    busy
                                        ? 'Ingresando…'
                                        : 'Ingresar con código',
                                  ),
                                ),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  children: [
                                    TextButton(
                                      onPressed: busy ? null : sendCode,
                                      child: const Text('Reenviar código'),
                                    ),
                                    TextButton(
                                      onPressed: busy
                                          ? null
                                          : () => setState(() {
                                              codeSent = false;
                                              code.clear();
                                              notice = null;
                                              error = null;
                                            }),
                                      child: const Text('Cambiar número'),
                                    ),
                                  ],
                                ),
                              ],
                            ] else if (!recover) ...[
                              const SizedBox(height: 18),
                              const Text(
                                'Contraseña',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 7),
                              TextFormField(
                                controller: password,
                                enabled: !busy,
                                autofillHints: const [AutofillHints.password],
                                obscureText: hide,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: InputDecoration(
                                  prefixIcon: const Icon(
                                    Icons.lock_outline,
                                    size: 19,
                                  ),
                                  hintText: '••••••••',
                                  suffixIcon: IconButton(
                                    tooltip: hide
                                        ? 'Mostrar contraseña'
                                        : 'Ocultar contraseña',
                                    onPressed: () =>
                                        setState(() => hide = !hide),
                                    icon: Icon(
                                      hide
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      size: 20,
                                    ),
                                  ),
                                ),
                                validator: (value) =>
                                    value == null || value.isEmpty
                                    ? 'Ingresa tu contraseña.'
                                    : null,
                                onFieldSubmitted: (_) => submit(),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => context.push('/recuperar'),
                                  child: const Text('Olvidé mi contraseña'),
                                ),
                              ),
                            ] else
                              const SizedBox(height: 20),
                            if (error != null) Notice(error!),
                            if (sent)
                              const Notice(
                                'Si el correo está registrado, recibirás las instrucciones.',
                                error: false,
                              ),
                            if (notice != null) Notice(notice!, error: false),
                            if (!withWhatsApp)
                              FilledButton.icon(
                                onPressed: busy ? null : submit,
                                iconAlignment: IconAlignment.end,
                                icon: busy
                                    ? const _Spinner()
                                    : const Icon(Icons.arrow_forward),
                                label: Text(
                                  busy
                                      ? 'Enviando…'
                                      : recover
                                      ? 'Enviar enlace'
                                      : 'Iniciar sesión',
                                ),
                              ),
                            if (recover)
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => context.go('/login'),
                                child: const Text('Volver al inicio de sesión'),
                              )
                            else
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Text('¿No tienes cuenta?'),
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => context.push('/registro'),
                                    child: const Text('Crear usuario'),
                                  ),
                                ],
                              ),
                            TextButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => context.push('/conexion'),
                              icon: const Icon(Icons.wifi, size: 16),
                              label: const Text('Comprobar conexión'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();
  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}
