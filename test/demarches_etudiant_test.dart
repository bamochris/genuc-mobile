import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genuc_mobile/core/theme/app_theme.dart';
import 'package:genuc_mobile/presentation/config/destinations.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/demarches/demarches_screens.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/reinscription/reinscription_screen.dart';

import 'support/montage_portail.dart';

/// L'étudiant (compte 1, étudiant 70) suit la vacation 41 de la promotion 3.
class _Serveur implements HttpClientAdapter {
  Map<String, dynamic>? demande;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? flux,
      Future<void>? annulation) async {
    final chemin = options.uri.path;
    if (chemin == '/api/demandes-academiques') {
      demande = Map<String, dynamic>.from(
          options.data is Map ? options.data : jsonDecode(options.data));
    }
    Map<String, dynamic> vacation(int id, String nom, int annee, List<int> p) =>
        {'id': id, 'nom': nom, 'anneeAcademiqueId': annee, 'promotionIds': p};
    final dynamic corps = switch (chemin) {
      '/api/inscriptions/1' => {'id': 1, 'etudiantId': 70},
      '/api/vacations/etudiant/70/inscriptions' => [
          {
            'inscriptionId': 1,
            'vacationId': 41,
            'vacationNom': 'Jour',
            'promotionId': 3,
            'anneeAcademiqueId': 8,
          },
        ],
      '/api/vacations/universite/1/actives' ||
      '/api/vacations/universite/1/inscriptions-ouvertes' =>
        [
          vacation(41, 'Jour', 8, [3]),
          vacation(42, 'Soir', 8, [3]),
          vacation(43, 'Soir autre promotion', 8, [4]),
          vacation(44, 'Soir ancienne', 7, []),
        ],
      '/api/annees-academiques' => [
          {'id': 7, 'libelle': '2025-2026', 'active': false},
          {'id': 8, 'libelle': '2026-2027', 'active': true},
        ],
      '/api/documents/inscription/1' => [
          for (final t in ['PHOTO_IDENTITE', 'DIPLOME_ETAT', 'ACTE_NAISSANCE'])
            {'type': t, 'valide': true},
        ],
      '/api/demandes-academiques/mes-demandes' => {
          'success': true,
          'data': [
            {'id': 5, 'typeDemande': 'REINSCRIPTION', 'statut': 'REFUSEE'},
          ],
        },
      '/api/demandes-academiques' => {
          'success': true,
          'data': {'id': 31},
        },
      _ when chemin.contains('/frais/') &&
              !chemin.contains('situation') =>
        [],
      _ => {'totalReste': 0},
    };
    return ResponseBody.fromString(jsonEncode(corps), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }
}

Future<void> _patienter(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<_Serveur> _monter(WidgetTester tester, Widget ecran) async {
  final serveur = _Serveur();
  await MontagePortail.monter(
    tester,
    Destination(
      chemin: '/test',
      libelle: 'Test',
      icone: Icons.edit,
      couleur: Colors.blue,
      construire: (_) => ecran,
    ),
    'ETUDIANT',
    theme: AppTheme.lightTheme,
    adaptateur: serveur,
  );
  await _patienter(tester);
  return serveur;
}

Future<void> _toucher(WidgetTester tester, Finder cible) async {
  await tester.ensureVisible(cible);
  await _patienter(tester);
  await tester.tap(cible);
  await _patienter(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(MontagePortail.simulerStockageSecurise);

  testWidgets('changement de vacation : la mienne est lue, seules celles de ma '
      'promotion sont offertes', (tester) async {
    final serveur = await _monter(
        tester, const NouvelleDemandeScreen(type: 'CHANGEMENT_VACATION'));

    expect(find.text('Jour'), findsOneWidget);
    await _toucher(tester, find.text('Vacation souhaitée *').last);
    expect(find.text('Soir autre promotion'), findsNothing);
    expect(find.text('Soir ancienne'), findsNothing);
    await tester.tap(find.text('Soir').last);
    await _patienter(tester);
    await tester.enterText(find.byType(TextFormField).last, 'Travail le jour');
    await _toucher(tester, find.text('Soumettre ma demande'));

    expect(serveur.demande?['vacationActuelleId'], '41');
    expect(serveur.demande?['vacationSouhaiteeId'], '42');
    expect(serveur.demande?['etudiantId'], '70');
    expect(serveur.demande?['inscriptionId'], '1');
  });

  testWidgets('réinscription : une demande refusée ne bloque pas, la vacation '
      'part sous le nom que lit le serveur', (tester) async {
    final serveur = await _monter(tester, const ReinscriptionScreen());

    await tester.scrollUntilVisible(find.text('Envoyer ma demande'), 200,
        scrollable: find.byType(Scrollable).first);
    await _toucher(tester, find.text('Vacation souhaitée *').last);
    expect(find.text('Soir ancienne'), findsNothing);
    await tester.tap(find.text('Soir').last);
    await _patienter(tester);
    await _toucher(tester, find.text('Envoyer ma demande'));

    expect(serveur.demande?['vacationSouhaiteeId'], '42');
    expect(serveur.demande?['etudiantId'], '70');
    expect(serveur.demande?['inscriptionId'], '1');
    expect(serveur.demande?['motif'], contains('2026-2027'));
  });
}
