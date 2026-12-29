import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Las notificaciones del sistema, compartidas por toda la app (el plugin es uno
/// solo: inicializarlo dos veces pisaría la respuesta al tocarlas).
///
/// - Android, iOS, macOS y Windows: se muestran y se programan (salen a su hora
///   aunque la app esté cerrada).
/// - Linux: solo se muestran; los avisos salen mientras la app está abierta.
/// - Web: nada del sistema; los avisos salen dentro de la app.
abstract final class Notifications {
  static final plugin = FlutterLocalNotificationsPlugin();

  /// El id de la nota de la notificación que se ha tocado (para abrirla).
  static final tapped = ValueNotifier<String?>(null);

  static TargetPlatform get _p => defaultTargetPlatform;

  static bool get supported =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      }.contains(_p);

  /// Si el sistema las saca a su hora con la app cerrada.
  static bool get canSchedule => supported && _p != TargetPlatform.linux;

  static Future<bool>? _ready;

  static Future<bool> init() => _ready ??= _init();

  static Future<bool> _init() async {
    if (!supported) return false;
    try {
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_launcher_monochrome'),
          iOS: darwin,
          macOS: darwin,
          linux: LinuxInitializationSettings(defaultActionName: 'Apri'),
          windows: WindowsInitializationSettings(
            appName: 'Pirecord',
            appUserModelId: 'Pirecord.Pirecord',
            guid: '6f4d2c1e-8b3a-4e57-9a2d-5c1b7e0f3a94',
          ),
        ),
        onDidReceiveNotificationResponse: (r) => _open(r.payload),
      );
      final launch = await plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        _open(launch!.notificationResponse?.payload);
      }
      return true;
    } catch (e) {
      debugPrint('Notifiche non disponibili: $e');
      return false;
    }
  }

  static void _open(String? payload) {
    if (payload == null || payload.isEmpty) return;
    tapped.value = payload;
  }

  static Future<void>? _asked;

  /// Pide permiso una vez (en Android 13+, iOS y macOS hace falta), justo cuando
  /// se entiende para qué: al empezar una descarga o al poner un aviso.
  static Future<void> requestPermission() => _asked ??= () async {
    if (!await init()) return;
    try {
      switch (_p) {
        case TargetPlatform.android:
          await plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission();
        case TargetPlatform.iOS:
          await plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true);
        case TargetPlatform.macOS:
          await plugin
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true);
        default:
          break;
      }
    } catch (e) {
      debugPrint('Permesso notifiche: $e');
    }
  }();
}
