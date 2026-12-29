import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_state.dart';
import '../data/notes.dart';
import '../security/device_auth.dart';
import '../sync/share_service.dart';
import '../sync/sync_service.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'shell.dart' show askText;
import 'theme.dart';

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

// ---------------------------------------------------------------------------- persone

/// Ajustes › Persone (solo en el móvil): con quién se comparten notas.
class PeopleSection extends StatelessWidget {
  const PeopleSection({super.key});

  @override
  Widget build(BuildContext context) {
    final share = context.sync.share;
    if (share == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: share,
      builder: (context, _) {
        final people = share.contacts;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              people.isEmpty
                  ? 'Condividi note con altre persone che usano Pirecord: le modifiche '
                        'arrivano a tutti in diretta, sempre cifrate end-to-end.'
                  : 'Le note che condividi con loro si aggiornano in diretta.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
            const SizedBox(height: 12),
            Panel(
              radius: 14,
              onTap: () => askOwnName(context, force: true),
              child: Row(
                children: [
                  Ico(Ic.user, size: 20, color: C.text2),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.sync.identity.name,
                          style: const TextStyle(fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Il tuo nome: lo vedono le persone con cui condividi',
                          style: TextStyle(fontSize: 12, color: C.muted),
                        ),
                      ],
                    ),
                  ),
                  Ico(Ic.editOutlined, size: 16, color: C.faint),
                ],
              ),
            ),
            if (people.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Tocca una persona per darle il nome che vuoi (lo vedi solo tu).',
                style: TextStyle(fontSize: 12, color: C.muted),
              ),
            ],
            const SizedBox(height: 4),
            for (final c in people)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Ico(Ic.user, color: C.text2),
                title: Text(c.display),
                subtitle: c.alias == null || c.name.trim().isEmpty
                    ? null
                    : Text(
                        'Si chiama «${c.name}»',
                        style: TextStyle(fontSize: 12, color: C.muted),
                      ),
                onTap: () => _rename(context, share, c),
                trailing: IconButton(
                  tooltip: 'Rimuovi',
                  icon: Ico(Ic.userRemove, size: 20, color: C.muted),
                  onPressed: () => _remove(context, share, c),
                ),
              ),
            const SizedBox(height: 8),
            WideButton('Invita una persona', onTap: () => showInvite(context)),
            const SizedBox(height: 8),
            WideButton(
              'Ho ricevuto un invito',
              primary: false,
              onTap: () => acceptInvite(context),
            ),
          ],
        );
      },
    );
  }

  Future<void> _rename(
    BuildContext context,
    ShareService share,
    Contact c,
  ) async {
    final name = await askText(
      context,
      title: 'Nome della persona',
      initial: c.alias ?? c.name,
      hint: c.name,
    );
    if (name != null) share.renameContact(c.id, name);
  }

  Future<void> _remove(
    BuildContext context,
    ShareService share,
    Contact c,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Rimuovere ${c.display}?'),
        content: const Text(
          'Smetterete di condividere le note. Le note restano a entrambi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rimuovi'),
          ),
        ],
      ),
    );
    if (ok == true) await share.removeContact(c.id);
  }
}

/// Mi nombre para las personas con las que comparto (el del dispositivo). Sin
/// [force], solo se pregunta si sigue el de fábrica. `false` si se cancela.
Future<bool> askOwnName(BuildContext context, {bool force = false}) async {
  final app = context.app;
  final current = context.sync.identity.name;
  if (!force && current != AppState.defaultDeviceName) return true;
  final name = await askText(
    context,
    title: 'Come ti chiami?',
    initial: current == AppState.defaultDeviceName ? '' : current,
    hint: 'Il nome che vedranno gli altri',
  );
  if (name == null) return false;
  if (name.trim().isEmpty || name.trim() == current) return true;
  await app.rename(name.trim());
  // Con otro nombre se rehace la conexión: esperar a que vuelva.
  if (!context.mounted) return false;
  for (var i = 0; i < 60; i++) {
    if (context.sync.relay?.connected ?? false) break;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!context.mounted) return false;
  }
  return true;
}

/// Crea una invitación y la enseña: un QR para el móvil de al lado y el texto para
/// mandarlo por mensaje. Con [noteIds], al aceptarla se le comparten esas notas.
Future<void> showInvite(
  BuildContext context, {
  List<String> noteIds = const [],
  String? spaceId,
}) async {
  if (!await askOwnName(context) || !context.mounted) return;
  final share = context.sync.share;
  if (share == null) return;
  final store = context.store;
  final notes = [for (final id in noteIds) ?store.obj(id)];
  final title = spaceId != null
      ? 'lo spazio «${store.spaceName(spaceId)}»'
      : switch (notes) {
          [] => null,
          [final o] =>
            o.title.trim().isEmpty ? Kind.label(o.kind) : o.title.trim(),
          _ => '${notes.length} note',
        };
  ShareInvite inv;
  try {
    inv = await share.createInvite(
      notes: [for (final o in notes) o.id],
      space: spaceId,
    );
  } on ShareException catch (e) {
    if (context.mounted) _snack(context, e.message);
    return;
  }
  if (!context.mounted) return;
  final link = inv.encode();
  final message =
      '${title == null
          ? 'Ti invito a condividere note su Pirecord.'
          : spaceId != null
          ? 'Ti condivido $title su Pirecord.'
          : 'Ti condivido «$title» su Pirecord.'} '
      'Installa l\'app, poi Impostazioni › Persone › Ho ricevuto un invito, '
      'e incolla questo:\n$link';
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title == null
                  ? 'Invita una persona'
                  : spaceId != null
                  ? 'Condividi $title'
                  : 'Condividi «$title»',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Che inquadri il codice con Pirecord, o mandale l\'invito per messaggio. '
              'Vale una sola volta, per 14 giorni.'
              '${spaceId != null
                  ? ' Quando accetta, lo spazio le compare con tutte le sue note: quello che aggiungete lì arriva a tutti.'
                  : title == null
                  ? ''
                  : ' Quando accetta, ${notes.length == 1 ? 'la nota le arriva da sola e la modificate' : 'le note le arrivano da sole e le modificate'} insieme.'}',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
            const SizedBox(height: 16),
            Center(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: QrImageView(
                  data: link,
                  size: 220,
                  backgroundColor: Colors.white,
                  errorCorrectionLevel: QrErrorCorrectLevel.L,
                ),
              ),
            ),
            const SizedBox(height: 16),
            WideButton(
              'Copia l\'invito',
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: message));
                if (context.mounted) _snack(context, 'Invito copiato');
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// Aceptar la invitación de otra persona: pegando el texto o leyendo el QR. Con
/// [scan], directo a la cámara (desde ahí también se puede pegar).
Future<void> acceptInvite(BuildContext context, {bool scan = false}) async {
  if (!await askOwnName(context) || !context.mounted) return;
  final sync = context.sync;
  final share = sync.share;
  if (share == null) return;
  final how = scan
      ? 'scan'
      : await showModalBottomSheet<String>(
          context: context,
          builder: (context) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Ico(Ic.qr),
                  title: const Text('Inquadra il codice'),
                  onTap: () => Navigator.pop(context, 'scan'),
                ),
                ListTile(
                  leading: const Ico(Ic.copy),
                  title: const Text('Incolla l\'invito'),
                  onTap: () => Navigator.pop(context, 'paste'),
                ),
              ],
            ),
          ),
        );
  if (how == null || !context.mounted) return;
  String? text;
  if (how == 'scan') {
    text = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _ScanInviteScreen()),
    );
  }
  // Desde el escáner, «Incolla l'invito».
  if (how == 'paste' || text == _paste) {
    if (!context.mounted) return;
    final clip = (await Clipboard.getData('text/plain'))?.text ?? '';
    if (!context.mounted) return;
    text = await askText(
      context,
      title: 'Invito',
      initial: ShareInvite.parse(clip) != null ? clip : '',
      hint: 'pirecord:invito/…',
      capitalization: TextCapitalization.none,
    );
  }
  if (text == null || !context.mounted) return;
  final inv = ShareInvite.parse(text);
  if (inv == null) {
    _snack(context, 'Non è un invito di Pirecord.');
    return;
  }
  try {
    final c = await share.acceptInvite(inv, useRelay: sync.useRelay);
    if (context.mounted) {
      _snack(
        context,
        'Collegato con ${c.display}: le note che ti condivide arrivano tra un attimo.',
      );
    }
  } on ShareException catch (e) {
    if (context.mounted) _snack(context, e.message);
  }
}

/// Lo que devuelve el escáner para pegar el invito en lugar de leerlo.
const _paste = '\u0000paste';

class _ScanInviteScreen extends StatefulWidget {
  const _ScanInviteScreen();

  @override
  State<_ScanInviteScreen> createState() => _ScanInviteScreenState();
}

class _ScanInviteScreenState extends State<_ScanInviteScreen> {
  final _scanner = MobileScannerController();
  bool _done = false;

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Inquadra il codice'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(_paste),
          child: const Text('Incolla l\'invito'),
        ),
      ],
    ),
    body: Padding(
      padding: const EdgeInsets.all(20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: MobileScanner(
          controller: _scanner,
          onDetect: (capture) {
            for (final b in capture.barcodes) {
              final v = b.rawValue;
              if (!_done && v != null && ShareInvite.parse(v) != null) {
                _done = true;
                Navigator.of(context).pop(v);
                return;
              }
            }
          },
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------- un espacio

/// Con quién se comparte un espacio entero: todo lo que hay dentro (y lo que se
/// añada) les llega a todos.
Future<void> showSpaceShareSheet(BuildContext context, String spaceId) async {
  final share = context.sync.share;
  if (share == null) {
    _snack(context, 'Gli spazi si condividono dal telefono principale.');
    return;
  }
  if (!ShareService.canShareSpace(spaceId)) {
    _snack(
      context,
      'Lo spazio principale è solo tuo: crea uno spazio nuovo (per esempio '
      '«Famiglia») e condividi quello.',
    );
    return;
  }
  final name = context.store.spaceName(spaceId);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ListenableBuilder(
        listenable: share,
        builder: (sheet, _) {
          final by = share.spaceSharedBy(spaceId);
          final members = {
            for (final c in share.spaceSharedWith(spaceId)) c.id,
          };
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Condividi «$name»',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                if (by != null) ...[
                  Text(
                    'Te l\'ha condiviso ${by.display}: le note che aggiungi qui arrivano '
                    'a tutti quelli dello spazio.',
                    style: TextStyle(
                      fontSize: 13,
                      color: C.muted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 16),
                  WideButton(
                    'Smetti di partecipare',
                    primary: false,
                    onTap: () async {
                      await share.unshareSpace(spaceId, by.id);
                      if (sheet.mounted) Navigator.pop(sheet);
                    },
                  ),
                ] else ...[
                  Text(
                    'Chi scegli vede tutte le note di questo spazio, anche quelle che '
                    'aggiungerete dopo, e le modifica con te in diretta. Quello che '
                    'aggiunge qualcun altro arriva a tutti.',
                    style: TextStyle(
                      fontSize: 13,
                      color: C.muted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final c in share.contacts)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: members.contains(c.id),
                      title: Text(c.display),
                      onChanged: (on) async {
                        try {
                          if (on == true) {
                            await share.shareSpace(spaceId, c.id);
                          } else {
                            await share.unshareSpace(spaceId, c.id);
                          }
                        } on ShareException catch (e) {
                          if (context.mounted) _snack(context, e.message);
                        }
                      },
                    ),
                  if (share.contacts.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Non hai ancora nessuno. Invitala con un QR o un link: '
                        'quando accetta, le compare lo spazio con tutte le note.',
                        style: TextStyle(fontSize: 13, color: C.text2),
                      ),
                    ),
                  const SizedBox(height: 8),
                  WideButton(
                    'Condividi con un QR o un link',
                    primary: share.contacts.isEmpty,
                    onTap: () => showInvite(context, spaceId: spaceId),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// «Condiviso con …» / «Condiviso da …» de un espacio (`null` si no lo está).
String? spaceShareLabel(BuildContext context, String spaceId) {
  final share = context.sync.share;
  if (share == null) return null;
  final by = share.spaceSharedBy(spaceId);
  if (by != null) return 'Condiviso da ${by.display}';
  final w = share.spaceSharedWith(spaceId);
  return w.isEmpty
      ? null
      : 'Condiviso con ${w.map((c) => c.display).join(', ')}';
}

// ---------------------------------------------------------------------------- varias notas

/// Compartir varias notas juntas (desde la selección múltiple): con una persona
/// que ya está, o con alguien nuevo por QR o enlace. Las que me compartieron
/// otros no las puedo compartir yo: se dejan fuera.
Future<void> showShareManySheet(BuildContext context, List<String> ids) async {
  final share = context.sync.share;
  if (share == null) {
    _snack(context, 'Le note si condividono dal telefono principale.');
    return;
  }
  final mine = [
    for (final id in ids)
      if (share.sharedBy(id) == null) id,
  ];
  final skipped = ids.length - mine.length;
  if (mine.isEmpty) {
    _snack(
      context,
      'Queste note te le hanno condivise: può aggiungere persone solo chi le ha condivise.',
    );
    return;
  }
  final n = mine.length;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              n == 1 ? 'Condividi 1 nota' : 'Condividi $n note',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Chi scegli le riceve tutte insieme e le modifica con te, in diretta.'
              '${skipped == 0 ? '' : ' ${skipped == 1 ? '1 nota non si può' : '$skipped note non si possono'} condividere: te le hanno condivise altri.'}',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
            const SizedBox(height: 8),
            for (final c in share.contacts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Ico(Ic.share, size: 20, color: C.text2),
                title: Text(c.display),
                trailing: Text(
                  'Condividi',
                  style: TextStyle(color: C.accent, fontSize: 14),
                ),
                onTap: () async {
                  Navigator.pop(sheet);
                  try {
                    for (final id in mine) {
                      await share.share(id, c.id);
                    }
                    if (context.mounted) {
                      _snack(
                        context,
                        n == 1
                            ? 'Condivisa con ${c.display}'
                            : '$n note condivise con ${c.display}',
                      );
                    }
                  } on ShareException catch (e) {
                    if (context.mounted) _snack(context, e.message);
                  }
                },
              ),
            const SizedBox(height: 8),
            WideButton(
              'Condividi con un QR o un link',
              primary: share.contacts.isEmpty,
              onTap: () {
                Navigator.pop(sheet);
                showInvite(context, noteIds: mine);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------- una nota

/// Con quién se comparte esta nota (desde las acciones de la nota).
Future<void> showShareSheet(BuildContext context, String noteId) async {
  final share = context.sync.share;
  if (share == null) {
    _snack(context, 'Le note si condividono dal telefono principale.');
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ListenableBuilder(
        listenable: share,
        builder: (context, _) {
          final by = share.sharedBy(noteId);
          final members = {for (final c in share.sharedWith(noteId)) c.id};
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Condividi',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                if (by != null) ...[
                  Text(
                    'Te l\'ha condivisa ${by.display}: le modifiche arrivano a tutti.',
                    style: TextStyle(fontSize: 13, color: C.muted),
                  ),
                  const SizedBox(height: 16),
                  WideButton(
                    'Smetti di partecipare',
                    primary: false,
                    onTap: () async {
                      await share.unshare(noteId, by.id);
                      if (context.mounted) Navigator.pop(context);
                    },
                  ),
                ] else ...[
                  Text(
                    'Chi scegli vede la nota e la modifica con te, in diretta. Ognuno la '
                    'tiene nel proprio spazio; se qualcuno la elimina, smette solo di '
                    'condividerla.',
                    style: TextStyle(
                      fontSize: 13,
                      color: C.muted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final c in share.contacts)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: members.contains(c.id),
                      title: Text(c.display),
                      onChanged: (on) async {
                        try {
                          if (on == true) {
                            await share.share(noteId, c.id);
                          } else {
                            await share.unshare(noteId, c.id);
                          }
                        } on ShareException catch (e) {
                          if (context.mounted) _snack(context, e.message);
                        }
                      },
                    ),
                  if (share.contacts.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Non hai ancora nessuno. Invitala con un QR o un link: '
                        'quando accetta, questa nota le arriva da sola.',
                        style: TextStyle(fontSize: 13, color: C.text2),
                      ),
                    ),
                  const SizedBox(height: 8),
                  WideButton(
                    'Condividi con un QR o un link',
                    primary: share.contacts.isEmpty,
                    onTap: () => showInvite(context, noteIds: [noteId]),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// «Condivisa con Beto» / «Da Ana» bajo el título de una nota compartida (en
/// cualquier dispositivo: el dato viaja con la nota entre los propios).
class ShareBadge extends StatelessWidget {
  const ShareBadge({super.key, required this.obj, this.onTap});
  final Obj obj;
  final VoidCallback? onTap;

  static String? labelOf(Obj o) {
    final s = o.rec['share'];
    if (s is! Map) return null;
    if (s['by'] is String) return 'Condivisa da ${s['by']}';
    final names = ((s['with'] as List?) ?? const []).whereType<String>();
    return names.isEmpty ? null : 'Condivisa con ${names.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final label = labelOf(obj);
    if (label == null) return const SizedBox.shrink();
    return GestureDetector(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Ico(Ic.share, size: 14, color: C.accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: C.accent),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------- server

/// Ajustes › Internet: quién puede usar el servidor.
class RelayAccess extends StatelessWidget {
  const RelayAccess({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.sync;
    final relay = sync.relay;
    if (relay == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: relay,
      builder: (context, _) {
        final String text;
        final List<Widget> actions;
        if (relay.pending) {
          text = AppState.isHub
              ? 'Questo server è solo su invito e questo telefono non è ancora autorizzato.'
              : 'Questo server è solo su invito: collega questo dispositivo al telefono '
                    'e il telefono lo autorizzerà.';
          actions = [
            if (AppState.isHub) ...[
              WideButton(
                'Ho ricevuto un invito',
                onTap: () => acceptInvite(context),
              ),
              const SizedBox(height: 8),
              WideButton(
                'Sono l\'amministratore',
                primary: false,
                onTap: () => _claim(context, sync),
              ),
            ],
          ];
        } else if (relay.isOwner) {
          text = 'Sei l\'amministratore: solo chi inviti può usare il server.';
          actions = [
            WideButton(
              'Chi usa il server',
              primary: false,
              onTap: () => showMembers(context),
            ),
          ];
        } else if (relay.role == 'member') {
          text = 'Accesso su invito.';
          actions = const [];
        } else if (relay.isOpen) {
          text =
              'Server aperto: chiunque abbia l\'app può usarlo. Per renderlo solo su '
              'invito, imposta ADMIN_CODE sul server.';
          actions = const [];
        } else {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Ico(
                    Ic.shieldUser,
                    size: 16,
                    color: relay.pending ? C.danger : C.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 13,
                        color: C.muted,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 12),
                ...actions,
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _claim(BuildContext context, SyncService sync) async {
    final code = await askText(
      context,
      title: 'Codice amministratore',
      hint: 'ADMIN_CODE del server',
      obscure: true,
    );
    if (code == null || code.isEmpty || !context.mounted) return;
    final ok = await sync.claimRelay(code.trim());
    if (context.mounted) {
      _snack(
        context,
        ok ? 'Ora sei l\'amministratore del server.' : 'Codice non valido.',
      );
    }
  }
}

/// Quién usa el servidor, con nombre cuando se sabe; quitar o autorizar.
Future<void> showMembers(BuildContext context) async {
  final sync = context.sync;
  final relay = sync.relay;
  if (relay == null) return;
  final names = <String, String>{
    ?relay.inbox: 'Questo telefono',
    for (final p in sync.peers)
      if (p.inbox != null) p.inbox!: p.name,
    for (final c in sync.share?.contacts ?? const <Contact>[])
      c.inbox: c.display,
  };
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _MembersSheet(names: names),
  );
}

class _MembersSheet extends StatefulWidget {
  const _MembersSheet({required this.names});
  final Map<String, String> names;

  @override
  State<_MembersSheet> createState() => _MembersSheetState();
}

class _MembersSheetState extends State<_MembersSheet> {
  List<Map<String, Object?>>? _list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await context.sync.relay?.members();
    if (mounted) setState(() => _list = list ?? const []);
  }

  String _name(String inbox) =>
      widget.names[inbox] ?? 'Dispositivo ${inbox.substring(0, 6)}';

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final relay = context.sync.relay;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Chi usa il server',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Togliendo l\'accesso a qualcuno lo perdono anche i dispositivi che ha '
              'autorizzato lui.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
            const SizedBox(height: 8),
            if (list == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final m in list)
                      _row(
                        m,
                        onRevoke: () async {
                          if (!await DeviceAuth.confirm('Togli l\'accesso')) {
                            return;
                          }
                          await relay?.revoke(m['inbox'] as String);
                          await _load();
                        },
                        onAdmit: () async {
                          await relay?.admit(m['inbox'] as String);
                          await _load();
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    Map<String, Object?> m, {
    required VoidCallback onRevoke,
    required VoidCallback onAdmit,
  }) {
    final inbox = m['inbox'] as String;
    final by = m['by'] as String?;
    final sub = m['owner'] == true
        ? 'Amministratore'
        : m['pending'] == true
        ? 'In attesa di autorizzazione'
        : by == null || by == 'admin'
        ? 'Autorizzato'
        : 'Autorizzato da ${_name(by)}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Ico(
        m['owner'] == true ? Ic.shieldUser : Ic.user,
        color: m['online'] == true ? C.accent : C.text2,
      ),
      title: Text(_name(inbox)),
      subtitle: Text(sub, style: const TextStyle(fontSize: 12)),
      trailing: m['owner'] == true
          ? null
          : m['pending'] == true
          ? TextButton(onPressed: onAdmit, child: const Text('Autorizza'))
          : IconButton(
              tooltip: 'Togli l\'accesso',
              icon: Ico(Ic.userRemove, size: 20, color: C.muted),
              onPressed: onRevoke,
            ),
    );
  }
}
