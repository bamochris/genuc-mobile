import 'package:dio/dio.dart';

import '../../core/constants/api_endpoints.dart';
import '../models/professeur/classe_cours.dart';
import 'appel_api.dart';

/// Toutes les routes pédagogiques du portail enseignant.
///
/// `ProfesseurService` couvre le tableau de bord (`/api/professeur/**`) ; ce
/// service couvre ce que le portail web appelle depuis les 45 autres pages :
/// cours et supports, notes, présences, évaluations, barèmes, encadrement,
/// recherche et rapports. Les chemins sont ceux relevés dans
/// `genuc-frontend/src/pages/professeur/**`.
class ProfesseurPedagogieService extends ServiceApi {
  ProfesseurPedagogieService(super.client);

  // ─── Cours et supports ─────────────────────────────────────

  Future<List<Fiche>> mesCours(String professeurId) => listeDe(
        ApiEndpoints.coursProfesseur(Uri.encodeComponent(professeurId)),
        contexte: 'Vos cours n\'ont pas pu être chargés.',
      );

  /// Mes cours, une entrée par classe (clé → classe).
  Future<Map<String, ClasseCours>> mesClasses(String professeurId) async =>
      ClasseCours.parCle(await mesCours(professeurId));

  Future<Fiche> cours(String coursId) => ficheDe(ApiEndpoints.coursDetail(coursId));

  /// Rend un cours visible aux étudiants : BROUILLON → PUBLIE.
  ///
  /// `PATCH /api/cours/{id}/publier`, réservé côté serveur à PROFESSEUR et
  /// ADMIN_UNIVERSITE. Le geste n'existait que sur le web : sur mobile,
  /// l'enseignant voyait la pastille « Brouillon » sans aucun moyen d'en
  /// sortir, et son cours restait invisible à sa promotion.
  Future<Fiche> publierCours(String coursId) => corriger(
        ApiEndpoints.coursPublier(coursId),
        contexte: 'La publication du cours a échoué.',
      );

  Future<List<Fiche>> etudiantsDeLaClasse(ClasseCours classe) => listeDe(
        ApiEndpoints.coursEtudiants(classe.coursId),
        parametres: classe.parametres,
      );

  Future<List<Fiche>> supports(String coursId) =>
      listeDe(ApiEndpoints.coursSupports(coursId));

  /// Publication d'un support. Le backend attend un `multipart/form-data`
  /// portant `coursId` en plus du fichier (voir `SupportsCours.jsx`).
  Future<Fiche> publierSupport({
    required String coursId,
    required String titre,
    required String description,
    required String type,
    required String cheminFichier,
    required String nomFichier,
  }) async {
    final formulaire = FormData.fromMap({
      'titre': titre,
      'description': description,
      'type': type,
      'coursId': coursId,
      'fichier': await MultipartFile.fromFile(
        cheminFichier,
        filename: nomFichier,
      ),
    });

    return poster(
      ApiEndpoints.coursSupports(coursId),
      corps: formulaire,
      contexte: 'Le support n\'a pas pu être publié.',
    );
  }

  Future<void> supprimerSupport(String supportId) =>
      supprimer(ApiEndpoints.support(supportId));

  // ─── Travaux et devoirs ────────────────────────────────────
  //
  // Les quatre routes existaient côté serveur sans qu'aucun client ne les
  // appelle : le circuit était instrumenté du côté qui REND — l'étudiant
  // dépose sa copie — et muet du côté qui demande et qui corrige.

  /// Les travaux publiés par l'enseignant, avec leur cours et l'état des copies.
  Future<List<Fiche>> travaux(String professeurId) => listeDe(
        ApiEndpoints.travauxDuProfesseur(professeurId),
        contexte: 'Vos travaux n\'ont pas pu être chargés.',
      );

  Future<Fiche> creerTravail({
    required String coursId,
    required String professeurId,
    required String titre,
    required String description,
    required String type,
    required String dateEcheance,
    double? coefficient,
    String? professeurNom,
  }) =>
      poster(
        ApiEndpoints.travaux,
        corps: {
          'coursId': coursId,
          'professeurId': professeurId,
          'professeurNom': ?professeurNom,
          'titre': titre,
          'description': description,
          'type': type,
          'dateEcheance': dateEcheance,
          'coefficient': ?coefficient,
        },
        contexte: 'Le travail n\'a pas pu être publié.',
      );

  /// Attache le fichier de consignes. Il remplace celui déjà joint, s'il y en a.
  Future<Fiche> joindreConsignes({
    required String travailId,
    required String cheminFichier,
    required String nomFichier,
  }) async {
    final formulaire = FormData.fromMap({
      'fichier': await MultipartFile.fromFile(cheminFichier, filename: nomFichier),
    });
    return poster(
      ApiEndpoints.travailConsignes(travailId),
      corps: formulaire,
      contexte: 'Les consignes n\'ont pas pu être jointes.',
    );
  }

  Future<List<Fiche>> soumissions(String travailId) => listeDe(
        ApiEndpoints.travailSoumissions(travailId),
        contexte: 'Les copies de ce travail n\'ont pas pu être chargées.',
      );

  /// Corrige une copie.
  ///
  /// [cheminFichier] est la copie annotée, facultative : sans elle, celle déjà
  /// rendue est conservée — reprendre une note ne doit pas effacer un document
  /// que l'étudiant a peut-être déjà lu.
  Future<Fiche> corrigerCopie({
    required String soumissionId,
    required double note,
    String? commentaire,
    String? cheminFichier,
    String? nomFichier,
  }) async {
    final formulaire = FormData.fromMap({
      'note': note,
      'commentaireCorrection': ?commentaire,
      if (cheminFichier != null)
        'fichier': await MultipartFile.fromFile(
          cheminFichier,
          filename: nomFichier,
        ),
    });
    return poster(
      ApiEndpoints.soumissionCorriger(soumissionId),
      corps: formulaire,
      contexte: 'La correction n\'a pas pu être enregistrée.',
    );
  }

  Future<List<Fiche>> mesEtudiants(String professeurId) => listeDe(
        ApiEndpoints.professeurEtudiants(professeurId),
        contexte: 'La liste des étudiants n\'a pas pu être chargée.',
      );

  /// Étudiants à qui je peux encore attribuer un sujet de fin de cycle.
  Future<List<Fiche>> etudiantsAEncadrer(String professeurId) => listeDe(
        ApiEndpoints.professeurEtudiantsDisponibles(professeurId),
        contexte: 'La liste des étudiants n\'a pas pu être chargée.',
      );

  Future<List<Fiche>> mesPromotions(String professeurId) =>
      listeDe(ApiEndpoints.professeurPromotions(professeurId));

  // ─── Notes ─────────────────────────────────────────────────

  Future<List<Fiche>> notesDeLaClasse(ClasseCours classe, String annee) =>
      listeDe(
        ApiEndpoints.notesCours(classe.coursId, Uri.encodeComponent(annee)),
        parametres: classe.parametres,
        contexte: 'Les cotes n\'ont pas pu être chargées.',
      );

  Future<Ponderation> ponderation(String coursId, String annee) async =>
      Ponderation.depuis(await ficheDe(
        ApiEndpoints.notesPonderation(coursId, Uri.encodeComponent(annee)),
        contexte: 'La pondération du cours n\'a pas pu être chargée.',
      ));

  /// Cotes d'examen de seconde session : `[{noteId, noteExamen}]`.
  Future<Fiche> enregistrerSecondeSession(
    String coursId,
    String annee,
    List<Map<String, dynamic>> lignes,
  ) =>
      poster(
        ApiEndpoints.notesSecondeSession(coursId, Uri.encodeComponent(annee)),
        corps: lignes,
        contexte: 'Les cotes n\'ont pas pu être transmises.',
      );

  /// Enregistrement en lot d'une session d'encodage.
  Future<Fiche> enregistrerNotes({
    required String coursId,
    required String annee,
    required List<Map<String, dynamic>> notes,
  }) =>
      poster(
        ApiEndpoints.notesLot(coursId, Uri.encodeComponent(annee)),
        corps: notes,
        // Brouillon : rien ne part au chef de département sans `soumettreNotes`.
        parametres: const {'brouillon': true},
        contexte: 'Les cotes n\'ont pas pu être enregistrées.',
      );

  /// Ne soumet que la classe donnée : le Soir ne part pas avec le Jour.
  Future<Fiche> soumettreNotes(ClasseCours classe, String annee) => poster(
        ApiEndpoints.notesSoumettre(classe.coursId, Uri.encodeComponent(annee)),
        parametres: classe.parametres,
        contexte: 'Les cotes n\'ont pas pu être soumises.',
      );

  Future<List<Fiche>> historiqueNotes(String professeurId) =>
      listeDe(ApiEndpoints.professeurNotesHistorique(professeurId));

  Future<List<int>> exporterNotes(ClasseCours classe, String annee) => octetsDe(
        ApiEndpoints.notesExport(classe.coursId, annee),
        parametres: classe.parametres,
        contexte: 'L\'export des cotes a échoué.',
      );

  Future<List<int>> modeleImportNotes() => octetsDe(
        ApiEndpoints.notesModele,
        contexte: 'Le modèle d\'import n\'a pas pu être téléchargé.',
      );

  Future<Fiche> importerNotes({
    required ClasseCours classe,
    required String annee,
    required String cheminFichier,
    required String nomFichier,
  }) async {
    // Le serveur lit `anneeAcademique` et `file` — ce formulaire envoyait
    // `annee` et `fichier` : l'import repartait en 400 à chaque tentative,
    // alors que l'analyse (juste en dessous) nommait les deux correctement.
    // Défaut antérieur aux corrections du 03/09/2026, révélé en alignant le
    // contrat. `professeurId` n'y figure plus : l'auteur de l'import est lu
    // dans le jeton depuis que la route est bornée au cours.
    final formulaire = FormData.fromMap({
      'coursId': classe.coursId,
      ...classe.parametres,
      'anneeAcademique': annee,
      'file': await MultipartFile.fromFile(
        cheminFichier,
        filename: nomFichier,
      ),
    });

    return poster(
      ApiEndpoints.notesImport,
      corps: formulaire,
      contexte: 'L\'import des notes a échoué.',
    );
  }

  /// Analyse un fichier de notes sans rien enregistrer.
  ///
  /// À jouer AVANT [importerNotes] : l'import écrit les lignes valides même
  /// quand d'autres échouent, et l'enseignant découvre les erreurs une fois
  /// les notes déjà passées en statut « soumise ».
  Future<Fiche> analyserFichierNotes({
    required ClasseCours classe,
    required String annee,
    required String cheminFichier,
    required String nomFichier,
  }) async {
    // `professeurId` retiré : le serveur ne le lit plus. Il désignait l'auteur
    // de l'import et arrivait du client, sur une route qui n'avait par ailleurs
    // AUCUNE borne — un enseignant importait les notes de n'importe quel cours
    // du pays. Elle est bornée au cours depuis le 03/09/2026, et l'auteur vient
    // du jeton.
    final formulaire = FormData.fromMap({
      'coursId': classe.coursId,
      ...classe.parametres,
      'anneeAcademique': annee,
      'file': await MultipartFile.fromFile(cheminFichier, filename: nomFichier),
    });

    return poster(
      ApiEndpoints.notesAnalyser,
      corps: formulaire,
      contexte: 'Le fichier n\'a pas pu être analysé.',
    );
  }

  // ─── Présences ─────────────────────────────────────────────

  /// Feuille de présence d'une séance : le serveur rend
  /// `{presences: [{etudiantId, nom, prenom, present, justifie, presenceId}]}`.
  Future<Fiche> tableauPresences(ClasseCours classe, String date) => ficheDe(
        ApiEndpoints.presencesTableau(classe.coursId),
        parametres: {'date': date, ...classe.parametres},
        contexte: 'Le tableau des présences n\'a pas pu être chargé.',
      );

  // ─── Vacations (jour / soir) ───────────────────────────────

  Future<List<Fiche>> coursParVacation(String professeurId) =>
      listeDe(ApiEndpoints.vacationsCoursProfesseur(professeurId));

  // La liste des vacations d'un établissement est un référentiel partagé :
  // elle vit dans `CommunService.vacationsActives`, l'étudiant s'en servant
  // aussi pour demander un changement de vacation.

  Future<Fiche> saisirPresences({
    required String coursId,
    required List<Map<String, dynamic>> presences,
  }) =>
      poster(
        ApiEndpoints.presencesSaisie(coursId),
        corps: presences,
        contexte: 'Les présences n\'ont pas pu être enregistrées.',
      );

  /// Séances tenues, par classe : `{coursTitre, date, total, presents}`.
  Future<List<Fiche>> seancesTenues(String professeurId) async =>
      seancesDepuisPresences(await listeDe(
        ApiEndpoints.professeurPresencesHistorique(professeurId),
        contexte: 'L\'historique des présences n\'a pas pu être chargé.',
      ));

  /// Marque une absence comme justifiée.
  ///
  /// `PATCH` sans corps, et non `POST` : c'est la signature du contrôleur
  /// (`PresenceController.justifierPresence`), qui n'accepte que le rôle
  /// enseignant — d'où sa place ici et non dans le service étudiant.
  Future<Fiche> justifierPresence(String presenceId) => corriger(
        ApiEndpoints.presenceJustifier(presenceId),
        contexte: 'L\'absence n\'a pas pu être justifiée.',
      );

  // ─── Évaluations ───────────────────────────────────────────

  Future<List<Fiche>> interrogations(String professeurId) =>
      listeDe(ApiEndpoints.evaluationsInterrogationsDe(professeurId));

  Future<Fiche> creerInterrogation(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.evaluationsInterrogations, corps: donnees);

  Future<List<Fiche>> travauxPratiques(String professeurId) =>
      listeDe(ApiEndpoints.evaluationsTpDe(professeurId));

  Future<Fiche> creerTravailPratique(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.evaluationsTp, corps: donnees);

  Future<List<Fiche>> examens(String professeurId) =>
      listeDe(ApiEndpoints.evaluationsExamensDe(professeurId));

  Future<Fiche> creerExamen(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.evaluationsExamens, corps: donnees);

  /// Étudiants de la classe et leur cote à une interrogation ou un TP.
  Future<List<Fiche>> cotesEvaluation(
    String evaluationId,
    Map<String, dynamic> parametres,
  ) =>
      listeDe(
        ApiEndpoints.evaluationCotes(evaluationId),
        parametres: parametres,
        contexte: 'La liste des étudiants n\'a pas pu être chargée.',
      );

  Future<Fiche> enregistrerCotesEvaluation(
    String evaluationId,
    List<Map<String, dynamic>> cotes,
  ) =>
      mettreAJour(
        ApiEndpoints.evaluationCotes(evaluationId),
        corps: cotes,
        contexte: 'Les cotes n\'ont pas pu être enregistrées.',
      );

  /// Évaluation de l'enseignant par ses étudiants (« Mon évaluation »).
  Future<List<Fiche>> monEvaluation(String professeurId) =>
      listeDe(ApiEndpoints.evaluationsProfesseur(professeurId));

  // ─── Barèmes ───────────────────────────────────────────────

  Future<List<Fiche>> baremes(String professeurId) =>
      listeDe(ApiEndpoints.baremesProfesseur(professeurId))
          .then(marquerDoublons);

  Future<Fiche> creerBareme(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.baremes, corps: donnees);

  Future<Fiche> modifierBareme(String id, Map<String, dynamic> donnees) =>
      mettreAJour(ApiEndpoints.bareme(id), corps: donnees);

  Future<void> supprimerBareme(String id) => supprimer(ApiEndpoints.bareme(id));

  // ─── TFC et mémoires ───────────────────────────────────────

  Future<List<Fiche>> sujetsTfc(String professeurId) =>
      listeDe(ApiEndpoints.tfcSujetsDe(professeurId));

  Future<Fiche> proposerSujet(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.tfcSujets, corps: donnees);

  Future<List<Fiche>> encadrements(String professeurId) =>
      listeDe(ApiEndpoints.tfcEncadrementsDe(professeurId));

  Future<Fiche> creerEncadrement(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.tfcEncadrements, corps: donnees);

  /// [defense] porte `dateDefense` et `cote`, exigées pour `SOUTENU`.
  Future<Fiche> changerStatutEncadrement(
    String id,
    String statut, {
    Map<String, dynamic> defense = const {},
  }) =>
      corriger(
        ApiEndpoints.tfcEncadrementStatut(id),
        corps: {'statut': statut, ...defense},
      );

  Future<List<Fiche>> suiviMemoires(String professeurId) =>
      listeDe(ApiEndpoints.tfcMemoiresSuivi(professeurId));

  Future<Fiche> majProgressionMemoire(String id, int progression) =>
      corriger(
        ApiEndpoints.tfcMemoireProgression(id),
        corps: {'progression': progression},
      );

  Future<Fiche> commenterMemoire(String id, String commentaire) => poster(
        ApiEndpoints.tfcMemoireCommentaire(id),
        corps: {'commentaire': commentaire},
      );

  // ─── Stages ────────────────────────────────────────────────

  Future<List<Fiche>> stagesAValider(String professeurId) =>
      listeDe(ApiEndpoints.stagesValidation(professeurId));

  Future<Fiche> validerStage(String id) => 
      corriger(ApiEndpoints.stageValider(id), corps: const {});

  Future<Fiche> rejeterStage(String id, String motif) => corriger(
        ApiEndpoints.stageRejeter(id),
        corps: {'motif': motif},
      );

  Future<List<Fiche>> suiviStages(String professeurId) =>
      listeDe(ApiEndpoints.stagesSuivi(professeurId));

  Future<Fiche> rapportDeStage(String stageId) =>
      ficheDe(ApiEndpoints.stageRapport(stageId));

  Future<List<Fiche>> rapportsStages(String professeurId) =>
      listeDe(ApiEndpoints.stagesRapports(professeurId));

  /// [id] : celui du stage, que la liste des rapports rend tel quel.
  Future<Fiche> validerRapportStage(String id, String avis) => poster(
        ApiEndpoints.stageRapportValider(id),
        corps: {'avis': avis},
      );

  // ─── Recherche scientifique ────────────────────────────────

  Future<List<Fiche>> publications(String professeurId) =>
      listeDe(ApiEndpoints.publicationsDe(professeurId));

  Future<Fiche> ajouterPublication(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.publications, corps: donnees);

  Future<List<Fiche>> projets(String professeurId) =>
      listeDe(ApiEndpoints.projetsDe(professeurId));

  Future<Fiche> ajouterProjet(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.projetsRecherche, corps: donnees);

  Future<List<Fiche>> conferences(String professeurId) =>
      listeDe(ApiEndpoints.conferencesDe(professeurId));

  Future<Fiche> ajouterConference(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.conferences, corps: donnees);

  Future<List<Fiche>> laboratoires(String professeurId) =>
      listeDe(ApiEndpoints.laboratoiresDe(professeurId));

  Future<Fiche> ajouterLaboratoire(Map<String, dynamic> donnees) =>
      poster(ApiEndpoints.laboratoires, corps: donnees);

  // ─── Calendrier et compte ──────────────────────────────────

  /// Cours confiés, volume et étape du visa. `totalArrete` cumule les heures
  /// arrêtées de la même année : seules celles-là sont acquises.
  Future<List<Fiche>> maChargeHoraire() async {
    final charges = await listeDe(ApiEndpoints.maChargeHoraire);
    final totaux = <String, int>{};
    for (final c in charges.where((c) => c.texte('statut') == 'ARRETEE')) {
      totaux.update(c.texte('anneeAcademique'),
          (t) => t + c.entier('volumeHoraire'),
          ifAbsent: () => c.entier('volumeHoraire'));
    }
    return [
      for (final c in charges)
        Fiche({...c.donnees, 'totalArrete': totaux[c.texte('anneeAcademique')] ?? 0}),
    ];
  }

  Future<List<Fiche>> mesContrats() => listeDe(ApiEndpoints.mesContrats);

  Future<Fiche> monCompte(String utilisateurId) =>
      ficheDe(ApiEndpoints.utilisateur(utilisateurId));

  Future<Fiche> majMonCompte(String utilisateurId, Map<String, dynamic> donnees) =>
      mettreAJour(ApiEndpoints.utilisateur(utilisateurId), corps: donnees);

  // ─── Délégation de cours ───────────────────────────────────
  //
  // Un professeur absent donnait ses identifiants à son chef de travaux ou à
  // son assistant : tout ce que faisait le remplaçant était alors signé du
  // titulaire, et le mot de passe circulait. La délégation nominative la
  // remplace — le délégué se connecte avec SON compte, et chaque écriture
  // porte son identité réelle.

  /// Ce que j'ai confié.
  Future<List<Fiche>> mesDelegations() => listeDe(
        ApiEndpoints.mesDelegations,
        contexte: 'Vos délégations n\'ont pas pu être chargées.',
      );

  /// Ce pour quoi j'agis.
  Future<List<Fiche>> delegationsPourMoi() => listeDe(
        ApiEndpoints.delegationsPourMoi,
        contexte: 'Les délégations reçues n\'ont pas pu être chargées.',
      );

  /// Collègues de mon établissement à qui déléguer. Sous deux caractères, le
  /// serveur ne rend rien : c'est une recherche, pas un annuaire.
  Future<List<Fiche>> colleguesDelegation(String recherche) => listeDe(
        ApiEndpoints.delegationCollegues,
        parametres: {'recherche': recherche},
        contexte: 'La recherche n\'a pas abouti.',
      );

  /// [coursId] nul = TOUS mes cours.
  ///
  /// La date de fin est obligatoire et bornée à un an côté serveur : une
  /// délégation sans terme est une cession de compte déguisée, elle survit à
  /// l'absence qui l'a motivée et personne ne pense à la fermer.
  Future<Fiche> ouvrirDelegation({
    required String delegueId,
    String? coursId,
    required String dateDebut,
    required String dateFin,
    bool autoriseNotes = false,
    String? motif,
  }) =>
      poster(
        ApiEndpoints.delegations,
        corps: {
          'delegueId': delegueId,
          'coursId': ?coursId,
          'dateDebut': dateDebut,
          'dateFin': dateFin,
          'autoriseNotes': autoriseNotes,
          'motif': ?motif,
        },
        contexte: 'La délégation n\'a pas pu être ouverte.',
      );

  /// Révocation par le titulaire, ou renoncement par le délégué. Rien ne se
  /// « réactive » : on rouvre une délégation, pour que la trace reste lisible.
  Future<Fiche> revoquerDelegation(String id) => corriger(
        ApiEndpoints.delegationRevoquer(id),
        contexte: 'La délégation n\'a pas pu être révoquée.',
      );

  /// Journal des actes posés en mon nom pendant la délégation.
  Future<List<Fiche>> actesDelegation(String id) => listeDe(
        ApiEndpoints.delegationActes(id),
        contexte: 'Le journal n\'a pas pu être lu.',
      );

  // ─── Contenu du cours : les leçons ─────────────────────────
  //
  // Ces trois méthodes remplacent les six anciennes de `/api/lms/…`
  // (`chapitres`, `ajouterChapitre`, `modifierChapitre`, `supprimerChapitre`,
  // `devoirs`, `ajouterDevoir`) et `statistiquesApprentissage`.
  //
  // L'enseignant déposait son contenu dans une façade qui ne persiste rien :
  // la liste revenait vide au rechargement, et l'ajout se soldait par une
  // erreur. Les leçons, elles, sont bien enregistrées — et c'est ce que
  // l'étudiant lit sur la fiche du cours.

  Future<List<Fiche>> lecons(String coursId) =>
      listeDe(
        ApiEndpoints.coursLecons(coursId),
        contexte: 'Les leçons de ce cours n\'ont pas pu être chargées.',
      );

  /// `POST /api/cours/{id}/lecons` attend du JSON, pas un multipart : un
  /// fichier se dépose ensuite comme SUPPORT du cours, pas ici.
  Future<Fiche> ajouterLecon(String coursId, Map<String, dynamic> donnees) =>
      poster(
        ApiEndpoints.coursLecons(coursId),
        corps: donnees,
        contexte: 'La leçon n\'a pas pu être ajoutée.',
      );

  Future<void> supprimerLecon(String leconId) => supprimer(
        ApiEndpoints.lecon(leconId),
        contexte: 'La leçon n\'a pas pu être supprimée.',
      );
}

/// Le calcul retient la pondération modifiée en dernier pour un cours : les
/// autres reçoivent `doublon: true`.
List<Fiche> marquerDoublons(List<Fiche> baremes) => [
      for (final b in baremes)
        Fiche({
          ...b.donnees,
          'doublon': baremes.any((x) =>
              b.texte('coursId').isNotEmpty &&
              x.texte('coursId') == b.texte('coursId') &&
              x.id != b.id &&
              x.texte('modifieLe').compareTo(b.texte('modifieLe')) > 0),
        }),
    ];
