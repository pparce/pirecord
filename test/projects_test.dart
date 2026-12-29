import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/projects.dart';
import 'package:pnote/data/store.dart';

void main() {
  test('proyecto: pasos, tareas vinculadas, avance y fecha límite', () {
    final s = Store.memory('a');
    final p = s.createProject('Bagno', type: 'Casa');
    expect(p.kind, Kind.progetto);
    expect(p.projectType, 'Casa');
    expect(p.projectStatus, 'attivo');
    expect(s.projectProgress(p).fraction, isNull);

    final steps = s.blocksOf(p.id).single;
    s.updateBlock(steps.id, {
      'items': [
        const CheckItem('Preventivo', done: true).toJson(),
        const CheckItem('Piastrelle').toJson(),
      ],
    });
    final t = s.createInProject(p, Kind.task, title: 'Chiamare idraulico');
    expect(t.space, p.space);
    final n = s.createObj(Kind.nota, title: 'Idee');
    s.setProject(n.id, p.id);

    expect(
      [for (final o in s.projectItems(p.id)) o.title],
      ['Chiamare idraulico', 'Idee'],
    );
    var pr = s.projectProgress(s.obj(p.id)!);
    expect((pr.done, pr.total), (1, 3));
    s.updateObj(t.id, {'done': true});
    pr = s.projectProgress(s.obj(p.id)!);
    expect((pr.done, pr.total), (2, 3));

    // La fecha límite sale en el calendario (no si está completado).
    s.updateObj(p.id, {'deadline': '2027-03-01'});
    expect(
      s.agenda(DateTime(2027, 3, 1), DateTime(2027, 3, 2)).map((o) => o.obj.id),
      contains(p.id),
    );
    s.updateObj(p.id, {'pstatus': 'fatto'});
    expect(s.agenda(DateTime(2027, 3, 1), DateTime(2027, 3, 2)), isEmpty);
    expect(
      deadlineLabel('2027-03-01', now: DateTime(2027, 2, 24)),
      'Mancano 5 giorni',
    );
    expect(
      deadlineLabel('2027-03-01', now: DateTime(2027, 3, 4)),
      'Scaduto da 3 giorni',
    );

    // Borrar el proyecto deja las notas, sin proyecto.
    s.unlinkProject(p.id);
    s.deleteObj(p.id);
    expect(s.obj(n.id)!.project, isNull);
  });
}
