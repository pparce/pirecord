import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../notify/notifications.dart';
import 'local_model.dart';

/// Notificación del sistema con el progreso de la descarga del modelo de IA, para
/// verlo sin entrar en Impostazioni (y con la app en segundo plano).
///
/// - Android: barra de progreso fija mientras descarga; al acabar, «pronta».
/// - iOS / macOS: no tienen barra en las notificaciones; un aviso al empezar y
///   otro al acabar.
/// - Resto (Windows, Linux, web): nada; el progreso está en Impostazioni.
class DownloadNotification {
  DownloadNotification(this.ai) {
    if (!_supported) return;
    ai.addListener(_onChange);
  }

  final LocalModel ai;

  static const _id = 7001;
  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);
  static bool get _android => defaultTargetPlatform == TargetPlatform.android;

  FlutterLocalNotificationsPlugin get _plugin => Notifications.plugin;

  /// El permiso se pide justo cuando empieza la primera descarga, que es cuando
  /// se entiende para qué es.
  Future<bool> _init() async {
    if (!await Notifications.init()) return false;
    await Notifications.requestPermission();
    return true;
  }

  AiStatus? _lastStatus;
  int _lastPct = -1;
  DateTime _lastShown = DateTime(0);

  /// La notificación es de esta descarga (si el modelo ya estaba, no se enseña nada).
  bool _active = false;

  void _onChange() {
    final status = ai.status;
    final changed = status != _lastStatus;
    _lastStatus = status;
    switch (status) {
      case AiStatus.downloading:
        _active = true;
        final pct = ((ai.fraction ?? 0) * 100).floor();
        final now = DateTime.now();
        // Sin saturar: un aviso por punto y como mucho dos por segundo.
        if (changed ||
            (pct != _lastPct &&
                now.difference(_lastShown) >
                    const Duration(milliseconds: 500))) {
          _lastPct = pct;
          _lastShown = now;
          unawaited(_progress(pct, firstTime: changed));
        }
      case AiStatus.loading when changed && _active:
        unawaited(_progress(100, firstTime: false, preparing: true));
      case AiStatus.ready when changed && _active:
        _active = false;
        unawaited(
          _done(
            'IA locale pronta',
            'Ora i comandi a voce capiscono anche le frasi libere.',
          ),
        );
      case AiStatus.error when changed && _active:
        _active = false;
        unawaited(
          _done(
            'Download del modello interrotto',
            'Riprova da Impostazioni › Intelligenza locale.',
          ),
        );
      case AiStatus.off when changed:
        _active = false;
        unawaited(_cancel());
      default:
        break;
    }
  }

  String _mb(int b) => '${(b / 1e6).round()} MB';

  Future<void> _progress(
    int pct, {
    required bool firstTime,
    bool preparing = false,
  }) async {
    if (!await _init()) return;
    final total = ai.totalBytes;
    final body = preparing
        ? 'Download completato, preparazione…'
        : '${_mb(ai.receivedBytes)}${total == null ? '' : ' di ${_mb(total)}'}';
    if (_android) {
      await _plugin.show(
        id: _id,
        title: 'Download del modello IA · $pct %',
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'ai_download',
            'Download IA locale',
            channelDescription: 'Progresso del download del modello di IA',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            showProgress: true,
            maxProgress: 100,
            progress: pct,
            indeterminate: preparing || ai.fraction == null,
          ),
        ),
      );
    } else if (firstTime && !preparing) {
      // iOS / macOS: solo al empezar.
      await _plugin.show(
        id: _id,
        title: 'Download del modello IA avviato',
        body: '${ai.model.label}. Tieni l\'app aperta finché non finisce.',
      );
    }
  }

  Future<void> _done(String title, String body) async {
    if (!await _init()) return;
    await _plugin.show(
      id: _id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'ai_status',
          'IA locale',
          channelDescription: 'Quando il modello di IA è pronto o non riesce',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
    );
  }

  Future<void> _cancel() async {
    if (!_active && _lastPct < 0) return;
    if (!await Notifications.init()) return;
    await _plugin.cancel(id: _id);
  }

  void dispose() => ai.removeListener(_onChange);
}
