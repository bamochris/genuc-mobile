import 'package:flutter_test/flutter_test.dart';
import 'package:genuc_mobile/data/models/etudiant/note.dart';

/// `session` est un nombre côté serveur : lu comme du texte, il faisait tomber
/// l'accueil et les notes de tout étudiant ayant une cote publiée (31/12/2026).
void main() {
  test('une cote avec sa session numérique se lit', () {
    final resultat = NotesResultat.fromJson({
      'anneeAcademique': '2026-2027',
      'moyenneGenerale': 12.6,
      'creditsValides': 4,
      'notes': [
        {
          'cours': 'Algorithmique', 'code': 'ALGO1', 'credits': 4,
          'noteTP': null, 'noteInterrogation': 13, 'noteExamen': 11, 'noteFinale': 12.6,
          'noteMax': 20, 'mention': 'SATISFACTION', 'session': 1,
        },
      ],
    });
    expect(resultat.notes.single.note, 12.6);
    expect(resultat.notes.single.semestre, isNull);
  });
}
