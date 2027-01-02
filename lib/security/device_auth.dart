import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Huella / cara / PIN del sistema. Para abrir la app se pide como mucho una vez
/// cada [interval] (lo elige la persona; por defecto, una vez al día). Para lo que
/// toca a la seguridad del enlace (aprobar, desenlazar, cambiar el servidor) se
/// pide siempre.
class DeviceAuth {
  static final _auth = LocalAuthentication();

  // En el almacén seguro del sistema (Keystore / Keychain), no en las
  // preferencias: quien pudiera escribir ahí se saltaría la huella.
  static const _store = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  static const _lastKey = 'auth.last';
  static const _everyKey = 'auth.every';
  static const _passwordKey = 'auth.password';

  /// Las opciones de Ajustes (cero = cada vez que se abre).
  static const choices = [
    Duration.zero,
    Duration(hours: 1),
    Duration(hours: 4),
    Duration(hours: 24),
  ];
  static const defaultInterval = Duration(hours: 24);

  static String label(Duration d) => switch (d.inMinutes) {
    0 => 'Ogni volta',
    60 => 'Dopo 1 ora',
    1440 => 'Una volta al giorno',
    _ => 'Dopo ${d.inHours} ore',
  };

  static Future<Duration> interval() async {
    final m = int.tryParse(await _read(_everyKey) ?? '');
    return m == null ? defaultInterval : Duration(minutes: m);
  }

  static Future<void> setInterval(Duration d) =>
      _store.write(key: _everyKey, value: '${d.inMinutes}');

  /// Olvidar la última huella: la próxima vez se pide sí o sí («Blocca ora»).
  static Future<void> forget() => _store.delete(key: _lastKey);

  static Future<String?> _read(String key) async {
    try {
      return await _store.read(key: key);
    } on Object {
      return null;
    }
  }

  /// Para abrir la app: sin huella si la última fue hace menos de [interval].
  static Future<bool> unlock(String reason) async =>
      await recentlyUnlocked() || await authenticate(reason);

  /// Si el último desbloqueo sigue dentro del plazo elegido ([interval]): entonces
  /// no hace falta pedir nada (ni enseñar la pantalla de bloqueo).
  static Future<bool> recentlyUnlocked() async {
    final last = DateTime.tryParse(await _read(_lastKey) ?? '');
    final every = await interval();
    final now = DateTime.now();
    return last != null &&
        every > Duration.zero &&
        !last.isAfter(now) && // un reloj atrasado no alarga el plazo
        now.difference(last) < every;
  }

  /// Para acciones delicadas en un dispositivo que quizá no tenga bloqueo
  /// (escritorio): si lo tiene, huella siempre; si no, se confía en su sesión.
  static Future<bool> confirm(String reason) async =>
      !await available() || await authenticate(reason);

  /// Si hay con qué pedir algo: el bloqueo del sistema o, en un ordenador que no lo
  /// tiene, la contraseña de desbloqueo.
  static Future<bool> available() async =>
      await _system() || await hasPassword();

  static Future<bool> _system() async {
    if (kIsWeb) return false;
    try {
      return await _auth.isDeviceSupported();
    } on Object {
      // En Linux no hay local_auth (MissingPluginException).
      return false;
    }
  }

  // ------------------------------------------------ contraseña de desbloqueo

  /// Pregunta la contraseña (la interfaz la pone `UnlockPassword.install`).
  static Future<bool> Function(String reason)? askPassword;

  static bool get _desktop =>
      !kIsWeb &&
      const {
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);

  /// Un ordenador sin huella ni nada parecido: ahí se protege con contraseña.
  static Future<bool> needsPassword() async => _desktop && !await _system();

  static Future<bool> hasPassword() async =>
      _desktop && await _read(_passwordKey) != null;

  /// Coste de la derivada (las pruebas lo bajan).
  @visibleForTesting
  static int iterations = 210000;

  /// Solo se guarda su derivada (PBKDF2), en el llavero del sistema.
  static Future<void> setPassword(String password) async {
    final rng = Random.secure();
    final salt = List.generate(16, (_) => rng.nextInt(256));
    final hash = await _derive(password, salt, iterations);
    await _store.write(
      key: _passwordKey,
      value: '$iterations:${base64Encode(salt)}:${base64Encode(hash)}',
    );
    await _stamp();
  }

  static Future<bool> checkPassword(String password) async {
    final saved = (await _read(_passwordKey))?.split(':');
    if (saved == null || saved.length != 3) return false;
    final hash = await _derive(
      password,
      base64Decode(saved[1]),
      int.parse(saved[0]),
    );
    final want = base64Decode(saved[2]);
    var diff = hash.length ^ want.length;
    for (var i = 0; i < hash.length && i < want.length; i++) {
      diff |= hash[i] ^ want[i];
    }
    return diff == 0;
  }

  /// Al restablecer el dispositivo.
  static Future<void> clearPassword() => _store.delete(key: _passwordKey);

  static Future<List<int>> _derive(
    String password,
    List<int> salt,
    int iterations,
  ) async => (await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: iterations,
    bits: 256,
  ).deriveKeyFromPassword(password: password, nonce: salt)).extractBytes();

  static Future<void> _stamp() =>
      _store.write(key: _lastKey, value: DateTime.now().toIso8601String());

  /// Siempre con huella: `true` solo si la persona se ha autenticado. Si el dispositivo no tiene ningún
  /// bloqueo configurado, devuelve `false`: no hay aprobación posible sin él.
  static Future<bool> authenticate(String reason) async {
    if (!await _system()) {
      if (!await hasPassword()) return false;
      final ok = await askPassword?.call(reason) ?? false;
      if (ok) await _stamp();
      return ok;
    }
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
      if (ok) await _stamp();
      return ok;
    } on Object {
      return false;
    }
  }
}
