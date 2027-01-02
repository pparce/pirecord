import 'package:flutter/material.dart';

import '../app_state.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'note_lock.dart';
import 'theme.dart';

class _LockFrame extends StatelessWidget {
  const _LockFrame({
    required this.title,
    required this.subtitle,
    required this.children,
  });
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Ico(Ic.lockOutline, color: C.muted, size: 28),
                const SizedBox(height: 20),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 14, color: C.muted, height: 1.45),
                ),
                const SizedBox(height: 28),
                ...children,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class PasswordField extends StatelessWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.hint,
    this.onSubmitted,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Container(
    height: 48,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    alignment: Alignment.centerLeft,
    decoration: BoxDecoration(
      color: C.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: C.border),
    ),
    child: TextField(
      controller: controller,
      obscureText: true,
      autofocus: autofocus,
      enableSuggestions: false,
      autocorrect: false,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(hintText: hint),
      onSubmitted: onSubmitted,
    ),
  );
}

/// Primer arranque en escritorio / web: la contraseña protege el almacén local y se
/// pedirá cada vez que se abra la app.
class SetupPasswordScreen extends StatefulWidget {
  const SetupPasswordScreen({super.key});

  @override
  State<SetupPasswordScreen> createState() => _SetupPasswordScreenState();
}

class _SetupPasswordScreenState extends State<SetupPasswordScreen> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _go() {
    if (_a.text.length < 8) {
      setState(() => _error = 'Almeno 8 caratteri.');
      return;
    }
    if (_a.text != _b.text) {
      setState(() => _error = 'Le due password non coincidono.');
      return;
    }
    context.app.createPassword(_a.text);
  }

  @override
  Widget build(BuildContext context) =>
      AppState.canUseDeviceKey ? _withPhone(context) : _passwordOnly(context);

  /// Escritorio: lo normal es que las notas ya estén en el móvil; la contraseña
  /// queda como alternativa para usar solo este equipo.
  Widget _withPhone(BuildContext context) => _LockFrame(
    title: 'Benvenuto su Pirecord',
    subtitle:
        'Se usi già Pirecord sul telefono, collega questo '
        '${AppState.defaultDeviceName.toLowerCase()}: inquadri un codice con il telefono e le '
        'note arrivano da lì. Niente password: la chiave resta nel portachiavi del sistema.',
    children: [
      WideButton(
        'Ho già Pirecord sul telefono',
        onTap: () => context.app.startLinkedToPhone(),
      ),
      const SizedBox(height: 28),
      Text(
        'Oppure usalo solo qui, protetto da una password:',
        style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
      ),
      const SizedBox(height: 10),
      ..._passwordFields(primary: false),
    ],
  );

  Widget _passwordOnly(BuildContext context) => _LockFrame(
    title: 'Crea una password',
    subtitle:
        'Le note di questo ${AppState.defaultDeviceName.toLowerCase()} sono cifrate con questa '
        'password e te la chiederemo ogni volta che apri l\'app. Non si può recuperare: se la '
        'perdi, ricollega il dispositivo al telefono per riavere i dati.',
    children: _passwordFields(primary: true),
  );

  List<Widget> _passwordFields({required bool primary}) => [
    PasswordField(controller: _a, hint: 'Password', autofocus: primary),
    const SizedBox(height: 10),
    PasswordField(
      controller: _b,
      hint: 'Ripeti la password',
      onSubmitted: (_) => _go(),
    ),
    if (_error != null) ...[
      const SizedBox(height: 10),
      Text(_error!, style: TextStyle(color: C.danger, fontSize: 13)),
    ],
    const SizedBox(height: 20),
    WideButton(
      primary ? 'Continua' : 'Crea password',
      primary: primary,
      onTap: _go,
    ),
  ];
}

class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key});

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _pw = TextEditingController();

  @override
  void initState() {
    super.initState();
    // App bloqueada: lo protegido que se había destapado, otra vez tapado.
    NoteLock.relock();
  }

  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await context.app.unlockWithPassword(_pw.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = 'Password errata.';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (context.app.deviceLock) {
      return _LockFrame(
        title: 'Note bloccate',
        subtitle: AppState.isHub
            ? 'Sblocca con impronta, volto o PIN del telefono.'
            : 'Sblocca con impronta o password di questo computer.',
        children: [
          WideButton('Sblocca', onTap: () => context.app.unlockWithDevice()),
          // Contraseña olvidada: la única salida es volver a enlazarlo.
          if (!AppState.isHub) ...[
            const SizedBox(height: 10),
            const _ResetButton(),
          ],
        ],
      );
    }
    return _LockFrame(
      title: 'Bentornato',
      subtitle: 'Inserisci la password di questo dispositivo.',
      children: [
        PasswordField(
          controller: _pw,
          hint: 'Password',
          autofocus: true,
          onSubmitted: (_) => _go(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: C.danger, fontSize: 13)),
        ],
        const SizedBox(height: 20),
        WideButton(
          _busy ? 'Un momento…' : 'Sblocca',
          onTap: _busy ? null : _go,
        ),
      ],
    );
  }
}

class ErrorScreen extends StatelessWidget {
  const ErrorScreen({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => _LockFrame(
    title: 'Qualcosa non va',
    subtitle: message,
    children: [
      WideButton('Riprova', onTap: () => context.app.boot()),
      const SizedBox(height: 10),
      const _ResetButton(),
    ],
  );
}

/// Borrar lo de este dispositivo y empezar de cero (volver a enlazarlo).
class _ResetButton extends StatelessWidget {
  const _ResetButton();

  @override
  Widget build(BuildContext context) => WideButton(
    'Azzera questo dispositivo',
    primary: false,
    onTap: () async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Azzerare?'),
          content: const Text(
            'Si cancellano le note salvate su questo dispositivo. Quelle già '
            'sincronizzate con il telefono restano lì.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annulla'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Azzera', style: TextStyle(color: C.danger)),
            ),
          ],
        ),
      );
      if (ok == true && context.mounted) await context.app.wipe();
    },
  );
}
