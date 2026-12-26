import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genuc_mobile/data/models/professeur/classe_cours.dart';
import 'package:genuc_mobile/data/services/appel_api.dart';
import 'package:genuc_mobile/presentation/config/destinations.dart';
import 'package:genuc_mobile/presentation/screens/professeur/evaluations/cotes_evaluation_screen.dart';
import 'package:genuc_mobile/presentation/screens/professeur/evaluations/evaluations_screens.dart';
import 'package:genuc_mobile/presentation/screens/professeur/notes/saisie_notes_screen.dart';

import 'support/montage_portail.dart';

const _cours = {
  'id': 12,
  'code': 'ALG',
  'titre': 'Algorithmique',
  'classes': [
    {'vacationId': 41, 'nom': 'L1 Info (Jour)'},
    {'vacationId': 42, 'nom': 'L1 Info (Soir)'},
  ],
};

/// Répond aux seules routes de la fiche de cotes et garde les requêtes reçues.
class _Serveur implements HttpClientAdapter {
  final requetes = <RequestOptions>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? flux,
      Future<void>? annulation) async {
    requetes.add(options);
    final chemin = Uri.decodeComponent(options.path);
    final dynamic corps = switch (chemin) {
      _ when chemin.contains('/api/cours/professeur/') => [_cours],
      _ when chemin.contains('annees') => [
          {'id': 1, 'libelle': '2026-2027', 'active': true},
        ],
      _ when chemin.endsWith('/ponderation') => {
          'ponderationTP': 20,
          'ponderationInterro': 20,
          'ponderationExamen': 60,
        },
      _ when chemin.endsWith('/etudiants') => [
          {'id': 5, 'nom': 'Ilunga', 'prenom': 'Rose', 'matricule': 'A1'},
          {'id': 6, 'nom': 'Kasongo', 'prenom': 'Jean', 'matricule': 'A2'},
        ],
      _ when chemin.contains('/api/notes/cours/') => [
          {'id': 90, 'inscriptionId': 6, 'noteExamen': 14, 'statut': 'PUBLIEE'},
        ],
      _ when chemin.endsWith('/cotes') && options.method == 'GET' => [
          {'inscriptionId': 5, 'nom': 'Ilunga', 'matricule': 'A1', 'cote': null},
        ],
      _ => {'message': 'ok', 'enregistrees': 1, 'soumises': 1},
    };
    return ResponseBody.fromString(jsonEncode(corps), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  RequestOptions derniere(String fragment, [String methode = 'GET']) =>
      requetes.lastWhere((r) =>
          r.method == methode && Uri.decodeComponent(r.path).contains(fragment));
}

Destination _ecran(Widget ecran) => Destination(
      chemin: '/test',
      libelle: 'Test',
      icone: Icons.edit,
      couleur: Colors.blue,
      construire: (_) => ecran,
    );

Future<void> _patienter(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _choisir(WidgetTester tester, Finder liste, String texte) async {
  await tester.tap(liste);
  await _patienter(tester);
  await tester.tap(find.textContaining(texte).last);
  await _patienter(tester);
}

void main() {
  setUp(MontagePortail.simulerStockageSecurise);

  test('un cours du Jour et du Soir donne deux classes', () {
    final classes = ClasseCours.parCle([Fiche.depuis(_cours)]);
    expect(classes.keys, ['12-41', '12-42']);
    expect(classes['12-42']!.libelle, 'L1 Info (Soir) : ALG – Algorithmique');
    expect(classes['12-42']!.parametres, {'vacationId': '42'});

    final sans = ClasseCours.parCle([Fiche.depuis(const {'id': 7})]);
    expect(sans['7-']!.parametres, isEmpty);
  });

  test('la cote finale suit la règle du serveur', () {
    const p = Ponderation(tp: 20, interrogation: 20, examen: 60);
    expect(p.finale(10, 10, 15), 13);
    expect(p.finale(null, 10, 14), 13); // le TP manquant sort de la moyenne
    expect(p.finale(18, 18, null), isNull); // pas d'examen, pas de cote
    expect(p.finale(null, null, 0), 0);
    expect(p.moyenneAnnuelle(8, 12), 10);
    // La seconde session ne fait jamais perdre la cote acquise.
    final note = Fiche.depuis(
        const {'noteTP': 10, 'noteInterrogation': 10, 'noteFinale': 9});
    expect(p.secondeSession(note, 5), 9);
    expect(p.secondeSession(note, 15), 13);
  });

  test('les présences se regroupent en séances, une par classe', () {
    Fiche p(String classe, bool present) => Fiche.depuis({
          'coursId': 12,
          'coursTitre': 'Algorithmique',
          'classe': classe,
          'dateCours': '2026-12-10',
          'present': present,
        });
    final seances = seancesDepuisPresences(
        [p('Jour', true), p('Jour', false), p('Soir', true)]);
    expect(seances.map((s) => (s.texte('coursTitre'), s.entier('presents'),
        s.entier('total'))), [
      ('Jour : Algorithmique', 1, 2),
      ('Soir : Algorithmique', 1, 1),
    ]);
  });

  test('une évaluation créée porte sa classe', () {
    expect(corpsEvaluation({'coursId': '12-42', 'titre': 'I1'}, '4'),
        {'coursId': '12', 'vacationId': '42', 'titre': 'I1', 'professeurId': '4'});
    expect(corpsEvaluation({'coursId': '12-'}, '4').containsKey('vacationId'),
        isFalse);
  });

  testWidgets('la fiche ne lit, n\'enregistre et ne soumet que la classe choisie',
      (tester) async {
    final serveur = _Serveur();
    await MontagePortail.monter(tester, _ecran(const SaisieNotesScreen()),
        'PROFESSEUR',
        theme: ThemeData.light(), adaptateur: serveur);
    await _patienter(tester);

    await _choisir(
        tester, find.byType(DropdownButtonFormField<String>).first, '(Soir)');
    expect(find.textContaining('examen 60 %'), findsOneWidget);
    await tester.tap(find.text('Ouvrir la fiche'));
    await _patienter(tester);
    expect(
        serveur.derniere('/etudiants').queryParameters, {'vacationId': '42'});
    expect(serveur.derniere('/api/notes/cours/12/2026-2027').queryParameters,
        {'vacationId': '42'});

    await tester.enterText(find.byType(TextField).at(2), '12,5');
    await tester.pump();
    await tester.tap(find.text('Soumettre'));
    await _patienter(tester);

    // La cote publiée de Kasongo ne repart pas : elle ferait échouer le lot.
    final lot = serveur.derniere('/api/notes/lot/', 'POST').data as List;
    expect(lot, hasLength(1));
    expect(lot.single['inscriptionId'], 5);
    expect(lot.single['noteExamen'], 12.5);
    expect(serveur.derniere('/api/notes/soumettre/', 'POST').queryParameters,
        {'vacationId': '42'});
  });

  testWidgets('une cote hors barème est signalée et ne part pas',
      (tester) async {
    final serveur = _Serveur();
    await MontagePortail.monter(
        tester,
        _ecran(CotesEvaluationScreen(
            evaluation: Fiche.depuis(const {'id': 7, 'vacationId': 42}))),
        'PROFESSEUR',
        theme: ThemeData.light(),
        adaptateur: serveur);
    await _patienter(tester);

    await tester.enterText(find.byType(TextField), '25');
    await tester.pump();
    expect(find.text('De 0 à 20'), findsOneWidget);
    expect(find.text('Enregistrer'), findsNothing);

    await tester.enterText(find.byType(TextField), '0');
    await _patienter(tester);
    await tester.tap(find.text('Enregistrer'));
    await _patienter(tester);
    expect(serveur.derniere('/api/evaluations/7/cotes', 'PUT').data, [
      {'inscriptionId': 5, 'cote': 0.0},
    ]);
  });
}
