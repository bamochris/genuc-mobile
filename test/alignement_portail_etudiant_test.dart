import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genuc_mobile/core/theme/app_theme.dart';
import 'package:genuc_mobile/core/utils/dio_client.dart';
import 'package:genuc_mobile/core/utils/formatters.dart';
import 'package:genuc_mobile/data/services/appel_api.dart';
import 'package:genuc_mobile/data/services/tachpay_service.dart';
import 'package:genuc_mobile/presentation/config/destinations.dart';
import 'package:genuc_mobile/presentation/config/lien_notification.dart';
import 'package:genuc_mobile/presentation/navigation/portail_shell.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/cours/cours_detail_screen.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/demarches/demande_detail_screen.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/paiements/tachpay_flow.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/profil/photo_passeport_screen.dart';
import 'package:google_fonts/google_fonts.dart';

import 'support/audit_contraste.dart';
import 'support/montage_portail.dart';
import 'support/serveur_simule.dart';

/// Portail étudiant aligné sur le web le 30/12/2026.
void main() {
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    MontagePortail.simulerStockageSecurise();
    DioClient.reset();
  });
  tearDown(DioClient.reset);

  Destination ecran(Widget w) => Destination(
        chemin: '/essai',
        libelle: 'Essai',
        icone: Icons.abc,
        construire: (_) => w,
      );

  Future<_Serveur> monter(WidgetTester tester, Destination d,
      {ThemeData? theme, Map<String, dynamic> reponses = const {}}) async {
    final serveur = _Serveur(reponses);
    await MontagePortail.monter(tester, d, 'ETUDIANT',
        theme: theme ?? AppTheme.lightTheme, adaptateur: serveur);
    return serveur;
  }

  Future<void> suivre(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  group('Une devise par paiement', () {
    FraisDu frais(int id, double reste, String devise) => FraisDu(
        affectationId: id,
        libelle: 'F$id',
        montant: reste,
        reste: reste,
        devise: devise);
    final liste = [
      frais(1, 100, 'USD'),
      frais(2, 50000, 'CDF'),
      frais(3, 20, 'usd'),
    ];

    test('à l\'ouverture, seule la devise du premier frais est cochée', () {
      expect(selectionInitiale(liste), {1, 3});
      expect(selectionInitiale(const []), isEmpty);
    });

    test('cocher une autre devise décoche la première', () {
      expect(basculerFrais(liste, {1, 3}, liste[1]), {2});
      expect(basculerFrais(liste, {1, 3}, liste[0]), {3});
      expect(basculerFrais(liste, {3}, liste[0]), {1, 3});
    });

    test('les totaux ne mélangent pas les devises', () {
      expect(formatTotaux(liste.map((f) => (f.reste, f.devise))),
          '120,00 USD + 50 000 FC');
    });

    testWidgets('TachPay : devises séparées et dettes passées visibles',
        (tester) async {
      await monter(tester, ecran(const TachPayEcranFrais()));
      expect(find.textContaining('un paiement par devise'), findsOneWidget);
      expect(find.text('Sélection : 120,00 USD'), findsOneWidget);
      await tester.tap(find.text('120 FC').last);
      await tester.pump();
      expect(find.text('Sélection : 120 FC'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.text('Dettes des années passées'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('75,00 USD'), findsWidgets);
    });
  });

  testWidgets('Mes paiements : dettes passées, montants dans leur devise',
      (tester) async {
    await monter(tester, MenuPortail.destination('/etudiant/frais')!);
    expect(find.text('120,00 USD\n120 FC'), findsOneWidget);
    expect(find.text('Dettes des années passées'), findsOneWidget);
  });

  testWidgets('toucher une leçon l\'ouvre, sans la marquer terminée',
      (tester) async {
    final serveur =
        await monter(tester, ecran(const CoursDetailScreen(coursId: '1')));
    await tester.scrollUntilVisible(
          find.textContaining('Le modèle relationnel'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.textContaining('Le modèle relationnel'));
    await suivre(tester);
    expect(find.text('Leçon 1 sur 2'), findsOneWidget);
    expect(find.textContaining('de lignes', findRichText: true), findsWidgets);
    expect(serveur.appels.where((a) => a.startsWith('POST')), isEmpty);

    // La seconde n'a pas de contenu : on ne peut pas la dire terminée.
    expect(find.text('J\'ai terminé cette leçon'), findsOneWidget);
    await tester.tap(find.text('Suivante'));
    await tester.pump();
    expect(find.text('J\'ai terminé cette leçon'), findsNothing);
    expect(find.textContaining('pas encore déposé'), findsOneWidget);
  });

  testWidgets('Mes résultats : année, mention et décision du jury',
      (tester) async {
    final serveur = await monter(
      tester,
      MenuPortail.destination('/etudiant/resultats')!,
      reponses: {
        '/notes': {
          'anneeAcademique': '2026-2027',
          'moyenneGenerale': 0,
          'creditsValides': 0,
          'notes': <dynamic>[],
        },
      },
    );
    await suivre(tester);
    expect(find.text('Aucune note publiée'), findsOneWidget);

    await tester.tap(find.text('2026-2027'));
    await suivre(tester);
    await tester.tap(find.text('2025-2026').last);
    await suivre(tester);
    expect(serveur.appels.any((a) => a.contains('annee=2025-2026')), isTrue);
    expect(find.text('Satisfaction'), findsOneWidget);
    expect(find.text('Admis'), findsOneWidget);
    expect(find.text('13,40 / 20'), findsOneWidget);
  });

  test('une notification mène à un écran du mobile, ou à rien', () {
    String? vers(String? lien, [String role = 'ETUDIANT']) =>
        destinationNotification(lien, role);
    expect(vers('/messagerie'), '/etudiant/messagerie');
    expect(vers('/messagerie', 'PROFESSEUR'), '/professeur/messagerie');
    expect(vers('/etudiant/demandes-academiques/12'),
        '/etudiant/demandes-academiques');
    expect(vers('/transfert/suivi/3'), '/etudiant/transfert');
    expect(vers('/mon-compte'), '/etudiant/profil');
    expect(vers('/etudiant/frais?onglet=1'), '/etudiant/frais');
    for (final lien in [
      null,
      '',
      '//hote.test',
      'https://hote.test',
      '/professeur/calendrier',
      '/etudiant/inconnu',
    ]) {
      expect(vers(lien), isNull, reason: '$lien');
    }
    for (final chemin in ['/etudiant/vie-universitaire', '/etudiant/transfert',
        '/etudiant/profil', '/professeur/parametres']) {
      expect(MenuPortail.destination(chemin), isNotNull, reason: chemin);
    }
  });

  testWidgets('la cloche ouvre la page de la notification', (tester) async {
    await monter(tester, MontagePortail.coqueComme('ETUDIANT'), reponses: {
      '/mes-notifications': [
        {
          'id': 1,
          'titre': 'Frais à payer',
          'message': 'Une échéance approche.',
          'type': 'INFO',
          'lue': true,
          'dateEnvoi': '2026-12-30T08:00:00',
          'lienAction': '/etudiant/frais',
        },
      ],
    });
    await tester.tap(find.byIcon(Icons.notifications_none_rounded).first);
    await suivre(tester);
    await tester.tap(find.text('Ouvrir').first);
    await suivre(tester);
    expect(find.text('Dettes des années passées'), findsOneWidget);
  });

  testWidgets('le portail peut s\'ouvrir sur la page d\'une notification',
      (tester) async {
    await monter(
        tester,
        ecran(PortailShell(
          user: MontagePortail.utilisateur('ETUDIANT'),
          depart: destinationNotification('/etudiant/frais', 'ETUDIANT'),
        )));
    expect(find.text('Dettes des années passées'), findsOneWidget);
  });

  testWidgets('Paramètres : plus d\'interrupteur sans effet ni de langue',
      (tester) async {
    await monter(tester, MenuPortail.destination('/etudiant/parametres')!);
    expect(find.text('Mes coordonnées'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.text('Langue'), findsNothing);
  });

  testWidgets('carte refusée faute de photo : le dépôt est proposé',
      (tester) async {
    await monter(tester, MenuPortail.destination('/etudiant/carte')!,
        reponses: {
          '/donnees': (
            400,
            {'code': 'CARTE_PHOTO_MANQUANTE', 'message': 'Aucune photo.'}
          ),
        });
    await tester.tap(find.text('Déposer ma photo passeport'));
    await suivre(tester);
    expect(find.text('Quelle photo sera acceptée ?'), findsOneWidget);
  });

  group('Suivi des demandes', () {
    test('les étapes suivent le circuit', () {
      List<String> titres(Map<String, dynamic> d) =>
          etapesDemande(Fiche(d)).map((e) => e.titre).toList();
      expect(titres({'statut': 'BROUILLON'}),
          ['Demande enregistrée', 'Validation finale']);
      expect(titres({'statut': 'ANNULEE'}).last, 'Demande annulée');

      final sg = etapesDemande(const Fiche({
        'statut': 'EN_VALIDATION_SG',
        'typeDemande': 'CHANGEMENT_FILIERE',
        'avisChefDepartement': 'FAVORABLE_SOUS_CONDITIONS',
        'conditionsChefDepartement': 'Deux cours à reprendre',
      }));
      expect(sg.map((e) => e.titre), contains('Avis du responsable'));
      expect(sg.singleWhere((e) => e.titre == 'Avis du département').texte,
          'Avis favorable sous conditions\nConditions : Deux cours à reprendre');
      expect(sg.singleWhere((e) => e.titre == 'Avis du responsable').texte,
          'Non rendu');
    });

    testWidgets('filtre par type, puis détail', (tester) async {
      await monter(
          tester, MenuPortail.destination('/etudiant/demandes-academiques')!);
      expect(find.text('DA-12'), findsOneWidget);
      expect(find.text('DA-13'), findsOneWidget);
      await tester.tap(find.text('Tous').first);
      await suivre(tester);
      await tester.tap(find.text('Changement de filière').last);
      await suivre(tester);
      expect(find.text('DA-13'), findsNothing);
      await tester.tap(find.text('Détail'));
      await suivre(tester);
      expect(find.text('Étapes de validation'), findsOneWidget);
      expect(find.textContaining('Dossier complet'), findsOneWidget);
    });
  });

  for (final (nom, theme) in <(String, ThemeData Function())>[
    ('clair', () => AppTheme.lightTheme),
    ('sombre', () => AppTheme.darkTheme),
  ]) {
    for (final (titre, widget) in <(String, Widget)>[
      ('photo passeport', const PhotoPasseportScreen()),
      ('détail d\'une demande', const DemandeDetailScreen(id: '12')),
    ]) {
      testWidgets('$titre est lisible en thème $nom', (tester) async {
        await monter(tester, ecran(widget), theme: theme());
        final rapport = AuditContraste.auditer(tester);
        expect(rapport.examines, greaterThan(3));
        expect(rapport.defauts, isEmpty, reason: rapport.defauts.join('\n'));
      });
    }

    testWidgets('une leçon est lisible en thème $nom', (tester) async {
      await monter(tester, ecran(const CoursDetailScreen(coursId: '1')),
          theme: theme());
      await tester.scrollUntilVisible(
          find.textContaining('Le modèle relationnel'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.textContaining('Le modèle relationnel'));
      await suivre(tester);
      final rapport = AuditContraste.auditer(tester);
      expect(rapport.defauts, isEmpty, reason: rapport.defauts.join('\n'));
    });
  }
}

/// [ServeurSimule], avec des réponses imposées par fin de chemin et la liste
/// des appels reçus. Un couple `(code, corps)` impose aussi le code HTTP.
class _Serveur extends ServeurSimule {
  final Map<String, dynamic> reponses;
  final List<String> appels = [];

  _Serveur(this.reponses);

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    appels.add('${options.method} ${options.uri}');
    for (final MapEntry(:key, :value) in reponses.entries) {
      if (!options.uri.path.endsWith(key)) continue;
      final (code, corps) = value is (int, dynamic) ? value : (200, value);
      return ResponseBody.fromString(jsonEncode(corps), code, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });
    }
    return super.fetch(options, requestStream, cancelFuture);
  }
}
