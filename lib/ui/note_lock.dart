import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../data/notes.dart';
import '../data/store.dart';
import '../security/device_auth.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'shell.dart' show askText;
import 'theme.dart';
import 'unlock_password.dart';

/// Notas protegidas: se abren solo con la huella, la cara o el PIN del sistema
/// (o la contraseña de este dispositivo, si la app tiene una). Lo está una nota
/// protegida ella misma, por una de sus categorías o por un widget protegido que
/// la muestra.
///
/// Lo desbloqueado vale «por el momento»: mientras la app siga abierta; si pasa
/// más de un minuto en segundo plano, o se bloquea, vuelve a pedirse.
abstract final class NoteLock {
  /// Lo desbloqueado en esta sesión: `obj:<id>`, `cat:<id>`, `widget:<id>` o
  /// `folder:<id>`.
  static final session = ValueNotifier<Set<String>>(const {});

  static _Lifecycle? _lifecycle;

  /// Empieza a vigilar si la app deja de verse (para volver a tapar). Se llama
  /// sola; sin la app en marcha (pruebas sin interfaz) no hace nada.
  static void _watch() {
    if (_lifecycle != null) return;
    try {
      _lifecycle = _Lifecycle()..start();
    } on Object {
      // Sin WidgetsBinding todavía.
    }
  }

  static void _unlocked(Iterable<String> keys) {
    _watch();
    session.value = {...session.value, ...keys};
  }

  /// Volver a bloquear todo lo desbloqueado.
  static void relock() => session.value = const {};

  /// Si [o] está protegida pero ahora se ve (desbloqueada): se puede volver a
  /// bloquear ya.
  static bool isOpen(Store store, Obj o) =>
      store.lockReasons(o).isNotEmpty && !hidden(store, o);

  /// «Blocca ora»: vuelve a tapar [o] (y lo que la protege) sin esperar.
  static void lockNow(Store store, Iterable<Obj> objs) {
    final keys = <String>{
      for (final o in objs) ...['obj:${o.id}', ...store.lockReasons(o)],
    };
    session.value = {...session.value}..removeAll(keys);
  }

  /// «Blocca ora» de una categoría entera.
  static void lockCategoryNow(String id) =>
      session.value = {...session.value}..remove('cat:$id');

  /// Proteger varias a la vez, o quitarles la protección si ya lo están todas
  /// (pidiendo la huella una sola vez).
  static Future<void> toggleMany(BuildContext context, List<Obj> objs) async {
    if (objs.isEmpty) return;
    if (objs.length == 1) return toggle(context, objs.single);
    final store = context.store;
    final m = ScaffoldMessenger.of(context);
    if (objs.every((o) => o.locked)) {
      if (!await ask(context, '${objs.length} note')) return;
      for (final o in objs) {
        store.updateObj(o.id, {'locked': false});
      }
      _say(m, '${objs.length} note non più protette.');
      return;
    }
    if (!await _canLockOrSay(context)) return;
    for (final o in objs) {
      store.updateObj(o.id, {'locked': true});
    }
    lockNow(store, objs);
    _say(m, '${objs.length} note protette.');
  }

  /// Si [o] sale tapada: protegida y sin desbloquear (ni ella ni todo lo que
  /// la protege).
  static bool hidden(Store store, Obj o) {
    _watch();
    final reasons = store.lockReasons(o);
    if (reasons.isEmpty) return false;
    final open = session.value;
    return !open.contains('obj:${o.id}') && !reasons.every(open.contains);
  }

  /// Si este dispositivo tiene con qué proteger algo.
  static Future<bool> canLock(BuildContext context) async {
    final password = !context.app.deviceLock;
    return password || await DeviceAuth.available();
  }

  /// Pide la huella o la contraseña. `true` si se ha dado bien (o si aquí no hay
  /// con qué pedir nada).
  static Future<bool> ask(BuildContext context, String what) async {
    final app = context.app;
    if (await DeviceAuth.available()) {
      if (await DeviceAuth.authenticate('Sblocca $what')) return true;
      // Sin huella (cancelada o fallida): la contraseña, si la hay.
      if (app.deviceLock || !context.mounted) return false;
    } else if (app.deviceLock) {
      // Un ordenador sin huella (Linux): se crea ahora su contraseña, y hasta
      // entonces lo protegido no se abre.
      if (await DeviceAuth.needsPassword()) {
        return context.mounted &&
            await UnlockPassword.create(
              context,
              why:
                  'Le note protette chiedono un\'impronta, e questo computer '
                  'non ce l\'ha: crea una password per aprirle. Vale solo qui.',
            );
      }
      // Un móvil sin bloqueo de pantalla: no hay con qué pedir nada.
      return true;
    }
    if (!context.mounted) return false;
    final pw = await askText(
      context,
      title: 'Protetto',
      hint: 'Password di questo dispositivo',
      obscure: true,
    );
    if (pw == null || pw.isEmpty) return false;
    final ok = await app.checkPassword(pw);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Password errata.')));
    }
    return ok;
  }

  /// Antes de abrir [o]: si está tapada, la huella. Abrir un widget protegido
  /// destapa también sus notas.
  static Future<bool> unlock(BuildContext context, Obj o) async {
    final store = context.store;
    if (!hidden(store, o)) return true;
    final title = o.title.isEmpty ? 'la nota' : '«${o.title}»';
    if (!await ask(context, title)) return false;
    _unlocked([
      'obj:${o.id}',
      if (o.kind == Kind.widget && o.locked) 'widget:${o.id}',
      if (o.kind == Kind.cartella && o.locked) 'folder:${o.id}',
    ]);
    return true;
  }

  /// Desbloquear una categoría entera (al elegirla en Home).
  static Future<bool> unlockCategory(BuildContext context, String id) async {
    final store = context.store;
    if (!store.categoryLocked(id) || session.value.contains('cat:$id')) {
      return true;
    }
    if (!await ask(context, '«${store.categoryName(id)}»')) return false;
    _unlocked(['cat:$id']);
    return true;
  }

  static void _say(ScaffoldMessengerState m, String text) =>
      m.showSnackBar(SnackBar(content: Text(text)));

  static Future<bool> _canLockOrSay(BuildContext context) async {
    final m = ScaffoldMessenger.of(context);
    if (await canLock(context)) return true;
    if (await DeviceAuth.needsPassword()) {
      return context.mounted && await UnlockPassword.create(context);
    }
    _say(
      m,
      'Per proteggere serve un blocco sul dispositivo '
      '(impronta, volto o PIN) o una password.',
    );
    return false;
  }

  /// Proteger una nota o un widget, o quitarle la protección (esto último, solo
  /// tras desbloquear).
  static Future<void> toggle(BuildContext context, Obj o) async {
    final store = context.store;
    final m = ScaffoldMessenger.of(context);
    final widget = o.kind == Kind.widget;
    if (o.locked) {
      final what = o.title.isEmpty ? 'la nota' : '«${o.title}»';
      if (!await ask(context, what)) return;
      store.updateObj(o.id, {'locked': false});
      _say(
        m,
        o.kind == Kind.cartella
            ? 'La cartella non è più protetta.'
            : widget
            ? 'Il widget non è più protetto.'
            : 'La nota non è più protetta.',
      );
      return;
    }
    if (!await _canLockOrSay(context)) return;
    store.updateObj(o.id, {'locked': true});
    session.value = {...session.value}
      ..remove('obj:${o.id}')
      ..remove('widget:${o.id}')
      ..remove('folder:${o.id}');
    _say(
      m,
      o.kind == Kind.cartella
          ? 'Cartella protetta: lei e le sue note si aprono con impronta o password.'
          : widget
          ? 'Widget protetto: lui e le note che mostra si aprono con impronta o password.'
          : 'Nota protetta: si apre con impronta o password.',
    );
  }

  /// Proteger una categoría (todas sus notas) o quitarle la protección.
  static Future<void> toggleCategory(BuildContext context, String id) async {
    final store = context.store;
    final m = ScaffoldMessenger.of(context);
    final name = store.categoryName(id);
    if (store.categoryLocked(id)) {
      if (!await ask(context, '«$name»')) return;
      store.setCategoryLocked(id, false);
      _say(m, '«$name» non è più protetta.');
      return;
    }
    if (!await _canLockOrSay(context)) return;
    store.setCategoryLocked(id, true);
    session.value = {...session.value}..remove('cat:$id');
    _say(m, '«$name» protetta: le sue note si aprono con impronta o password.');
  }
}

/// Lo desbloqueado se olvida en cuanto la app deja de verse (se cierra, se
/// sale con atrás o se pasa a otra app): al volver, todo tapado otra vez.
class _Lifecycle with WidgetsBindingObserver {
  void start() => WidgetsBinding.instance.addObserver(this);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      NoteLock.relock();
    }
  }
}

/// Lo que se ve en lugar de una nota o carpeta protegida que se volvió a
/// bloquear con ella abierta.
class LockedCover extends StatelessWidget {
  const LockedCover({
    super.key,
    required this.title,
    required this.onUnlock,
    this.onClose,
  });
  final String title;
  final VoidCallback onUnlock;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Stack(
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: C.surface3,
                    shape: BoxShape.circle,
                    border: Border.all(color: C.borderStrong),
                  ),
                  child: Center(
                    child: Ico(Ic.lockOutline, size: 26, color: C.text),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Protetto. Sblocca con impronta, volto, PIN o password.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: C.muted),
                ),
                const SizedBox(height: 20),
                WideButton('Sblocca', onTap: onUnlock),
              ],
            ),
          ),
        ),
        if (onClose case final close?)
          Positioned(
            top: 16,
            left: 16,
            child: RoundButton(icon: Ic.close, tooltip: 'Chiudi', onTap: close),
          ),
      ],
    ),
  );
}

/// Tarjeta de una nota protegida: el título y, debajo, el contenido difuminado
/// con un candado encima.
class LockedCard extends StatelessWidget {
  const LockedCard({
    super.key,
    required this.obj,
    required this.preview,
    required this.onOpen,
  });
  final Obj obj;

  /// Lo que se vería sin protección (se pinta difuminado, sin poder tocarlo).
  final Widget preview;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Panel(
    onTap: onOpen,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Eyebrow(Kind.label(obj.kind)),
            const SizedBox(width: 6),
            Tooltip(
              message: 'Nota protetta',
              child: Ico(Ic.lockOutline, size: 13, color: C.accent),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          obj.title.isEmpty ? 'Senza titolo' : obj.title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 64,
                  maxHeight: 110,
                ),
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          maxHeight: double.infinity,
                          child: preview,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                key: const ValueKey('locked-eye'),
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: C.surface3.withValues(alpha: 0.9),
                  shape: BoxShape.circle,
                  border: Border.all(color: C.borderStrong),
                ),
                child: Center(
                  child: Ico(Ic.lockOutline, size: 18, color: C.text),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
