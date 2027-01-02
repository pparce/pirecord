import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../data/ghosts.dart';
import '../data/store.dart';
import '../data/notes.dart' show reminderNotificationId;
import 'notifications.dart';

/// La notificación de una nota fantasma que llega de otro dispositivo. Se quita sola
/// cuando la nota desaparece (copiada aquí o en otro).
///
/// No enseña el contenido: se usa para pasar contraseñas, y se vería con la pantalla
/// bloqueada.
class GhostAlerts {
  GhostAlerts({
    Future<void> Function(Ghost ghost)? show,
    Future<void> Function(String id)? cancel,
  }) : _show = show ?? _systemShow,
       _cancel = cancel ?? _systemCancel;

  /// El principio del payload de la notificación.
  static const payload = 'ghost:';

  final Future<void> Function(Ghost ghost) _show;
  final Future<void> Function(String id) _cancel;
  StreamSubscription<Change>? _sub;
  final _seen = <String>{};

  void attach(Store store) {
    detach();
    _seen.addAll(store.ghosts.map((g) => g.id));
    _sub = store.changes.listen((c) {
      if (c.rec.type != 'ghost') return;
      final id = c.rec.id;
      if (c.rec.deleted) {
        unawaited(_cancel(id));
      } else if (c.origin != null &&
          c.rec['from'] != store.nodeId &&
          _seen.add(id)) {
        unawaited(_show(Ghost(c.rec)));
      }
    });
  }

  void detach() {
    _sub?.cancel();
    _sub = null;
    _seen.clear();
  }

  static int _id(String id) => reminderNotificationId('g:$id');

  static Future<void> _systemShow(Ghost g) async {
    if (!await Notifications.init()) return;
    await Notifications.requestPermission();
    try {
      await Notifications.plugin.show(
        id: _id(g.id),
        title: g.device.isEmpty ? 'Nota fantasma' : 'Da «${g.device}»',
        body: switch (g.what) {
          'image' => 'Un\'immagine da salvare',
          'file' => 'Un file da salvare',
          _ => 'Un testo da copiare',
        },
        payload: '$payload${g.id}',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'ghosts',
            'Note fantasma',
            channelDescription:
                'Testi, immagini e file mandati da un altro tuo dispositivo',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(presentSound: true),
          macOS: DarwinNotificationDetails(presentSound: true),
        ),
      );
    } catch (e) {
      debugPrint('Notifica della nota fantasma: $e');
    }
  }

  static Future<void> _systemCancel(String id) async {
    if (!await Notifications.init()) return;
    try {
      await Notifications.plugin.cancel(id: _id(id));
    } catch (_) {}
  }
}
