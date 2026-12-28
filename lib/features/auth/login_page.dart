import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import 'header.dart';
import 'session_repository.dart';
import 'session_view_model.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.recover = false});
  final bool recover;
  @override
  ConsumerState<LoginPage> createState() => _LoginState();
}

class _LoginState extends ConsumerState<LoginPage> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  bool busy = false, hide = true, sent = false;
  String? error;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      sent = false;
    });
    try {
      if (widget.recover) {
        await ref.read(repositoryProvider).forgot(email.text);
        if (mounted) setState(() => sent = true);
      } else {
        await ref
            .read(sessionProvider.notifier)
            .login(email.text, password.text);
      }
    } on Failure catch (e) {
      if (mounted) {
        setState(
          () => error = switch (e.status) {
            401 => 'Correo o contraseña incorrectos.',
            403 => 'Verifica tu correo y el estado de tu cuenta.',
            _ => e.message,
          },
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recover = widget.recover;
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
                                  : 'Ingresa con tu cuenta de Global Sport.',
                              style: const TextStyle(color: Color(0xff476584)),
                            ),
                            const SizedBox(height: 25),
                            const Text(
                              'Correo electrónico',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 7),
                            TextFormField(
                              controller: email,
                              enabled: !busy,
                              autofillHints: const [AutofillHints.email],
                              keyboardType: TextInputType.emailAddress,
                              autocorrect: false,
                              textInputAction: recover
                                  ? TextInputAction.done
                                  : TextInputAction.next,
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.mail_outline, size: 19),
                                hintText: 'tu@correo.com',
                              ),
                              validator: (value) {
                                final input = value?.trim() ?? '';
                                return input.length <= 254 &&
                                        RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                            .hasMatch(input)
                                    ? null
                                    : 'Ingresa un correo válido.';
                              },
                              onFieldSubmitted: recover
                                  ? (_) => submit()
                                  : null,
                            ),
                            if (!recover) ...[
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
                            FilledButton.icon(
                              onPressed: busy ? null : submit,
                              iconAlignment: IconAlignment.end,
                              icon: busy
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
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
                                onPressed: () => context.go('/login'),
                                child: const Text('Volver al inicio de sesión'),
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
