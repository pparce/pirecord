import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/goals.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/security/device_auth.dart';
import 'package:pnote/ui/home_filters.dart';

void main() {
  final now = DateTime(2027, 1, 1, 10);

  test('el aviso sigue a la fecha límite; uno puesto a mano, no', () {
    final s = Store.memory('a');
    final id = s
        .createGoal('Correre', deadline: DateTime(2027, 3, 10), alertDays: 7)
        .id;
    expect(s.obj(id)!.remind, DateTime(2027, 3, 3, 9));
    s.setGoalDeadline(id, DateTime(2027, 4, 1));
    expect(s.obj(id)!.remind, DateTime(2027, 3, 25, 9));
    expect(goalAlert(s.obj(id)!), 7);

    s.setReminder(id, DateTime(2027, 2, 1, 18, 30));
    s.setGoalDeadline(id, DateTime(2027, 5, 1));
    expect(s.obj(id)!.remind, DateTime(2027, 2, 1, 18, 30));

    s.setGoalAlert(id, 0);
    s.setGoalDeadline(id, null);
    expect(s.obj(id)!.remind, isNull);
  });

  test('en pausa o alcanzado no avisa ni sale en el calendario', () {
    final s = Store.memory('a');
    final id = s
        .createGoal('Correre', deadline: DateTime(2027, 1, 20), alertDays: 1)
        .id;
    int shown() => s.agenda(DateTime(2027), DateTime(2027, 2)).length;
    expect(reminderSlots(s.objects, now), hasLength(1));
    expect(shown(), 1);
    s.setGoalPaused(id, true);
    expect(reminderSlots(s.objects, now), isEmpty);
    expect(shown(), 0);
    s.setGoalPaused(id, false);
    expect(reminderSlots(s.objects, now), hasLength(1));
    s.setGoalDone(id, true, now: now);
    expect(reminderSlots(s.objects, now), isEmpty);
    expect(shown(), 0);
    expect(s.obj(id)!.doneAt, '2027-01-01');
  });

  test('orden, avance y fuera de «Tutto»', () {
    final s = Store.memory('a');
    final c = s.createGoal('C');
    final a = s.createGoal('A', deadline: DateTime(2027, 2));
    final p = s.createGoal('P', deadline: DateTime(2027, 1, 2));
    final d = s.createGoal('D');
    s.setGoalPaused(p.id, true);
    s.setGoalDone(d.id, true);
    expect([for (final o in s.goals()) o.title], ['A', 'C', 'P', 'D']);
    expect(s.goals(space: 'otro'), isEmpty);

    final list = s.blocksOf(a.id).single;
    s.updateBlock(list.id, {
      'items': [
        const CheckItem('uno', done: true).toJson(),
        const CheckItem('due').toJson(),
        const CheckItem('').toJson(),
      ],
    });
    expect(s.goalProgress(a).fraction, 0.5);
    expect(matchesHomeFilter(s, c, 'all'), isFalse);
    expect(matchesHomeFilter(s, c, 'kind:obiettivo'), isTrue);
  });

  test('las páginas del diario de antes se ven como una nota más', () {
    final s = Store.memory('a');
    final o = s.createObj(Kind.diario, title: 'Lunedì');
    expect(matchesHomeFilter(s, o, 'all'), isTrue);
  });

  test('sin local_auth (Linux): sin bloqueo, no un error', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // En las pruebas tampoco hay plugin: el mismo MissingPluginException.
    await expectLater(
      const MethodChannel('plugins.flutter.io/local_auth')
          .invokeMethod<bool>('isDeviceSupported'),
      throwsA(isA<MissingPluginException>()),
    );
    expect(await DeviceAuth.available(), isFalse);
    expect(await DeviceAuth.confirm('x'), isTrue);
    expect(await DeviceAuth.authenticate('x'), isFalse);
  });
}
