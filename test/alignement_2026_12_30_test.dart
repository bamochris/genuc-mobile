import 'package:genuc_mobile/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genuc_mobile/core/utils/calendrier_academique.dart';
import 'package:genuc_mobile/data/models/etudiant/paiement.dart';
import 'package:genuc_mobile/data/services/appel_api.dart';
import 'package:genuc_mobile/data/services/professeur_pedagogie_service.dart';
import 'package:genuc_mobile/domain/entities/login_result.dart';
import 'package:genuc_mobile/domain/entities/user.dart';
import 'package:genuc_mobile/domain/repositories/auth_repository.dart';
import 'package:genuc_mobile/presentation/providers/auth_provider.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/dashboard/etudiant_dashboard_screen.dart';
import 'package:genuc_mobile/presentation/screens/etudiant/paiements/remboursement_screen.dart';

/// Règles reprises du portail web le 30/12/2026.
void main() {
  group('Calendrier académique', () {
    const calendrier = Fiche({
      'annee': {
        'dateDebut': '2026-10-15',
        'dateFin': '2027-07-31',
        'debutSemestre2': '2027-03-01',
      },
      'evenements': [
        {
          'titre': 'Congé de Noël',
          'dateDebut': '2026-12-20',
          'dateFin': '2027-01-04',
          'suspendCours': true,
        },
        {
          'titre': 'Réunion',
          'dateDebut': '2026-11-10',
          'dateFin': '2026-11-10',
          'suspendCours': false,
        },
      ],
    });

    test('un congé suspend les cours, bornes comprises', () {
      expect(suspensionDuJour(calendrier, DateTime(2026, 12, 20)),
          'Congé de Noël');
      expect(
          suspensionDuJour(calendrier, DateTime(2027, 1, 4)), 'Congé de Noël');
      expect(suspensionDuJour(calendrier, DateTime(2027, 1, 5)), isNull);
      expect(suspensionDuJour(calendrier, DateTime(2026, 11, 10)), isNull);
    });

    test('hors de l\'année académique, pas de cours', () {
      expect(suspensionDuJour(calendrier, DateTime(2026, 10, 1)),
          contains('Rentrée'));
      expect(suspensionDuJour(calendrier, DateTime(2027, 8, 1)), isNotNull);
    });

    test('un créneau suit son semestre', () {
      final novembre = DateTime(2026, 11, 3);
      final avril = DateTime(2027, 4, 6);
      expect(creneauALieu(calendrier, 'S1', novembre), isTrue);
      expect(creneauALieu(calendrier, 'S2', novembre), isFalse);
      expect(creneauALieu(calendrier, 'S2', avril), isTrue);
      expect(creneauALieu(calendrier, 'ANNUEL', avril), isTrue);
      expect(creneauALieu(calendrier, '', avril), isTrue);
    });
  });

  test('remboursables : espèces validées, sans demande en cours', () {
    Paiement paiement(int id, String mode, String statut) => Paiement.fromJson(
        {'id': id, 'montant': 10, 'modePaiement': mode, 'statut': statut});
    final libres = paiementsRemboursables(
      [
        paiement(1, 'ESPECES', 'VALIDE'),
        paiement(2, 'ESPECES', 'EN_ATTENTE'),
        paiement(3, 'MPESA', 'VALIDE'),
        paiement(4, 'ESPECES', 'VALIDE'),
        paiement(5, 'ESPECES', 'VALIDE'),
      ],
      const [
        Fiche({'paiementId': 4, 'statut': 'DEMANDE'}),
        Fiche({'paiementId': 5, 'statut': 'REJETE'}),
      ],
    );
    expect(libres.map((p) => p.id), [1, 5]);
  });

  test('accueil : la dette datée la plus proche, soldées écartées', () {
    FraisAcademique frais(String date, double reste) =>
        FraisAcademique.fromJson({
          'libelle': 'Tranche $date',
          'dateEcheance': date,
          'montant': 100,
          'montantPaye': 100 - reste,
          'reste': reste,
        });
    expect(
      prochaineEcheance([
        frais('2027-03-01', 50),
        frais('2026-12-01', 0),
        frais('2027-01-15', 20),
      ])?.dateEcheance,
      '2027-01-15',
    );
    expect(prochaineEcheance(const []), isNull);
  });

  test('barèmes : seule la pondération la plus récente d\'un cours compte', () {
    final marques = marquerDoublons(const [
      Fiche({'id': 1, 'coursId': 7, 'modifieLe': '2026-10-01T10:00:00'}),
      Fiche({'id': 2, 'coursId': 7, 'modifieLe': '2026-11-01T10:00:00'}),
      Fiche({'id': 3, 'coursId': 8}),
      Fiche({'id': 4}),
      Fiche({'id': 5}),
    ]);
    expect(marques.map((b) => b.booleen('doublon')),
        [true, false, false, false, false]);
  });

  test('2FA imposée : pas de session, activation, retour à la connexion',
      () async {
    final auth = AuthProvider(_Depot());
    expect(await auth.login(identifiant: 'a', password: 'b'), isFalse);
    expect(auth.enrolementRequis, isTrue);
    expect(auth.isAuthenticated, isFalse);
    expect(auth.error, isNull);

    expect(await auth.confirmerEnrolement2fa('123456'), 'jeton-1/123456');
    auth.annulerMfa();
    expect(auth.enrolementRequis, isFalse);
  });

  test('un code de secours consommé redemande l\'activation', () async {
    final auth = AuthProvider(_Depot(secondFacteur: true));
    await auth.login(identifiant: 'a', password: 'b');
    expect(auth.mfaRequired, isTrue);
    await auth.verifyMfa('abcd-abcd-abcd-abcd');
    expect(auth.mfaRequired, isFalse);
    expect(auth.enrolementRequis, isTrue);
  });

  test('les heures du serveur perdent leurs secondes', () {
    expect(sansSecondes('16:00:00\n18:00:00'), '16:00\n18:00');
    expect(sansSecondes('16:00'), '16:00');
  });
}

class _Depot implements AuthRepository {
  final bool secondFacteur;

  _Depot({this.secondFacteur = false});

  @override
  Future<LoginResult> login({
    required String identifiant,
    required String password,
  }) async =>
      secondFacteur
          ? const LoginMfaRequired('defi')
          : const LoginEnrolementRequis('jeton-1');

  @override
  Future<LoginResult> verifyMfaAndLogin({
    required String mfaChallengeToken,
    required String code,
  }) async =>
      const LoginEnrolementRequis('jeton-2');

  @override
  Future<String> confirmerEnrolement2fa(String jeton, String code) async =>
      '$jeton/$code';

  @override
  Future<User?> restaurerSession() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
