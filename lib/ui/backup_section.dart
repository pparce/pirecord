import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/backup.dart';
import '../data/backup_service.dart';
import '../app_state.dart';
import '../data/exchange.dart';
import '../data/server_backup.dart';
import 'common.dart';
import 'lock_screens.dart' show PasswordField;
import 'icons.dart';
import 'scope.dart';
import 'theme.dart';

final _small = TextStyle(fontSize: 13, color: C.muted, height: 1.45);

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

String _when(DateTime t) {
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final hm = '${two(t.hour)}:${two(t.minute)}';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'oggi alle $hm';
  if (diff == 1) return 'ieri alle $hm';
  return '${two(t.day)}/${two(t.month)}/${t.year} alle $hm';
}

String _size(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

/// Impostazioni › Backup: copias automáticas cifradas en el dispositivo, una copia
/// a mano donde se quiera (Google Drive, Archivos…) y restaurar.
class BackupSection extends StatelessWidget {
  const BackupSection({super.key});

  @override
  Widget build(BuildContext context) {
    final b = context.app.backup;
    return ListenableBuilder(
      listenable: b,
      builder: (context, _) {
        if (!b.loaded || !b.supported) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            const Eyebrow('Backup'),
            const SizedBox(height: 8),
            if (!b.hasPassword) _Off(b) else _On(b),
          ],
        );
      },
    );
  }
}

class _Off extends StatelessWidget {
  const _Off(this.b);
  final BackupService b;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Una copia cifrata di tutte le note, da sola ogni giorno, sul '
        'dispositivo${_cloudLine()}.${b.outsidePath != null ? ' Una copia '
                  'sempre aggiornata va anche in Documenti/Pirecord, fuori '
                  "dall'app: se la disinstalli, le note restano lì." : ''} '
        'La protegge una password di backup: serve per aprirla dopo aver '
        'reinstallato o su un altro dispositivo.',
        style: _small,
      ),
      const SizedBox(height: 12),
      WideButton(
        'Attiva il backup automatico',
        onTap: () => _askPassword(context, b),
      ),
      const SizedBox(height: 10),
      WideButton(
        'Ripristina dal server',
        primary: false,
        onTap: () => _restoreFromServer(context, b),
      ),
      const SizedBox(height: 10),
      WideButton(
        'Ripristina da un file',
        primary: false,
        onTap: () => _restoreFromFile(context, b),
      ),
      const SizedBox(height: 8),
      Text(
        'Telefono nuovo o perso? Con «Ripristina dal server» e la password del backup '
        'recuperi la copia che il vecchio teneva sul tuo server.',
        style: _small,
      ),
    ],
  );
}

String _cloudLine() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? ' e nel backup di Google Drive del telefono'
    : !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
    ? ' e nel backup di iCloud'
    : '';

class _On extends StatelessWidget {
  const _On(this.b);
  final BackupService b;

  @override
  Widget build(BuildContext context) {
    final last = b.last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Row(
            children: [
              Ico(
                b.error != null ? Ic.errorOutline : Ic.cloudDoneOutlined,
                size: 20,
                color: b.error != null ? C.danger : C.accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      b.busy
                          ? 'Backup in corso…'
                          : last == null
                          ? 'Ancora nessun backup'
                          : 'Ultimo backup: ${_when(last)}',
                      style: const TextStyle(fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      b.error != null
                          ? 'Non riuscito: ${b.error}'
                          : '${b.entries.length} copie sul dispositivo (si '
                                'tengono le ultime ${BackupService.keep})'
                                '${_cloudLine()}.',
                      style: _small,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (b.outsidePath != null) ...[const SizedBox(height: 8), _Outside(b)],
        const SizedBox(height: 8),
        _Server(b),
        const SizedBox(height: 12),
        Text(
          'Backup automatico',
          style: TextStyle(fontSize: 14, color: C.text2),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in BackupService.choices)
              Pill(
                BackupService.label(d),
                selected: d == b.everyDays,
                onTap: () => b.setEvery(d),
              ),
          ],
        ),
        const SizedBox(height: 14),
        WideButton(
          'Fai un backup adesso',
          onTap: b.busy
              ? null
              : () async {
                  final e = await b.runNow();
                  if (context.mounted && e != null) {
                    _snack(context, 'Backup fatto (${_size(e.size)}).');
                  }
                },
        ),
        const SizedBox(height: 10),
        WideButton(
          'Salva una copia in… (Drive, File…)',
          primary: false,
          onTap: b.entries.isEmpty ? null : () => _saveCopy(context, b),
        ),
        const SizedBox(height: 10),
        WideButton(
          'Ripristina',
          primary: false,
          onTap: () => _pickRestore(context, b),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _askPassword(context, b, change: true),
            child: Text(
              'Cambia la password del backup',
              style: TextStyle(color: C.muted, fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }
}

/// La copia que vive fuera de la app (Android: Documenti/Pirecord).
class _Outside extends StatelessWidget {
  const _Outside(this.b);
  final BackupService b;

  @override
  Widget build(BuildContext context) {
    final at = b.outsideAt;
    final failed = b.outsideError != null;
    return Panel(
      child: Row(
        children: [
          Ico(
            failed ? Ic.errorOutline : Ic.folderOutlined,
            size: 20,
            color: failed ? C.danger : C.accent,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Fuori dall'app: Documenti/Pirecord",
                  style: TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  failed
                      ? 'Non riuscito: ${b.outsideError}'
                      : '${at == null ? 'Si aggiorna a ogni modifica' : 'Aggiornata ${_when(at)}'}. '
                            "Resta anche se disinstalli l'app: per riaverla, "
                            'Ripristina › Da un file e la password del backup.',
                  style: _small,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pide (dos veces) la contraseña del backup y la guarda.
Future<void> _askPassword(
  BuildContext context,
  BackupService b, {
  bool change = false,
}) async {
  final a = TextEditingController();
  final r = TextEditingController();
  String? problem;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(
          change ? 'Nuova password del backup' : 'Password del backup',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              change
                  ? 'Vale per i backup da ora in poi. Quelli già fatti si aprono '
                        'con la password di allora.'
                  : 'Servirà per aprire il backup su un altro dispositivo. Se la '
                        'perdi, il backup non si può aprire: annotala in un posto '
                        'sicuro.',
              style: _small,
            ),
            const SizedBox(height: 14),
            PasswordField(controller: a, hint: 'Password', autofocus: true),
            const SizedBox(height: 10),
            PasswordField(controller: r, hint: 'Ripeti la password'),
            if (problem != null) ...[
              const SizedBox(height: 8),
              Text(problem!, style: TextStyle(color: C.danger, fontSize: 13)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annulla', style: TextStyle(color: C.muted)),
          ),
          TextButton(
            onPressed: () {
              if (a.text.length < 6) {
                setState(() => problem = 'Almeno 6 caratteri.');
              } else if (a.text != r.text) {
                setState(() => problem = 'Le due password non coincidono.');
              } else {
                Navigator.pop(context, true);
              }
            },
            child: Text('Salva', style: TextStyle(color: C.text)),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  await b.setPassword(a.text);
  if (!change && b.everyDays == 0) await b.setEvery(1);
  final e = await b.runNow();
  if (context.mounted) {
    _snack(
      context,
      e != null ? 'Backup attivo. Primo backup fatto.' : 'Backup attivo.',
    );
  }
}

Future<void> _saveCopy(BuildContext context, BackupService b) async {
  final e = b.entries.first;
  try {
    final where = await FilePicker.saveFile(
      dialogTitle: 'Salva il backup',
      fileName: e.name,
      bytes: await b.read(e),
      mimeType: 'application/octet-stream',
    );
    if (where != null && context.mounted) _snack(context, 'Copia salvata.');
  } catch (err) {
    if (context.mounted) _snack(context, 'Non salvato: $err');
  }
}

/// Elegir qué restaurar: una copia del dispositivo o un fichero.
Future<void> _pickRestore(BuildContext context, BackupService b) async {
  final pick = await showModalBottomSheet<Object>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Eyebrow('Ripristina un backup'),
          ),
          for (final e in b.entries)
            ListTile(
              leading: Ico(Ic.history, color: C.muted),
              title: Text(_when(e.at)),
              subtitle: Text(_size(e.size), style: _small),
              onTap: () => Navigator.pop(context, e),
            ),
          ListTile(
            leading: Ico(Ic.cloudDoneOutlined, color: C.muted),
            title: const Text('Dal server…'),
            onTap: () => Navigator.pop(context, 'server'),
          ),
          ListTile(
            leading: Ico(Ic.folderOpenOutlined, color: C.muted),
            title: const Text('Da un file…'),
            onTap: () => Navigator.pop(context, 'file'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || pick == null) return;
  if (pick is BackupEntry) {
    final raw = await b.read(pick);
    if (context.mounted) await _restore(context, b, raw);
  } else if (pick == 'server') {
    await _restoreFromServer(context, b);
  } else {
    await _restoreFromFile(context, b);
  }
}

Future<void> _restoreFromFile(BuildContext context, BackupService b) async {
  try {
    final file = await FilePicker.pickFile(dialogTitle: 'Scegli un backup');
    if (file == null) return;
    final raw = await file.readAsBytes();
    if (context.mounted) await _restore(context, b, raw);
  } catch (e) {
    if (context.mounted) _snack(context, 'File non leggibile: $e');
  }
}

Future<void> _restore(
  BuildContext context,
  BackupService b,
  Uint8List raw, {
  String? knownPassword,
  bool fromServer = false,
}) async {
  Map<String, Object?>? data;
  String? password;
  try {
    backupHeader(raw);
    data = await b.open(raw); // hecho aquí: sin contraseña
    if (data == null && knownPassword != null) {
      data = await b.open(raw, password: knownPassword);
      password = knownPassword;
    }
  } on BackupException catch (e) {
    if (context.mounted) _snack(context, e.message);
    return;
  }
  while (data == null) {
    if (!context.mounted) return;
    final pw = await _askOpenPassword(context);
    if (pw == null) return;
    try {
      data = await b.open(raw, password: pw);
      password = pw;
    } on BackupException catch (e) {
      if (context.mounted) _snack(context, e.message);
    }
  }
  if (!context.mounted) return;
  final n = (data['notes'] as List?)?.length ?? 0;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Ripristinare?'),
      content: Text(
        '$n note. Quelle che hai ancora tornano come nel backup; le altre si '
        'aggiungono. Non si cancella niente.',
        style: _small,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text('Annulla', style: TextStyle(color: C.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text('Ripristina', style: TextStyle(color: C.text)),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final r = importPnote(context.store, data, replace: true);
  // Recién instalada: el backup sigue con la misma contraseña, sin pedirla otra vez.
  final resumed = !b.hasPassword && password != null;
  if (resumed) {
    await b.setPassword(password);
    if (b.everyDays == 0) await b.setEvery(1);
    unawaited(b.runNow());
  }
  // Vino del servidor: la copia sigue ahí, en el mismo hueco, desde este dispositivo.
  final server = fromServer && !b.serverOn && password != null;
  if (server) unawaited(b.enableServer(password).catchError((_) => false));
  if (!context.mounted) return;
  _snack(
    context,
    'Ripristinate ${r.notes} note.'
    '${resumed ? ' Backup automatico attivo.' : ''}'
    '${server ? ' Copia sul server attiva.' : ''}',
  );
}

/// Dispositivo en blanco (o cualquiera): baja la copia del servidor con la contraseña
/// del backup y la restaura.
Future<void> _restoreFromServer(BuildContext context, BackupService b) async {
  final pw = await _askOpenPassword(context);
  if (pw == null || pw.isEmpty || !context.mounted) return;
  _snack(context, 'Cerco la copia sul server…');
  try {
    final got = await BackupService.downloadFromServer(
      AppState.relayUrlOf(context.store),
      pw,
    );
    if (!context.mounted) return;
    if (got == null) {
      _snack(
        context,
        'Nessuna copia sul server con questa password (server: '
        '${backupBase(AppState.relayUrlOf(context.store))?.host ?? 'nessuno'}).',
      );
      return;
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await _restore(context, b, got.bytes, knownPassword: pw, fromServer: true);
  } on ServerBackupException catch (e) {
    if (context.mounted) _snack(context, e.message);
  }
}

/// La copia en tu servidor: una sola, cifrada, que se sobrescribe.
class _Server extends StatelessWidget {
  const _Server(this.b);
  final BackupService b;

  @override
  Widget build(BuildContext context) {
    if (!b.serverOn) {
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Sul tuo server', style: TextStyle(fontSize: 15)),
            const SizedBox(height: 4),
            Text(
              'Una copia cifrata sul server di inoltro, che si sovrascrive (non occupa '
              'di più col tempo). Se perdi il telefono la recuperi da qualsiasi '
              'dispositivo con la password del backup. Il server non può leggerla.',
              style: _small,
            ),
            const SizedBox(height: 10),
            WideButton(
              'Attiva la copia sul server',
              primary: false,
              onTap: () => _enableServer(context, b),
            ),
          ],
        ),
      );
    }
    final at = b.serverAt;
    final failed = b.serverError != null;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Ico(
                failed ? Ic.errorOutline : Ic.cloudDoneOutlined,
                size: 20,
                color: failed ? C.danger : C.accent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      b.serverBusy
                          ? 'Sul server: invio…'
                          : at == null
                          ? 'Sul server: ancora nessuna copia'
                          : 'Sul server: aggiornata ${_when(at)}',
                      style: const TextStyle(fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      failed
                          ? b.serverError!
                          : 'Cifrata. Si aggiorna dopo le modifiche (al massimo una volta '
                                "all'ora) e sostituisce la precedente.",
                      style: _small,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              TextButton(
                onPressed: b.serverBusy
                    ? null
                    : () async {
                        final ok = await b.uploadToServer();
                        if (context.mounted && ok) {
                          _snack(context, 'Copia sul server aggiornata.');
                        }
                      },
                child: const Text('Aggiorna adesso'),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => _disableServer(context, b),
                child: Text('Disattiva', style: TextStyle(color: C.muted)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _enableServer(BuildContext context, BackupService b) async {
  final pw = await _askOpenPassword(context);
  if (pw == null || pw.isEmpty || !context.mounted) return;
  try {
    final ok = await b.enableServer(pw);
    if (context.mounted) {
      _snack(
        context,
        ok
            ? 'Copia sul server attiva.'
            : 'Non inviata: ${b.serverError ?? 'riprovo più tardi'}',
      );
    }
  } on ServerBackupException catch (e) {
    if (context.mounted) _snack(context, e.message);
  }
}

Future<void> _disableServer(BuildContext context, BackupService b) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Disattivare la copia sul server?'),
      content: Text(
        'Smette di aggiornarla. Puoi lasciare sul server l\'ultima copia (cifrata) o '
        'cancellarla.',
        style: _small,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Annulla', style: TextStyle(color: C.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'keep'),
          child: Text('Lasciala', style: TextStyle(color: C.text)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'delete'),
          child: Text('Cancellala', style: TextStyle(color: C.danger)),
        ),
      ],
    ),
  );
  if (choice == null) return;
  try {
    await b.disableServer(deleteRemote: choice == 'delete');
    if (context.mounted) {
      _snack(
        context,
        choice == 'delete'
            ? 'Copia sul server cancellata.'
            : 'Copia sul server disattivata.',
      );
    }
  } on ServerBackupException catch (e) {
    if (context.mounted) _snack(context, e.message);
  }
}

Future<String?> _askOpenPassword(BuildContext context) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Password del backup'),
      content: PasswordField(
        controller: c,
        hint: 'Password',
        autofocus: true,
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Annulla', style: TextStyle(color: C.muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, c.text),
          child: Text('Apri', style: TextStyle(color: C.text)),
        ),
      ],
    ),
  );
}
