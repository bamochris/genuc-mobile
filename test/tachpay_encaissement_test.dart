// TachPay — le parcours va jusqu'à la confirmation, et ce qu'il affiche est vrai.
//
// Quatre défauts fermés ici, tous invisibles à la compilation :
//
//   1. Le bandeau « Total dû » montrait un NOMBRE DE LIGNES. Le serveur pose
//      `total = frais.size()` et met la somme dans `montantTotal` ; le client
//      lisait `total`. Un étudiant devant trois frais de 850 USD lisait « 3 ».
//   2. Le NUMÉRO D'ENCAISSEMENT était jeté à la lecture, alors que c'est lui
//      qu'un étudiant recopie pour verser.
//   3. Sans compte d'encaissement publié, le serveur rend une liste d'opérateurs
//      VIDE. L'écran affichait « Aucun opérateur configuré » et plus rien
//      n'était cochable : le bouton « Confirmer et payer » répondait
//      « Choisissez un opérateur » indéfiniment. Impasse — alors que le refus
//      doit venir du serveur, à la confirmation.
//   4. Le bon de paiement se demandait pour les frais dont `reste <= 0`, relus
//      dans le checkout. Or ce contexte ne liste que les dettes ACTIVES : un
//      frais soldé en disparaît. La liste était donc toujours vide, et le reçu
//      n'arrivait jamais.

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genuc_mobile/data/services/tachpay_service.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/paiements/tachpay_flow.dart';

void main() {
  group('Contexte de checkout', () {
    test('le total affiché est un MONTANT, jamais le nombre de frais', () async {
      final service = _service(_Faux({
        '/api/tachpay/etudiant/checkout-context': {
          'data': {'inscriptionId': 7, 'matricule': 'HEC001', 'nom': 'Kabeya', 'prenom': 'Jean'},
          // Le serveur renvoie les deux : `total` compte les lignes,
          // `montantTotal` porte la somme.
          'total': 3,
          'montantTotal': 850.0,
          'frais': [
            {'id': 1, 'libelle': 'Minerval', 'montant': 500, 'reste': 500},
            {'id': 2, 'libelle': 'Laboratoire', 'montant': 200, 'reste': 200},
            {'id': 3, 'libelle': 'Bibliothèque', 'montant': 150, 'reste': 150},
          ],
        },
      }));

      final ctx = await service.checkoutContext();
      expect(ctx.totalDu, '850,00 USD', reason: 'le compte (3) ne doit jamais passer pour un montant');
      expect(ctx.frais.length, 3);
    });

    test('sans montantTotal, la somme des restes fait foi — toujours pas le compte', () async {
      final service = _service(_Faux({
        '/api/tachpay/etudiant/checkout-context': {
          'data': {'inscriptionId': 7},
          'total': 2,
          'frais': [
            {'id': 1, 'libelle': 'Minerval', 'montant': 500, 'reste': 300},
            {'id': 2, 'libelle': 'Laboratoire', 'montant': 200, 'reste': 200},
          ],
        },
      }));

      final ctx = await service.checkoutContext();
      expect(ctx.totalDu, '500,00 USD');
    });
  });

  group('Moyens de paiement', () {
    test('le numéro d’encaissement et l’état de configuration remontent', () async {
      final service = _service(_Faux({
        '/api/universites/42/moyens-paiement': {
          'configure': true,
          'paiementEnLigneActif': true,
          'operateurs': [
            {'code': 'VODACOM', 'libelle': 'M-Pesa (Vodacom)', 'numero': '+243810000000'},
            {'code': 'ORANGE', 'libelle': 'Orange Money'},
          ],
        },
      }));

      final moyens = await service.moyensPaiement('42');
      expect(moyens.configure, isTrue);
      expect(moyens.paiementEnLigneActif, isTrue);
      // Champ absent de la réponse : inconnu, pas « aucun canal ».
      expect(moyens.canauxEnLigne, isNull);
      expect(moyens.paiementEnLigneFerme, isFalse);
      expect(moyens.operateurs.first.numero, '+243810000000');
      expect(moyens.operateurs.first.aUnNumeroDEncaissement, isTrue);
      // Un opérateur listé sans numéro n'est pas un compte d'encaissement.
      expect(moyens.operateurs.last.aUnNumeroDEncaissement, isFalse);
      expect(moyens.sansNumeroDEncaissement, isFalse);
    });

    test('liste vide = aucun compte publié, et ce n’est pas une panne', () async {
      final service = _service(_Faux({
        '/api/universites/42/moyens-paiement': {
          'configure': false,
          'paiementEnLigneActif': false,
          'message': 'Coordonnées de versement non encore configurées par l’université.',
          'operateurs': <dynamic>[],
        },
      }));

      final moyens = await service.moyensPaiement('42');
      expect(moyens.operateurs, isEmpty);
      expect(moyens.sansNumeroDEncaissement, isTrue);
      expect(moyens.configure, isFalse);
    });
  });

  group('L’écran de paiement ne se ferme jamais avant la confirmation', () {
    TachPayEcranPaiement ecranAvec(MoyensPaiement moyens) => TachPayEcranPaiement(
          service: _service(_Faux(const {})),
          contexte: CheckoutContext(
            inscriptionId: 7, matricule: 'HEC001', nomComplet: 'Jean Kabeya',
            universiteId: '42', universiteNom: 'HEC', frais: const [],
          ),
          affectationIds: const [1, 2],
          total: '850,00 USD',
          moyens: moyens,
        );

    test('les quatre opérateurs restent proposés ; seuls les canaux en service sont ouverts', () async {
      final service = _service(_Faux({
        '/api/universites/42/moyens-paiement': {
          'configure': true,
          'paiementEnLigneActif': true,
          'canauxEnLigne': ['AFRIMONEY'],
          'operateurs': [
            {'code': 'VODACOM', 'libelle': 'M-Pesa (Vodacom)', 'numero': '+243810000000'},
            {'code': 'AFRIMONEY', 'libelle': 'AfriMoney', 'numero': '+243900000000'},
          ],
        },
      }));
      final ecran = ecranAvec(await service.moyensPaiement('42'));

      // Mêmes modes dans toutes les universités : masquer un opérateur retirait
      // le choix du mode de paiement de l'écran.
      expect(ecran.operateursProposes.map((o) => o.code),
          ['VODACOM', 'ORANGE', 'AIRTEL', 'AFRIMONEY']);
      expect(ecran.estOuvert('AFRIMONEY'), isTrue);
      // M-Pesa a un numéro publié, mais pas d'encaissement en ligne complet.
      expect(ecran.estOuvert('VODACOM'), isFalse);
      expect(ecran.operateursProposes.last.numero, '+243900000000');
    });

    test('aucun canal ouvert : le choix reste affiché, aucun n’est ouvert, et l’écran le sait', () {
      final ecran = ecranAvec(const MoyensPaiement(
        operateurs: [OperateurMobile(code: 'VODACOM', libelle: 'M-Pesa (Vodacom)', numero: '+243810000000')],
        configure: true,
        paiementEnLigneActif: false,
        canauxEnLigne: [],
      ));
      expect(ecran.operateursProposes, hasLength(4));
      expect(ecran.operateursProposes.any((o) => ecran.estOuvert(o.code)), isFalse);
      expect(ecran.moyens.paiementEnLigneFerme, isTrue);
    });

    testWidgets('confirmer un opérateur pas encore activé refuse ICI, sans appeler le serveur',
        (tester) async {
      final faux = _Faux(const {});
      await tester.pumpWidget(MaterialApp(
        home: TachPayEcranPaiement(
          service: _service(faux),
          contexte: CheckoutContext(
            inscriptionId: 7, matricule: 'HEC001', nomComplet: 'Jean Kabeya',
            telephone: '0990000000',
            universiteId: '42', universiteNom: 'HEC', frais: const [],
          ),
          affectationIds: const [1, 2],
          total: '850,00 USD',
          moyens: const MoyensPaiement(
            operateurs: [], configure: true, paiementEnLigneActif: false, canauxEnLigne: []),
        ),
      ));

      expect(find.text('Orange Money'), findsOneWidget);
      await tester.tap(find.text('Orange Money'));
      await tester.pump();
      final confirmer = find.text('Confirmer et payer');
      await tester.ensureVisible(confirmer);
      await tester.tap(confirmer);
      await tester.pump();

      expect(find.textContaining('n’est pas encore activé par votre établissement.'), findsOneWidget);
      // Le refus renvoie vers le bouton du bon de caisse, juste en dessous.
      expect(find.textContaining('obtenez un bon de caisse ci-dessous'), findsOneWidget);
      expect(faux.appels['/api/tachpay/etudiant/payer-mobile'] ?? 0, 0);
    });

    test('serveur sans la liste des canaux : on propose quand même les quatre connus', () {
      final ecran = ecranAvec(const MoyensPaiement.aucun());
      // Sans cela, plus rien n'était cochable et le parcours s'arrêtait là.
      expect(ecran.operateursProposes, isNotEmpty);
      expect(ecran.operateursProposes.map((o) => o.code),
          containsAll(<String>['VODACOM', 'ORANGE', 'AIRTEL', 'AFRIMONEY']));
      // Les codes doivent être ceux que l'initiation accepte, sinon le serveur
      // répond « OPERATEUR_INCONNU » au lieu du vrai motif.
      for (final o in ecran.operateursProposes) {
        expect(o.code, equals(o.code.toUpperCase()));
      }
    });

    test('opérateur publié : son numéro d’encaissement est repris dans la liste complète', () {
      final ecran = ecranAvec(const MoyensPaiement(
        operateurs: [OperateurMobile(code: 'ORANGE', libelle: 'Orange Money', numero: '+243890000000')],
        configure: true,
        paiementEnLigneActif: true,
      ));
      expect(ecran.operateursProposes.length, 4);
      expect(ecran.operateursProposes.firstWhere((o) => o.code == 'ORANGE').numero, '+243890000000');
    });
  });

  group('Frais écartés par le serveur', () {
    test('ils sont transmis avec leur motif, au lieu de disparaître', () async {
      final service = _service(_Faux({
        '/api/tachpay/etudiant/checkout-context': {
          'data': {'inscriptionId': 7},
          'montantTotal': 300.0,
          'frais': [
            {'id': 1, 'libelle': 'Minerval', 'montant': 300, 'reste': 300},
          ],
          // Le symptôme du terrain : neuf dettes au tableau de bord, trois ici.
          'fraisNonPayables': [
            {'id': 8, 'libelle': 'Frais académique', 'montant': 500, 'reste': 500,
             'motif': 'Ce frais n’a pas d’année académique : l’établissement doit la renseigner.'},
            {'id': 9, 'libelle': 'Frais de laboratoire', 'montant': 120, 'reste': 120,
             'motif': 'Frais de l’année 2025-2026, votre inscription est de 2026-2027.'},
          ],
        },
      }));

      final ctx = await service.checkoutContext();
      expect(ctx.frais.length, 1);
      expect(ctx.nonPayables.length, 2);
      expect(ctx.nonPayables.first.libelle, 'Frais académique');
      expect(ctx.nonPayables.first.reste, 500.0);
      expect(ctx.nonPayables.first.motif, contains('année académique'));
      // Le total à payer ne compte QUE ce qui est payable : additionner les
      // écartés ferait promettre un règlement que le serveur refusera.
      expect(ctx.totalDu, '300,00 USD');
    });

    test('absence de la clé = aucun écarté, pas une erreur', () async {
      final service = _service(_Faux({
        '/api/tachpay/etudiant/checkout-context': {
          'data': {'inscriptionId': 7},
          'montantTotal': 300.0,
          'frais': [{'id': 1, 'libelle': 'Minerval', 'montant': 300, 'reste': 300}],
        },
      }));
      final ctx = await service.checkoutContext();
      expect(ctx.nonPayables, isEmpty);
    });
  });

  group('Bon de paiement', () {
    test('il se demande pour les affectations PAYÉES, transmises par l’écran', () async {
      final faux = _Faux({
        '/api/tachpay/etudiant/bon-paiement': [
          {'numero': 'BON-2026-001', 'montant': 850, 'dateGeneration': '2026-09-13'},
        ],
      });
      final service = _service(faux);

      final bons = await service.genererBon([11, 12]);

      // Le corps porte les IDs du paiement. Les relire dans le checkout ne
      // marche pas : soldés, ils n'y figurent plus.
      expect(faux.dernierCorps, [11, 12]);
      expect(bons.single.numero, 'BON-2026-001');
    });

    testWidgets('le bon de caisse déjà émis est affiché sans en tirer un second', (tester) async {
      // Constaté en production : l'écran de confirmation redemandait le bon à son
      // ouverture. Chaque tap tirait deux bons, et le serveur refusait tout
      // nouveau bon au deuxième essai (quota de trois).
      final faux = _Faux(const {});
      await tester.pumpWidget(MaterialApp(
        home: TachPayEcranConfirmation(
          service: _service(faux),
          reference: null,
          affectationIds: const [11],
          bons: [BonDePaiementInfo(numero: 'UK-BC-2026-000148', montant: 850, dateGeneration: '2026-09-14')],
        ),
      ));
      await tester.pump();

      expect(find.text('Bon UK-BC-2026-000148'), findsOneWidget);
      expect(faux.appels['/api/tachpay/etudiant/bon-paiement'] ?? 0, 0);
    });
  });
}

TachPayService _service(_Faux faux) {
  // Un Dio nu : ni `DioClient` ni `Dependencies` — le second arme un
  // `Timer.periodic` dans `CacheService` qui survivrait au test
  // (cf. portail_shell_test.dart).
  final dio = Dio(BaseOptions(baseUrl: 'http://test.local'))
    ..httpClientAdapter = faux;
  return TachPayService(dio);
}

/// Serveur de substitution : rend la réponse déclarée pour le chemin appelé.
class _Faux implements HttpClientAdapter {
  final Map<String, Object> reponses;
  dynamic dernierCorps;

  /// Nombre d'appels reçus par chemin.
  final Map<String, int> appels = {};

  _Faux(this.reponses);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    appels.update(options.uri.path, (n) => n + 1, ifAbsent: () => 1);
    dernierCorps =
        options.data is String ? jsonDecode(options.data as String) : options.data;
    final corps = reponses[options.uri.path];
    if (corps == null) {
      return ResponseBody.fromString('{"erreur":"chemin non prévu par le test"}', 404,
          headers: {Headers.contentTypeHeader: ['application/json']});
    }
    return ResponseBody.fromString(jsonEncode(corps), 200,
        headers: {Headers.contentTypeHeader: ['application/json']});
  }
}
