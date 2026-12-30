import 'dart:collection';

import 'package:dio/dio.dart';

import '../../core/constants/api_endpoints.dart';
import '../../core/errors/api_exception.dart';
import '../../domain/entities/user.dart';
import '../../core/utils/fichiers.dart';
import 'appel_api.dart';
import 'fichiers_prives.dart';

/// Toutes les routes du portail étudiant hors dashboard / profil / cours /
/// notes / frais (couverts par `EtudiantService`).
///
/// Chemins relevés page par page dans `genuc-frontend/src/pages/etudiant/**`.
/// Attention à l'ordre des segments : `EtudiantPortalController` porte
/// l'identifiant d'inscription APRÈS la ressource pour `dashboard` et `profil`,
/// AVANT pour tout le reste.
class EtudiantAcademiqueService extends ServiceApi {
  EtudiantAcademiqueService(super.client);

  // ─── Emploi du temps, présences, examens ───────────────────

  /// Semaine type de l'inscription, éventuellement restreinte à un semestre.
  ///
  /// [semestre] vaut `S1`, `S2` ou `ANNUEL` — les valeurs de l'énumération
  /// serveur introduite par la V66. Nul, le serveur rend toute l'année.
  ///
  /// Le filtre est INCLUSIF côté serveur (`Semestre.concerne`) : demander `S1`
  /// rend les créneaux de S1, les créneaux annuels ET ceux sans semestre
  /// déclaré. Un cours porté sur l'année figure aux deux semestres, et les
  /// grilles antérieures à la V66 ne disparaissent de l'écran de personne.
  Future<List<Fiche>> horaire(String inscriptionId, {String? semestre}) =>
      listeDe(
        ApiEndpoints.etudiantHoraire(inscriptionId),
        parametres: (semestre == null || semestre.isEmpty)
            ? null
            : {'semestre': semestre},
        contexte: 'Votre horaire n\'a pas pu être chargé.',
      );

  Future<List<Fiche>> presences(String inscriptionId) => listeDe(
        ApiEndpoints.etudiantPresences(inscriptionId),
        contexte: 'Vos présences n\'ont pas pu être chargées.',
      );

  /// L'étudiant MOTIVE son absence — il ne l'excuse pas.
  ///
  /// Ce service n'exposait rien de tel, et le commentaire qui l'expliquait
  /// avait raison : `PATCH /{id}/justifier` est gardé
  /// `hasAnyRole('PROFESSEUR','CHEF_DEPARTEMENT','ADMIN_UNIVERSITE')`, et le
  /// portail web l'appelait pourtant depuis sa page étudiant — 403 à chaque
  /// fois, après avoir imposé la saisie d'un motif que le serveur ne lisait
  /// dans aucun paramètre.
  ///
  /// Le serveur distingue les deux gestes depuis le 03/09/2026 : ici `justifie`
  /// reste faux, seul l'enseignant tranche. Voir
  /// `ProfesseurPedagogieService.justifierPresence` pour le second geste.
  Future<Fiche> motiverAbsence(String presenceId, String motif) => poster(
        ApiEndpoints.presenceJustification(presenceId),
        corps: {'motif': motif},
        contexte: 'Le motif n\'a pas pu être enregistré.',
      );

  Future<List<Fiche>> examens(String inscriptionId) =>
      listeDe(ApiEndpoints.etudiantExamens(inscriptionId));

  Future<List<Fiche>> evenements(String inscriptionId) =>
      listeDe(ApiEndpoints.etudiantEvenements(inscriptionId));

  // ─── Résultats, bulletins, parcours ────────────────────────

  Future<List<String>> anneesDisponibles(String inscriptionId) async {
    final fiches = await listeDe(
      ApiEndpoints.etudiantAnneesDisponibles(inscriptionId),
    );
    // La route rend soit des chaînes, soit des objets `{annee: ...}`.
    //
    // Dédoublonné, et ce n'est pas une précaution de style : la liste alimente
    // un `DropdownButtonFormField`, qui EXIGE une valeur unique et lève une
    // assertion — écran blanc — dès que deux entrées se répètent. Or rien ne
    // garantit l'unicité côté serveur : la route dérive les années des
    // inscriptions, et un étudiant réinscrit la même année en rend deux.
    // `LinkedHashSet` préserve l'ordre du serveur, qui porte du sens (la plus
    // récente d'abord, choisie par défaut).
    return LinkedHashSet<String>.from(
      fiches
          .map((f) => f.texte('annee', alias: const ['libelle', 'valeur']))
          .where((a) => a.isNotEmpty),
    ).toList();
  }

  Future<List<Fiche>> bulletins(String inscriptionId, {String? annee}) => listeDe(
        ApiEndpoints.etudiantBulletins(inscriptionId),
        parametres: annee != null ? {'annee': annee} : null,
        contexte: 'Vos relevés n\'ont pas pu être chargés.',
      );

  /// UE en dette : à valider avant la fin du cycle.
  Future<List<Fiche>> dettesUe(String inscriptionId) =>
      listeDe(ApiEndpoints.deliberationDettes(inscriptionId));

  Future<Fiche> deliberation(String inscriptionId, String annee) =>
      ficheDe(ApiEndpoints.deliberationEtudiant(inscriptionId, annee));

  Future<List<int>> telechargerDeliberation(String annee) => octetsDe(
        ApiEndpoints.deliberationEtudiantPdf,
        parametres: {'anneeAcademique': annee},
        contexte: 'Le PDF de délibération n\'a pas pu être téléchargé.',
      );

  Future<List<int>> telechargerReleve(String inscriptionId, {String? annee}) =>
      octetsDe(
        ApiEndpoints.etudiantReleveTelecharger(inscriptionId),
        parametres: annee != null ? {'annee': annee} : null,
        contexte: 'Le relevé n\'a pas pu être téléchargé.',
      );

  Future<Fiche> parcours(String inscriptionId) => ficheDe(
        ApiEndpoints.etudiantParcours(inscriptionId),
        contexte: 'Votre parcours n\'a pas pu être chargé.',
      );

  /// Cours que le jury renvoie en seconde session ; vide s'il n'y en a pas.
  Future<List<Fiche>> coursARepasser(String inscriptionId, String annee) =>
      listeDe(ApiEndpoints.deliberationCoursARepasser(inscriptionId, annee));

  /// Résultats semestriels proclamés avant la délibération de fin d'année.
  Future<List<Fiche>> resultatsSemestriels(String inscriptionId) =>
      listeDe(ApiEndpoints.deliberationSemestres(inscriptionId));

  Future<List<Fiche>> recours(String utilisateurId) => listeDe(
        ApiEndpoints.etudiantRecours(utilisateurId),
        contexte: 'Vos recours n\'ont pas pu être chargés.',
      );

  /// Le délai de 72 heures : le serveur seul dit s'il est ouvert.
  Future<Fiche> ouvertureRecours(String utilisateurId) =>
      ficheDe(ApiEndpoints.etudiantRecoursOuverture(utilisateurId));

  Future<Fiche> introduireRecours(
    String utilisateurId, {
    required String type,
    required String coursId,
    required String description,
    FichierChoisi? pieceJointe,
  }) async =>
      poster(
        ApiEndpoints.etudiantRecours(utilisateurId),
        corps: FormData.fromMap({
          'type': type,
          'coursId': coursId,
          'description': description,
          if (pieceJointe != null) 'pieceJointe': await _joindre(pieceJointe),
        }),
        contexte: 'Le recours n\'a pas pu être introduit.',
      );

  static Future<MultipartFile> _joindre(FichierChoisi f) =>
      MultipartFile.fromFile(f.chemin, filename: f.nom);

  /// Cours de l'étudiant vus depuis son identifiant UTILISATEUR (et non son
  /// inscription) : c'est la route qu'appelle le formulaire de recours pour
  /// remplir sa liste déroulante.
  Future<List<Fiche>> coursParUtilisateur(String utilisateurId) =>
      listeDe(ApiEndpoints.etudiantCoursParUtilisateur(utilisateurId));

  // ─── Travaux, TFC, stages ──────────────────────────────────

  /// Les travaux et devoirs de l'étudiant.
  ///
  /// `TravauxService.mesTravaux` rend un OBJET — `{travaux: […], coursList:
  /// […]}` — et non un tableau. `listeDe` ne reconnaît que les enveloppes
  /// `content`, `items`, `resultats` et `liste` : la clé `travaux` ne lui
  /// disait rien, et il rendait donc une liste vide, sans erreur. L'écran
  /// « Travaux et devoirs » a annoncé « aucun travail demandé » à tout le
  /// monde depuis qu'il existe.
  Future<List<Fiche>> travaux(String inscriptionId) async {
    final reponse = await ficheDe(
      ApiEndpoints.etudiantTravaux(inscriptionId),
      contexte: 'Vos travaux n\'ont pas pu être chargés.',
    );
    return reponse.liste('travaux');
  }

  Future<Fiche> soumettreTravail({
    required String inscriptionId,
    required String travailId,
    required String cheminFichier,
    required String nomFichier,
    String? commentaire,
  }) async {
    final formulaire = FormData.fromMap({
      'travailId': travailId,
      'inscriptionId': inscriptionId,
      'commentaire': ?commentaire,
      'fichier': await MultipartFile.fromFile(
        cheminFichier,
        filename: nomFichier,
      ),
    });

    return poster(
      ApiEndpoints.travauxSoumettre,
      corps: formulaire,
      contexte: 'Votre travail n\'a pas pu être déposé.',
    );
  }

  /// `{tfc: {…}, chapitres: […], commentaires: […]}`, ou une fiche vide tant
  /// qu'aucun sujet n'est attribué (le serveur répond alors 404).
  Future<Fiche> tfc(String inscriptionId) => _videSi404(ficheDe(
        ApiEndpoints.etudiantTfc(inscriptionId),
        contexte: 'Votre travail de fin de cycle n\'a pas pu être chargé.',
      ));

  static Future<Fiche> _videSi404(Future<Fiche> lecture) async {
    try {
      return await lecture;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return const Fiche({});
      rethrow;
    }
  }

  /// `{niveau, cycle, travail, finDeCycle}` ; `travail` est nul pour une année
  /// sans travail de fin de cycle.
  Future<Fiche> niveau(String inscriptionId) =>
      ficheDe(ApiEndpoints.etudiantNiveau(inscriptionId));

  Future<Fiche> deposerChapitre({
    required String inscriptionId,
    required String chapitreId,
    required FichierChoisi fichier,
  }) async =>
      poster(
        ApiEndpoints.etudiantTfcDepot(inscriptionId),
        corps: FormData.fromMap({
          'chapitreId': chapitreId,
          'fichier': await _joindre(fichier),
        }),
        contexte: 'Le dépôt du chapitre a échoué.',
      );

  /// Vide tant que l'étudiant n'a pas déclaré de stage (404 du serveur).
  Future<Fiche> stage(String inscriptionId) => _videSi404(ficheDe(
        ApiEndpoints.etudiantStage(inscriptionId),
        contexte: 'Votre stage n\'a pas pu être chargé.',
      ));

  Future<Fiche> declarerStage(
    String inscriptionId,
    Map<String, dynamic> valeurs,
  ) async {
    final convention = valeurs['convention'];
    return poster(
      ApiEndpoints.etudiantStage(inscriptionId),
      corps: FormData.fromMap({
        for (final e in valeurs.entries)
          if (e.key != 'convention' && e.value != null) e.key: e.value,
        if (convention is FichierChoisi)
          'convention': await _joindre(convention),
      }),
      contexte: 'Votre stage n\'a pas pu être enregistré.',
    );
  }

  Future<List<Fiche>> offresStages() => listeDe(ApiEndpoints.stagesOffres);

  Future<Fiche> postulerStage(String offreId, String inscriptionId) => poster(
        ApiEndpoints.stagesPostuler(offreId),
        corps: {'inscriptionId': int.tryParse(inscriptionId)},
        contexte: 'Votre candidature n\'a pas pu être envoyée.',
      );

  Future<Fiche> deposerRapportStage({
    required String inscriptionId,
    required String stageId,
    required FichierChoisi fichier,
  }) async =>
      poster(
        ApiEndpoints.etudiantStageRapport(inscriptionId),
        corps: FormData.fromMap({
          'stageId': stageId,
          'rapport': await _joindre(fichier),
        }),
        contexte: 'Le rapport de stage n\'a pas pu être déposé.',
      );

  /// Situation de réinscription : `{etat, promotion, filiere, annee, frais}`.
  Future<Fiche> reinscription(String inscriptionId) => ficheDe(
        ApiEndpoints.etudiantReinscription(inscriptionId),
        contexte: 'Votre réinscription n\'a pas pu être chargée.',
      );

  /// Heures de la vacation, ou une fiche vide si l'établissement ne les a pas
  /// fixées.
  Future<Fiche> plageHoraire(String inscriptionId) =>
      ficheDe(ApiEndpoints.etudiantPlageHoraire(inscriptionId));

  // ─── Évaluation des enseignants ────────────────────────────

  // Le backend n'expose pas de route « évaluations à faire » : seul
  // `/api/evaluations/mes-evaluations` existe (encore un stub qui rend une
  // liste vide). On le consomme pour ne plus viser une route inexistante ;
  // l'écran affiche l'état vide tant que le module d'évaluation n'est pas
  // implémenté côté serveur.
  Future<List<Fiche>> evaluationsAFaire(String inscriptionId) => mesEvaluations();

  Future<List<Fiche>> mesEvaluations() =>
      listeDe(ApiEndpoints.mesEvaluations);

  Future<Fiche> soumettreEvaluation(Map<String, dynamic> donnees) => poster(
        ApiEndpoints.evaluationSoumettre,
        corps: donnees,
        contexte: 'Votre évaluation n\'a pas pu être envoyée.',
      );

  // ─── Documents officiels et attestations ───────────────────

  Future<List<Fiche>> documentsOfficiels(String inscriptionId) => listeDe(
        ApiEndpoints.etudiantDocuments(inscriptionId),
        contexte: 'Vos documents n\'ont pas pu être chargés.',
      );

  Future<Fiche> demanderDocument(String inscriptionId, String type) => poster(
        ApiEndpoints.etudiantDocumentDemander(inscriptionId),
        corps: {'type': type},
      );

  /// Produit le PDF d'un document officiel et rend ses octets.
  ///
  /// La route est un `POST` portant `{type}` dans le CORPS. L'appel partait en
  /// `GET` avec le type en paramètre d'URL : le serveur ne porte aucun `GET`
  /// sur ce chemin, l'écran n'a donc jamais téléchargé un seul document — le
  /// 405 s'affichant sous le libellé générique « Téléchargement impossible ».
  Future<List<int>> genererDocument(String inscriptionId, String type) =>
      octetsPostes(
        ApiEndpoints.etudiantDocumentGenerer(inscriptionId),
        corps: {'type': type},
        contexte: 'Ce document n\'a pas pu être généré.',
      );

  Future<List<Fiche>> attestations(String inscriptionId) =>
      listeDe(ApiEndpoints.attestationsEtudiant(inscriptionId));

  Future<Fiche> demanderAttestation(Map<String, dynamic> donnees) => poster(
        ApiEndpoints.attestationDemander,
        corps: donnees,
        contexte: 'La demande d\'attestation a échoué.',
      );

  Future<List<int>> attestationPdf(String id) =>
      octetsDe(ApiEndpoints.attestationPdf(id));

  Future<List<Fiche>> documentsPersonnels(String inscriptionId) =>
      listeDe(ApiEndpoints.documentsInscription(inscriptionId));

  /// Les pièces exigées de l'étudiant connecté.
  ///
  /// Chaque fiche porte `cle`, `libelle`, `groupe`, `obligatoire` et
  /// `typeEtudiant` — cette dernière étant la nature sous laquelle la pièce se
  /// dépose. C'est le SERVEUR qui traduit : l'application ne redéduit pas la
  /// correspondance, sous peine d'entretenir un vocabulaire de plus.
  Future<List<Fiche>> piecesExigees() => listeDe(
        ApiEndpoints.documentsRequisEtudiant,
        contexte: 'Les pièces demandées n\'ont pas pu être chargées.',
      );

  Future<Fiche> televerserDocument({
    required String inscriptionId,
    required String type,
    required String cheminFichier,
    required String nomFichier,
  }) async {
    // Trois défauts empilés jusqu'au 03/09/2026, chacun suffisant :
    //   - `documentsUpload` est la route de l'ADMINISTRATION ;
    //   - elle attend un `etudiantId`, pas un `inscriptionId` ;
    //   - et le fichier s'y nomme `file`, pas `fichier`.
    // La route ci-dessous porte l'inscription dans le chemin et résout
    // l'étudiant côté serveur : il n'y a plus rien à deviner.
    final formulaire = FormData.fromMap({
      'type': type,
      'file': await MultipartFile.fromFile(
        cheminFichier,
        filename: nomFichier,
      ),
    });

    return poster(
      ApiEndpoints.documentsInscription(inscriptionId),
      corps: formulaire,
      contexte: 'Le document n\'a pas pu être envoyé.',
    );
  }

  Future<void> supprimerDocument(String id) =>
      supprimer(ApiEndpoints.document(id));

  /// Supports deposes par l'enseignant sur un cours.
  ///
  /// Ouvert a tout compte de l'etablissement : c'est le meme endpoint que le
  /// portail professeur, en lecture.
  Future<List<Fiche>> supportsDuCours(String coursId) => listeDe(
        ApiEndpoints.coursSupports(coursId),
        contexte: 'Les supports de ce cours n\'ont pas pu être chargés.',
      );

  /// Les supports de TOUS les cours que l'étudiant suit, cours par cours.
  ///
  /// Chaque fiche porte `coursId`, `coursTitre`, `coursCode`,
  /// `professeurNom`, la liste `seances` (les créneaux de l'horaire où ce
  /// support servira) et la liste `supports`.
  ///
  /// Le serveur part de l'emploi du temps de l'inscription, déjà cloisonné par
  /// filière, promotion et vacation — et non du catalogue des cours publiés en
  /// ligne, qui ne contient presque jamais les cours réellement suivis.
  ///
  /// [semestre] vaut `S1` ou `S2` ; nul, toute l'année est rendue.
  Future<List<Fiche>> supportsDeMesCours(
    String inscriptionId, {
    String? semestre,
  }) =>
      listeDe(
        ApiEndpoints.etudiantSupports(inscriptionId),
        parametres: (semestre == null || semestre.isEmpty)
            ? null
            : {'semestre': semestre},
        contexte: 'Vos supports de cours n\'ont pas pu être chargés.',
      );

  Future<Fiche> carteEtudiant(String inscriptionId) => ficheDe(
        ApiEndpoints.carteEtudiantDonnees(inscriptionId),
        contexte: 'Votre carte étudiant n\'a pas pu être chargée.',
      );

  /// Image de la carte, identique au PDF.
  Future<List<int>> apercuCarte(String inscriptionId) =>
      octetsDe('${ApiEndpoints.carteEtudiantDe(inscriptionId)}/apercu');

  Future<List<int>> cartePdf(String inscriptionId) => octetsDe(
        ApiEndpoints.carteEtudiantDe(inscriptionId),
        contexte: 'Votre carte n\'a pas pu être téléchargée.',
      );

  /// Photo passeport déposée, ou `null`.
  Future<List<int>?> photoPasseport() async {
    final photos = await ficheDe(ApiEndpoints.mesPhotos);
    final chemin = photos.texte('photoPasseport');
    return chemin.isEmpty ? null : octetsDe(cheminApiFichier(chemin));
  }

  /// Le serveur contrôle l'image et dit pourquoi il la refuse.
  Future<void> deposerPhotoPasseport(String chemin, String nom) async =>
      poster(
        ApiEndpoints.photo,
        parametres: {'type': 'passeport'},
        corps: FormData.fromMap({
          'fichier': await MultipartFile.fromFile(chemin, filename: nom),
        }),
        contexte: 'La photo n\'a pas pu être enregistrée.',
      );

  // ─── Démarches académiques ─────────────────────────────────

  Future<Fiche> demande(String id) => ficheDe(
        ApiEndpoints.demande(id),
        contexte: 'Cette demande n\'a pas pu être chargée.',
      );

  Future<List<Fiche>> piecesDemande(String id) => listeDe(
        ApiEndpoints.demandePiecesJointes(id),
        contexte: 'Les pièces jointes n\'ont pas pu être chargées.',
      );

  Future<List<Fiche>> mesDemandes() => listeDe(
        ApiEndpoints.mesDemandesAcademiques,
        contexte: 'Vos demandes n\'ont pas pu être chargées.',
      );

  Future<Fiche> creerDemande(Map<String, dynamic> donnees) => poster(
        ApiEndpoints.demandesAcademiques,
        corps: donnees,
        contexte: 'La demande n\'a pas pu être créée.',
      );

  Future<Fiche> soumettreDemande(String demandeId) =>
      poster(ApiEndpoints.demandeSoumettre(demandeId));

  Future<void> annulerDemande(String demandeId) =>
      supprimer(ApiEndpoints.demande(demandeId));

  Future<Fiche> joindreADemande(String demandeId, FichierChoisi fichier) async =>
      poster(
        ApiEndpoints.demandePiecesJointes(demandeId),
        corps: FormData.fromMap({
          'typePiece': 'AUTRE',
          'fichier': await _joindre(fichier),
        }),
        contexte: 'La pièce jointe n\'a pas pu être envoyée.',
      );

  /// Les demandes de transfert de l'étudiant connecté.
  ///
  /// `/mon-dossier` et non `/demandes` : la seconde est réservée aux rôles
  /// d'instruction et répondait 403 à tout étudiant. La réponse est une page
  /// Spring enveloppée dans `ApiResponse` — `listeDe` déballe les deux.
  Future<List<Fiche>> mesTransferts() => listeDe(
        ApiEndpoints.transfertsMonDossier,
        contexte: 'Vos demandes de transfert n\'ont pas pu être chargées.',
      );

  Future<Fiche> demanderTransfert(Map<String, dynamic> donnees) => poster(
        ApiEndpoints.transferts,
        corps: donnees,
        contexte: 'La demande de transfert n\'a pas pu être créée.',
      );

  /// Fait passer un brouillon (`BOUCHE`) à l'état `SOUMIS`.
  ///
  /// Sans cette étape la demande reste un brouillon que personne n'instruit :
  /// la création ne fait que l'ouvrir — `TransfertService` journalise
  /// « Demande créée en brouillon » et n'autorise ensuite que deux
  /// opérations, la soumission et la suppression.
  Future<Fiche> soumettreTransfert(String id) => poster(
        ApiEndpoints.transfertSoumettre(id),
        contexte: 'La demande n\'a pas pu être soumise.',
      );

  Future<Fiche> suiviTransfert(String id) =>
      ficheDe(ApiEndpoints.transfertSuivi(id));

  /// Retire un brouillon. Le serveur refuse toute demande déjà soumise —
  /// « Seule une demande en brouillon peut être supprimée ».
  Future<void> supprimerTransfert(String id) => supprimer(
        ApiEndpoints.transfertSuivi(id),
        contexte: 'La demande n\'a pas pu être supprimée.',
      );

  /// Dossier d'inscription complet — porte `etudiantId` et `universiteId`,
  /// que la session ne connaît pas (cf. `ApiEndpoints.inscription`).
  Future<Fiche> inscription(String inscriptionId) => ficheDe(
        ApiEndpoints.inscription(inscriptionId),
        contexte: 'Votre dossier d\'inscription n\'a pas pu être lu.',
      );

  /// Les vacations de l'étudiant, une ligne par inscription.
  Future<List<Fiche>> mesVacations(String etudiantId) =>
      listeDe(ApiEndpoints.vacationsInscriptionsEtudiant(etudiantId));

  /// `{total, enAttente, execute, rejete, …, demandes: […]}`.
  Future<Fiche> remboursements(String etudiantId) => ficheDe(
        ApiEndpoints.remboursementsEtudiant(etudiantId),
        contexte: 'Vos remboursements n\'ont pas pu être chargés.',
      );

  Future<List<Fiche>> equivalences(String utilisateurId) =>
      listeDe(ApiEndpoints.equivalencesEtudiant(utilisateurId));

  /// Dépôt d'une demande d'équivalence. Le backend attend un
  /// `multipart/form-data` portant `userId`, `universiteId`, les coordonnées du
  /// diplôme d'origine et le fichier `diplome` (obligatoire).
  Future<Fiche> demanderEquivalence(Map<String, dynamic> donnees) async {
    final diplome = donnees['diplome'];
    if (diplome is! FichierChoisi) {
      throw ArgumentError('Le diplôme scanné est requis.');
    }
    final formulaire = FormData.fromMap({
      'userId': donnees['userId'],
      'universiteId': donnees['universiteId'],
      'etablissementOrigine': donnees['etablissementOrigine'],
      'paysOrigine': donnees['paysOrigine'],
      'diplomeObtenu': donnees['diplomeObtenu'],
      if (donnees['domaineEtude'] != null)
        'domaineEtude': donnees['domaineEtude'],
      if (donnees['anneeObtention'] != null)
        'anneeObtention': donnees['anneeObtention'],
      if (donnees['niveauDemande'] != null)
        'niveauDemande': donnees['niveauDemande'],
      'diplome': await MultipartFile.fromFile(
        diplome.chemin,
        filename: diplome.nom,
      ),
    });
    return poster(
      ApiEndpoints.equivalences,
      corps: formulaire,
      contexte: 'La demande d\'équivalence n\'a pas pu être déposée.',
    );
  }

  /// Annule une demande d'équivalence encore en attente.
  ///
  /// Le `userId` que cet appel transmettait est retiré. Le serveur le lisait en
  /// paramètre de requête et le comparait au propriétaire de la demande : les
  /// DEUX membres venaient donc de l'appelant, et la comparaison réussissait
  /// dès qu'il désignait correctement sa victime — un contrôle qui n'en était
  /// pas un. Depuis le 03/09/2026, l'acteur est lu dans le jeton.
  Future<void> annulerEquivalence(String id) =>
      supprimer(ApiEndpoints.equivalence(id));

  // ─── Dossier social et bourse ──────────────────────────────

  /// Numéro de dossier étudiant, lu sur l'inscription si la session ouverte
  /// avant la mise à jour ne le porte pas.
  Future<String> etudiantIdDe(User? user) async {
    final connu = user?.etudiantId ?? '';
    if (connu.isNotEmpty) return connu;
    final id = (await inscription(user?.inscriptionId ?? '')).texte('etudiantId');
    if (id.isEmpty) {
      throw const ApiException(
        'Votre compte n\'est rattaché à aucun dossier étudiant.',
      );
    }
    return id;
  }

  /// UN dossier par étudiant ; vide tant qu'il n'en a pas (404 du serveur).
  Future<Fiche> dossierSocial(String etudiantId) => _videSi404(ficheDe(
        ApiEndpoints.socialDossiersEtudiant(etudiantId),
        contexte: 'Votre dossier social n\'a pas pu être chargé.',
      ));

  Future<Fiche> deposerDossierSocial(
    Map<String, dynamic> donnees, {
    required String etudiantId,
    required String inscriptionId,
  }) =>
      poster(
        ApiEndpoints.socialDossiers,
        corps: donnees,
        parametres: {'etudiantId': etudiantId, 'inscriptionId': inscriptionId},
        contexte: 'Le dossier social n\'a pas pu être déposé.',
      );

  Future<Fiche> majDossierSocial(String id, Map<String, dynamic> donnees) =>
      mettreAJour(ApiEndpoints.socialDossier(id), corps: donnees);

  Future<Fiche> simulerBourse(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.socialCalculBourse, corps: donnees);

  // ─── Vie universitaire ─────────────────────────────────────

  Future<List<Fiche>> clubs(String universiteId) =>
      listeDe(ApiEndpoints.clubs(universiteId));

  Future<List<Fiche>> mesClubs(String inscriptionId) =>
      listeDe(ApiEndpoints.clubsEtudiant(inscriptionId));

  Future<List<Fiche>> evenementsCampus(String universiteId) =>
      listeDe(ApiEndpoints.evenementsCampus(universiteId));

  Future<Fiche> rejoindreClub(String clubId) =>
      poster(ApiEndpoints.clubRejoindre(clubId));

  // `DELETE /api/vie-universitaire/clubs/{id}/quitter` : le contrôleur expose
  // bien un DELETE, pas un POST.
  Future<void> quitterClub(String clubId) =>
      supprimer(ApiEndpoints.clubQuitter(clubId));

  Future<Fiche> sInscrireEvenement(String eventId) =>
      poster(ApiEndpoints.evenementInscrire(eventId));

  // ─── Jobs universitaires ───────────────────────────────────

  Future<List<Fiche>> offresEmploi(String etudiantId) => listeDe(
        ApiEndpoints.emploiOffres,
        parametres: {'etudiantId': etudiantId},
      );

  Future<Fiche> postulerEmploi(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.emploiCandidature, corps: donnees);

  Future<List<Fiche>> mesCandidatures(String etudiantId) =>
      listeDe(ApiEndpoints.emploiCandidaturesEtudiant(etudiantId));

  Future<List<Fiche>> mesContratsEtudiant(String etudiantId) =>
      listeDe(ApiEndpoints.emploiMesContrats(etudiantId));

  Future<List<Fiche>> mesHeures(String etudiantId, String mois) => listeDe(
        ApiEndpoints.emploiMesHeures(etudiantId),
        parametres: {'mois': mois},
      );

  // ─── Paramètres et dossier d'inscription ───────────────────

  Future<Fiche> preferences(String inscriptionId) =>
      ficheDe(ApiEndpoints.etudiantPreferences(inscriptionId));

  Future<Fiche> majPreferences(String inscriptionId, Map<String, dynamic> valeurs) =>
      mettreAJour(
        ApiEndpoints.etudiantPreferences(inscriptionId),
        corps: valeurs,
        contexte: 'Vos préférences n\'ont pas pu être enregistrées.',
      );

  Future<Fiche> monDossier() => ficheDe(ApiEndpoints.monDossier);

  Future<Fiche> deposerPieceDossier({
    required String type,
    required String cheminFichier,
    required String nomFichier,
  }) async {
    final formulaire = FormData.fromMap({
      'type': type,
      'fichier': await MultipartFile.fromFile(
        cheminFichier,
        filename: nomFichier,
      ),
    });

    return poster(
      ApiEndpoints.monDossierDocuments,
      corps: formulaire,
      contexte: 'La pièce n\'a pas pu être déposée.',
    );
  }

  // ─── LMS (côté étudiant) ───────────────────────────────────
  //
  // RETIRÉ le 09/09/2026, comme sur le web. Les cinq méthodes (`chapitres`,
  // `maProgression`, `marquerChapitreVu`, `devoirsDuCours`, `soumettreDevoir`)
  // ne servaient que `ApprendreCoursScreen`, et toutes tapaient dans la façade
  // `LMSService` : les lectures rendaient une liste vide quoi qu'il arrive, les
  // écritures levaient une erreur. Ce que l'étudiant doit lire — leçons,
  // supports, avancement — se trouve sur la fiche du cours ; ce qu'il doit
  // rendre passe par « Mes travaux » (`/api/travaux`).
}
