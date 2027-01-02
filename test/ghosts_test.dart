import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/ghosts.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/record.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/notify/ghost_alerts.dart';
import 'package:pnote/ui/ghost_ui.dart';
import 'package:pnote/ui/shell.dart';

import 'screens/screens_test.dart' show demo, frame;
import 'sync_service_test.dart' show Net, node, pairSatellite, until;

void main() {
  test(
    'llega a todos, avisa a los demás y al copiarla desaparece de todos',
    () async {
      final net = Net();
      final phone = await node(net, 'phone', hub: true, seed: 1);
      final mac = await node(net, 'mac', hub: false, seed: 2);
      final pc = await node(net, 'pc', hub: false, seed: 3);
      final all = [phone, mac, pc];
      addTearDown(() async {
        for (final s in all) {
          await s.stop();
        }
      });
      await pairSatellite(phone, mac);
      await pairSatellite(phone, pc);

      final log = <String>[];
      for (final s in all) {
        final who = s.identity.id;
        final alerts = GhostAlerts(
          show: (g) async => log.add('$who +${g.device}'),
          cancel: (_) async => log.add('$who -'),
        )..attach(s.store);
        addTearDown(alerts.detach);
      }

      final id = mac.store.sendGhostText('segreto', device: 'Mac');
      await until(() => pc.store.ghost(id) != null);
      expect(pc.store.ghost(id)!.text, 'segreto');
      expect(phone.store.ghost(id)!.text, 'segreto');
      // Avisa en los otros dos, no donde se escribió; y no es una nota.
      expect(log..sort(), ['pc +Mac', 'phone +Mac']);
      expect(pc.store.objects.where((o) => o.id == id), isEmpty);

      log.clear();
      pc.store.removeGhost(id);
      await until(() => mac.store.ghosts.isEmpty && phone.store.ghosts.isEmpty);
      expect(log..sort(), ['mac -', 'pc -', 'phone -']);
      // Ni rastro del contenido en ninguno.
      for (final s in all) {
        expect('${s.store.get(id)!.toJson()}', isNot(contains('segreto')));
      }
    },
  );

  test('un fichero llega igual, y hay un máximo', () {
    final store = Store.memory('a');
    final data = Uint8List.fromList(List.generate(1000, (i) => i % 256));
    final id = store.sendGhostFile(data, name: 'a.pdf', device: 'Mac');
    final other = Store.memory('b')
      ..applyRemote(Rec.fromJson(store.get(id)!.toJson()), 'a');
    expect(other.ghost(id)!.bytes, data);
    expect(other.ghost(id)!.name, 'a.pdf');
    expect(
      () => store.sendGhostFile(
        Uint8List(maxGhostBytes + 1),
        name: 'b',
        device: 'Mac',
      ),
      throwsArgumentError,
    );
  });

  testWidgets('en Home: copiar la de otro la quita; la propia espera', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    final mine = store.sendGhostText('mia', device: 'Telefono');
    final other = store.sendGhostText('codice 1234', device: 'PC Linux');
    store.put(other, {'from': 'pc'});
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Da «PC Linux»'), findsOneWidget);
    expect(find.text('In attesa che la copi altrove'), findsOneWidget);
    await tester.tap(find.text('Copia'));
    await tester.pumpAndSettle();
    expect(copied, ['codice 1234']);
    expect(store.ghost(other), isNull);
    expect(store.ghost(mine), isNotNull);
    expect(find.text('Da «PC Linux»'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('en escritorio se escribe en un modal', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo(hub: false);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    createKind(tester.element(find.byType(HomePage)), 'fantasma');
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      'ciao',
    );
    await tester.pump();
    await tester.tap(find.text('Invia'));
    await tester.pumpAndSettle();
    expect(app.store!.ghosts.single.text, 'ciao');
    expect(find.byType(Dialog), findsNothing);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('abierta desde la notificación, se cierra si la copia otro', (
    tester,
  ) async {
    final (app, _, _) = await demo();
    final store = app.store!;
    final id = store.sendGhostText('x', device: 'Mac');
    store.put(id, {'from': 'mac'});
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    showGhost(tester.element(find.byType(GhostStrip)), id);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    store.removeGhost(id);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(Shell), findsOneWidget);
  });
}
