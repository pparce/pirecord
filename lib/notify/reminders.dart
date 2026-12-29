import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/notes.dart';
import '../data/store.dart';
import 'inbox.dart';
import 'notifications.dart';

/// Los avisos de las notas ([Obj.remind]).
///
/// - Programados en el sistema ([Notifications.canSchedule]): salen a su hora
///   aunque la app esté cerrada. Se rehacen cuando cambian las notas (también
///   las que llegan de otro dispositivo), así que cada dispositivo enlazado
///   avisa por su cuenta.
/// - Con la app abierta, además, [fired] avisa dentro de la app (y en Linux,
///   que no programa, saca la notificación en ese momento).
///
/// Lo programado en este dispositivo se apunta en `meta['reminders']` (id de la
/// nota → hora|título|texto), para cancelar o rehacer solo lo que cambia.
class ReminderService {
  ReminderService({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;

  final _fired = StreamController<Obj>.broadcast();

  /// Avisos que llegan a su hora con la app abierta.
  Stream<Obj> get fired => _fired.stream;

  /// Las alertas que ya salieron, para la campanita de arriba.
  final inbox = ReminderInbox();

  Store? _store;
  StreamSubscription<Object?>? _changes;
  StreamSubscription<InboxEntry>? _comments;
  Timer? _debounce;
  Timer? _tick;

  /// Lo próximo, del más cercano al más lejano.
  List<(Obj, DateTime)> _upcoming = const [];

  /// Hasta dónde ya se ha avisado dentro de la app.
  DateTime _checked = DateTime(0);

  void attach(Store store) {
    detach();
    _store = store;
    _checked = _now();
    inbox.attach(store, _checked);
    _comments = inbox.commented.listen((e) => unawaited(_showComment(e)));
    _changes = store.changes.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 600), _sync);
    });
    // Comprobación cada pocos segundos: un Timer largo se retrasa si el
    // ordenador se duerme; así sale en cuanto despierta.
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => check());
    _sync();
  }

  void detach() {
    _changes?.cancel();
    _changes = null;
    _comments?.cancel();
    _comments = null;
    _debounce?.cancel();
    _tick?.cancel();
    _tick = null;
    _store = null;
    _upcoming = const [];
    inbox.detach();
  }

  /// Rehace la lista y lo programado en el sistema.
  void _sync() {
    final store = _store;
    if (store == null) return;
    _upcoming = upcomingReminders(store.objects, _checked);
    unawaited(_schedule(store));
  }

  /// Avisa de lo que ha llegado a su hora desde la última vez.
  @visibleForTesting
  void check() {
    final now = _now();
    if (_store == null || _upcoming.isEmpty) {
      _checked = now;
      return;
    }
    final due = <Obj>[];
    var i = 0;
    for (; i < _upcoming.length && !_upcoming[i].$2.isAfter(now); i++) {
      due.add(_upcoming[i].$1);
    }
    _checked = now;
    if (due.isEmpty) return;
    // Los que se repiten vuelven a la lista con su próxima vez.
    _upcoming = due.any((o) => o.remindRepeat != Repeat.none)
        ? upcomingReminders(_store!.objects, now)
        : _upcoming.sublist(i);
    inbox.catchUp(now);
    for (final o in due) {
      _fired.add(o);
      if (!Notifications.canSchedule) unawaited(_showNow(o));
    }
  }

  Future<void> _showNow(Obj o) async {
    final store = _store;
    if (store == null || !await Notifications.init()) return;
    try {
      await Notifications.plugin.show(
        id: reminderNotificationId(o.id),
        title: _title(o),
        body: store.reminderBody(o),
        payload: o.id,
        notificationDetails: _details,
      );
    } catch (e) {
      debugPrint('Notifica non mostrata: $e');
    }
  }

  /// Un comentario nuevo de otra persona: «Ana ha commentato «Spesa»». Al
  /// tocarla se abre la nota en ese comentario (payload «nota#comentario»).
  Future<void> _showComment(InboxEntry e) async {
    if (!await Notifications.init()) return;
    try {
      await Notifications.plugin.show(
        id: reminderNotificationId('c:${e.comment}'),
        title: e.reply
            ? '${e.who} ha risposto in «${e.title}»'
            : '${e.who} ha commentato «${e.title}»',
        body: e.text,
        payload: '${e.id}#${e.comment}',
        notificationDetails: _commentDetails,
      );
    } catch (err) {
      debugPrint('Notifica del commento non mostrata: $err');
    }
  }

  static const _commentDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'comments',
      'Commenti',
      channelDescription: 'Quando qualcuno commenta una nota condivisa',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.social,
    ),
    iOS: DarwinNotificationDetails(presentSound: true),
  );

  static String _title(Obj o) =>
      o.title.trim().isEmpty ? Kind.label(o.kind) : o.title.trim();

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Promemoria',
      channelDescription: 'Le notifiche che metti sulle note',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    ),
    iOS: DarwinNotificationDetails(presentSound: true),
    macOS: DarwinNotificationDetails(presentSound: true),
  );

  bool _busy = false;
  bool _again = false;

  Future<void> _schedule(Store store) async {
    if (!Notifications.canSchedule) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _reconcile(store);
      } while (_again && identical(store, _store));
    } finally {
      _busy = false;
    }
  }

  Future<void> _reconcile(Store store) async {
    final before = ((store.meta['reminders'] as Map?) ?? const {})
        .cast<String, Object?>();
    final slots = reminderSlots(
      store.objects,
      _checked,
      repeating: defaultTargetPlatform != TargetPlatform.windows,
    );
    // Lo que se repite solo se apunta por su regla (no por la próxima vez):
    // así no se rehace cada vez que sale. Va en UTC, así que con el cambio de
    // hora (otro desfase) se rehace, para que siga saliendo a su hora local.
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    String describe(ReminderSlot s) {
      final o = s.obj;
      final when = s.match == null
          ? formatLocal(s.at)
          : '${s.match}:${o.remindRepeat}:${formatLocal(o.remind!)}:'
                '${o.remindDays.join(',')}:$offset';
      return '$when|${_title(o)}|${store.reminderBody(o)}';
    }

    final want = <String, String>{for (final s in slots) s.key: describe(s)};
    if (mapEquals(before, want)) return;
    if (want.isNotEmpty && before.isEmpty) {
      await Notifications.requestPermission();
    }
    if (!await Notifications.init()) return;
    final plugin = Notifications.plugin;
    final after = Map<String, Object?>.of(before);
    final now = DateTime.now();
    for (final id in before.keys) {
      if (want[id] == before[id]) continue;
      // Si ya salió, no se cancela: quitaría la notificación de la bandeja.
      final at = parseLocal('${before[id]}'.split('|').first);
      if (at != null && !at.isAfter(now)) {
        after.remove(id);
        continue;
      }
      try {
        await plugin.cancel(id: reminderNotificationId(id));
      } catch (_) {}
      after.remove(id);
    }
    final mode = await _androidMode();
    for (final s in slots) {
      final o = s.obj, at = s.at;
      if (after[s.key] == want[s.key]) continue;
      // Ya pasó mientras se preparaba: lo avisa [check] con la app abierta.
      if (!at.isAfter(now)) continue;
      try {
        await plugin.zonedSchedule(
          id: reminderNotificationId(s.key),
          title: _title(o),
          body: store.reminderBody(o),
          payload: o.id,
          scheduledDate: tz.TZDateTime.from(at, tz.UTC),
          notificationDetails: _details,
          androidScheduleMode: mode,
          matchDateTimeComponents: switch (s.match) {
            'time' => DateTimeComponents.time,
            'weekday' => DateTimeComponents.dayOfWeekAndTime,
            'monthday' => DateTimeComponents.dayOfMonthAndTime,
            'date' => DateTimeComponents.dateAndTime,
            _ => null,
          },
        );
        after[s.key] = want[s.key];
      } catch (e) {
        debugPrint('Promemoria non programmato: $e');
      }
    }
    if (!identical(store, _store)) return;
    store.meta['reminders'] = after;
    store.scheduleSave();
  }

  /// A la hora exacta si Android lo deja (permiso «Sveglie e promemoria»); si
  /// no, con algún minuto de margen.
  static Future<AndroidScheduleMode> _androidMode() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return AndroidScheduleMode.exactAllowWhileIdle;
    }
    try {
      final android = Notifications.plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (await android?.canScheduleExactNotifications() ?? false) {
        return AndroidScheduleMode.exactAllowWhileIdle;
      }
    } catch (_) {}
    return AndroidScheduleMode.inexactAllowWhileIdle;
  }

  /// Al borrar el dispositivo: que no quede nada programado.
  Future<void> cancelAll() async {
    if (!Notifications.canSchedule || !await Notifications.init()) return;
    try {
      await Notifications.plugin.cancelAllPendingNotifications();
    } catch (_) {}
  }

  void dispose() {
    detach();
    _fired.close();
    inbox.dispose();
  }
}
