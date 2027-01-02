import 'package:flutter/material.dart';

import '../security/device_auth.dart';
import 'lock_screens.dart' show PasswordField;
import 'theme.dart';

/// La contraseña de desbloqueo de un ordenador sin huella ni nada parecido (Linux):
/// hace el papel de Touch ID. Se crea aquí y la pide [DeviceAuth.authenticate].
abstract final class UnlockPassword {
  /// El de la app: [DeviceAuth] no tiene contexto.
  static final navigator = GlobalKey<NavigatorState>();

  static void install() => DeviceAuth.askPassword = _ask;

  static Future<bool> _ask(String reason) async {
    // Al arrancar puede pedirse antes de pintar la primera pantalla.
    for (var i = 0; navigator.currentContext == null && i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final context = navigator.currentContext;
    if (context == null || !context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (_) => _PasswordDialog(
            title: reason,
            text: 'Password di sblocco di questo computer.',
            fields: const ['Password'],
            action: 'Sblocca',
            onSubmit: (v) async =>
                await DeviceAuth.checkPassword(v.single)
                ? null
                : 'Password errata.',
          ),
        ) ??
        false;
  }

  /// Crear la contraseña, o cambiarla (entonces pide antes la de ahora).
  static Future<bool> create(BuildContext context, {String? why}) async {
    final change = await DeviceAuth.hasPassword();
    if (!context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (_) => _PasswordDialog(
            title: change
                ? 'Cambia la password di sblocco'
                : 'Crea una password di sblocco',
            text:
                why ??
                'Questo computer non ha impronta: la password apre le note '
                    'protette e l\'app. Vale solo qui. Se la dimentichi, '
                    'dovrai azzerare e ricollegare questo computer.',
            fields: [
              if (change) 'Password attuale',
              'Nuova password',
              'Ripeti la password',
            ],
            action: 'Salva',
            onSubmit: (v) async {
              final next = v[v.length - 2];
              if (next.length < 6) return 'Almeno 6 caratteri.';
              if (next != v.last) return 'Le due password non coincidono.';
              if (change && !await DeviceAuth.checkPassword(v.first)) {
                return 'La password attuale non è corretta.';
              }
              await DeviceAuth.setPassword(next);
              return null;
            },
          ),
        ) ??
        false;
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.title,
    required this.text,
    required this.fields,
    required this.action,
    required this.onSubmit,
  });
  final String title;
  final String text;
  final List<String> fields;
  final String action;

  /// El error, o `null` si ha ido bien (y se cierra).
  final Future<String?> Function(List<String> values) onSubmit;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  late final _values = [for (final _ in widget.fields) TextEditingController()];
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await widget.onSubmit([for (final c in _values) c.text]);
    } catch (e) {
      error = 'Non riuscito: $e';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: C.surface2,
    title: Text(widget.title, style: const TextStyle(fontSize: 17)),
    content: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.text,
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
            for (final (i, hint) in widget.fields.indexed) ...[
              const SizedBox(height: 10),
              PasswordField(
                controller: _values[i],
                hint: hint,
                autofocus: i == 0,
                onSubmitted: i == widget.fields.length - 1
                    ? (_) => _go()
                    : null,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: C.danger, fontSize: 13)),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context, false),
        child: const Text('Annulla'),
      ),
      FilledButton(
        onPressed: _busy ? null : _go,
        child: Text(_busy ? 'Un momento…' : widget.action),
      ),
    ],
  );
}
