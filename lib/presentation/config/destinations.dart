import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../navigation/portail_shell.dart';
import '../providers/auth_provider.dart';
import '../screens/commun/bibliotheque_screen.dart';
import '../screens/commun/messagerie_screen.dart';
import '../screens/etudiant/cours/cours_list_screen.dart';
import '../screens/etudiant/cours/supports_etudiant_screen.dart';
import '../screens/etudiant/dashboard/etudiant_dashboard_screen.dart';
import '../screens/etudiant/demarches/demarches_screens.dart';
import '../screens/etudiant/documents/documents_screens.dart';
import '../screens/etudiant/horaire/horaire_screen.dart';
import '../screens/etudiant/notes/notes_screen.dart';
import '../screens/etudiant/notifications/notifications_screen.dart';
import '../screens/etudiant/paiements/paiements_screen.dart';
import '../screens/etudiant/paiements/remboursement_screen.dart';
import '../screens/etudiant/parametres/parametres_screen.dart';
import '../screens/etudiant/presences/presences_screen.dart';
import '../screens/etudiant/profil/etudiant_profil_screen.dart';
import '../screens/etudiant/reinscription/reinscription_screen.dart';
import '../screens/etudiant/resultats/resultats_screens.dart';
import '../screens/etudiant/smart_presence/etudiant_smart_presence_screen.dart';
import '../screens/etudiant/social/dossier_social_screen.dart';
import '../screens/etudiant/travaux/travaux_tfc_stages_screens.dart';
import '../screens/etudiant/vie/vie_universitaire_screens.dart';
import '../screens/home/accueil_generique_screen.dart';
import '../screens/professeur/compte/compte_screens.dart';
import '../screens/professeur/cours/etudiants_cours_screen.dart';
import '../screens/professeur/cours/mes_cours_screen.dart';
import '../screens/professeur/cours/planning_screen.dart';
import '../screens/professeur/cours/supports_screen.dart';
import '../screens/professeur/cours/travaux_screen.dart';
import '../screens/professeur/delegations/delegations_screen.dart';
import '../screens/professeur/deliberation/deliberation_screen.dart';
import '../screens/professeur/encadrement/encadrement_screens.dart';
import '../screens/professeur/evaluations/evaluations_screens.dart';
import '../screens/professeur/notes/historique_notes_screen.dart';
import '../screens/professeur/notes/import_export_notes_screen.dart';
import '../screens/professeur/notes/saisie_notes_screen.dart';
import '../screens/professeur/presences/presences_screens.dart';
import '../screens/professeur/presences/smart_presence_screen.dart';
import '../screens/professeur/professeur_dashboard_screen.dart';
import '../screens/professeur/rapports/rapports_screens.dart';
import '../screens/professeur/recherche/recherche_screens.dart';

/// Table de routes des portails étudiant et enseignant.
///
/// Les chemins sont ceux du portail web (`/etudiant/…`, `/professeur/…`) et
/// servent de clé unique : un lien de menu, un onglet de module, une action
/// rapide d'un tableau de bord et une barre basse désignent tous la même
/// destination par son chemin. C'est ce qui remplace l'ancien aiguillage par
/// libellé de `home_screen.dart`, où renommer une entrée du menu suffisait à
/// la faire retomber sur « écran à venir ».
class Destination {
  /// Chemin web, identifiant de la destination.
  final String chemin;
  final String libelle;

  /// Icône pleine (famille Material Symbols Rounded), état normal partout.
  final IconData icone;

  /// Variante en contour, utilisée par les barres de navigation quand
  /// l'entrée n'est **pas** la page courante.
  ///
  /// C'est la convention des grandes applications mobiles : un onglet éteint
  /// est dessiné au trait, l'onglet allumé est plein et coloré. Sans elle,
  /// cinq glyphes pleins se disputent l'attention et l'onglet actif ne se
  /// distingue plus que par sa couleur. Seules les destinations qui figurent
  /// dans une barre en ont besoin ; ailleurs `icone` suffit.
  final IconData? iconeContour;
  final WidgetBuilder construire;

  const Destination({
    required this.chemin,
    required this.libelle,
    required this.icone,
    required this.construire,
    this.iconeContour,
  });

  /// Glyphe à poser selon l'état dans une barre de navigation.
  IconData glyphe({required bool actif}) =>
      actif ? icone : (iconeContour ?? icone);
}

/// Groupe de destinations affiché sur une seule ligne du menu, ses volets
/// apparaissant en pastilles au-dessus du contenu (les `ModuleTabs` du web).
class ModuleMenu {
  final String cle;
  final String libelle;
  final List<Destination> destinations;

  const ModuleMenu({
    required this.cle,
    required this.libelle,
    required this.destinations,
  });
}

sealed class EntreeMenu {
  const EntreeMenu();
}

class EntreeSimple extends EntreeMenu {
  final Destination destination;

  const EntreeSimple(this.destination);
}

class EntreeModule extends EntreeMenu {
  final ModuleMenu module;

  const EntreeModule(this.module);
}

// Couleurs d'icônes, alignées sur `ICON_COLORS` de `Navbar.jsx`.

class MenuPortail {
  MenuPortail._();

  static List<EntreeMenu> pourRole(String role) => switch (role.toUpperCase()) {
    'ETUDIANT' => etudiant,
    'PROFESSEUR' => professeur,
    _ => generique,
  };

  /// Chemin d'accueil du rôle : c'est là que le portail s'ouvre, et là où le
  /// bouton retour ramène.
  static String accueil(String role) => switch (role.toUpperCase()) {
    'ETUDIANT' => '/etudiant/dashboard',
    'PROFESSEUR' => '/professeur/dashboard',
    _ => '/accueil',
  };

  /// Menu de repli des rôles sans portail mobile : les seules destinations
  /// que tout compte peut ouvrir.
  static final List<EntreeMenu> generique = [
    EntreeSimple(
      Destination(
        chemin: '/accueil',
        libelle: 'Accueil',
        icone: Icons.home_rounded,
        construire: (_) => const AccueilGeneriqueScreen(),
      ),
    ),
    EntreeSimple(_etudiantCours),
    EntreeSimple(
      Destination(
        chemin: '/etudiant/resultats',
        libelle: 'Mes résultats',
        icone: Icons.bar_chart_rounded,
        construire: (_) => const NotesScreen(),
      ),
    ),
    EntreeSimple(
      Destination(
        chemin: '/etudiant/profil',
        libelle: 'Mon profil',
        icone: Icons.person_rounded,
        construire: (_) => const EtudiantProfilScreen(),
      ),
    ),
  ];

  /// Toutes les destinations d'un rôle, modules aplatis.
  static List<Destination> toutes(String role) => [
    for (final entree in pourRole(role))
      switch (entree) {
        EntreeSimple(:final destination) => [destination],
        EntreeModule(:final module) => module.destinations,
      },
  ].expand((d) => d).toList();

  /// Destination correspondant à un chemin, quel que soit le rôle.
  ///
  /// La recherche parcourt les deux portails : une action rapide d'un tableau
  /// de bord peut viser un chemin absent du menu du rôle (une page atteignable
  /// mais non listée, comme la carte d'étudiant).
  static Destination? destination(String chemin) {
    for (final d in [
      ...toutes('ETUDIANT'),
      ...toutes('PROFESSEUR'),
      ...toutes('AUTRE'),
      ...horsMenu,
    ]) {
      if (d.chemin == chemin) return d;
    }
    return null;
  }

  /// Filtre le menu selon les modules ouverts par l'établissement.
  ///
  /// Reprend `MODULE_PAR_MOTIF` de `Navbar.jsx` : un lien appartient à un
  /// module si son chemin contient le motif. **Module absent de la carte =
  /// actif** — c'est la compatibilité ascendante retenue côté web, et
  /// l'inverser masquerait tout le menu des établissements qui n'ont jamais
  /// touché à ce réglage.
  static const Map<String, String> _modulePourMotif = {
    'bibliotheque': 'bibliotheque',
    'palmares': 'palmares',
    'attestation': 'attestations',
    'recours': 'recours',
    'calendrier': 'calendrier',
    'carte': 'cartes',
    'social': 'social',
    'stage': 'stages',
    'emploi': 'emplois',
  };

  static bool destinationActive(String chemin, Map<String, bool> modules) {
    if (modules.isEmpty) return true;
    final minuscule = chemin.toLowerCase();
    for (final entree in _modulePourMotif.entries) {
      if (minuscule.contains(entree.key) && modules[entree.value] == false) {
        return false;
      }
    }
    return true;
  }

  static List<EntreeMenu> filtrer(
    List<EntreeMenu> entrees,
    Map<String, bool> modules,
  ) {
    if (modules.isEmpty) return entrees;

    final resultat = <EntreeMenu>[];
    for (final entree in entrees) {
      switch (entree) {
        case EntreeSimple(:final destination):
          if (destinationActive(destination.chemin, modules)) {
            resultat.add(entree);
          }
        case EntreeModule(:final module):
          final restantes = module.destinations
              .where((d) => destinationActive(d.chemin, modules))
              .toList();
          // Un module dont tous les volets sont fermés disparaît : le laisser
          // afficherait une ligne de menu qui n'ouvre rien.
          if (restantes.isNotEmpty) {
            resultat.add(
              EntreeModule(
                ModuleMenu(
                  cle: module.cle,
                  libelle: module.libelle,
                  destinations: restantes,
                ),
              ),
            );
          }
      }
    }
    return resultat;
  }

  /// Destinations de la barre basse, par rôle.
  ///
  /// Ce ne sont pas les premières entrées du menu mais les gestes répétés —
  /// le choix du web (`BottomNav.jsx`). [racine] garde l'onglet allumé sur
  /// tout un module.
  ///
  /// « Mes cours » n'y figure plus : il occupe déjà une place dans la barre de
  /// raccourcis, en haut de chaque page. Le proposer aux deux bouts de l'écran
  /// coûtait une place sur cinq pour n'ouvrir que la page déjà accessible d'un
  /// geste plus court.
  static List<(Destination, String, String)> barreBasse(String role) =>
      switch (role.toUpperCase()) {
        'ETUDIANT' => [
          (_etudiantDashboard, '/etudiant/dashboard', 'Accueil'),
          (_etudiantCours, '/etudiant/mes-cours', 'Cours'),
          (_etudiantMarquerPresence, '/etudiant/presences', 'Présence'),
          (_etudiantFrais, '/etudiant/frais', 'Finance'),
        ],
        'PROFESSEUR' => [
          (_profDashboard, '/professeur/dashboard', 'Accueil'),
          (_profCours, '/professeur/mes-cours', 'Cours'),
          (_profSmartPresence, '/professeur/presences', 'Présence'),
          (_profSaisieNotes, '/professeur/notes', 'Cotes'),
        ],
        _ => const [],
      };

  // ═══════════════════════════════════════════════════════════
  // Portail étudiant
  // ═══════════════════════════════════════════════════════════

  static final Destination _etudiantDashboard = Destination(
    chemin: '/etudiant/dashboard',
    libelle: 'Accueil',
    icone: Icons.home_rounded,
    iconeContour: Icons.home_outlined,
    construire: (_) => const EtudiantDashboardScreen(),
  );

  static final Destination _etudiantCours = Destination(
    chemin: '/etudiant/mes-cours',
    libelle: 'Mes cours',
    icone: Icons.menu_book_rounded,
    iconeContour: Icons.menu_book_outlined,
    construire: (_) => const CoursListScreen(),
  );

  /// Les supports déposés par les enseignants, rangés par cours de l'horaire.
  ///
  /// Le portail professeur porte l'écran de dépôt depuis toujours ; côté
  /// étudiant, aucune entrée n'y menait — et les seuls supports affichés
  /// l'étaient dans le détail d'un cours PUBLIÉ au catalogue en ligne, jamais
  /// ceux des cours de l'emploi du temps.
  static final Destination _etudiantSupports = Destination(
    chemin: '/etudiant/supports',
    libelle: 'Supports de cours',
    icone: Icons.attach_file_rounded,
    iconeContour: Icons.attach_file_outlined,
    construire: (_) => const SupportsEtudiantScreen(),
  );

  static final Destination _etudiantFrais = Destination(
    chemin: '/etudiant/frais',
    libelle: 'Mes paiements',
    icone: Icons.credit_card_rounded,
    iconeContour: Icons.credit_card_outlined,
    construire: (_) => const PaiementsScreen(),
  );

  static final Destination _etudiantMarquerPresence = Destination(
    chemin: '/etudiant/presences/marquer',
    libelle: 'Marquer ma présence',
    icone: Icons.how_to_reg_rounded,
    iconeContour: Icons.how_to_reg_outlined,
    construire: (_) => const EtudiantSmartPresenceScreen(),
  );

  static final List<EntreeMenu> etudiant = [
    EntreeSimple(_etudiantDashboard),
    EntreeModule(
      ModuleMenu(
        cle: 'etudes',
        libelle: 'Études',
        destinations: [
          _etudiantCours,
          _etudiantSupports,
          Destination(
            chemin: '/etudiant/horaire',
            libelle: 'Mon horaire',
            icone: Icons.calendar_month_rounded,
            iconeContour: Icons.calendar_month_outlined,
            construire: (_) => const HoraireScreen(),
          ),
          Destination(
            chemin: '/etudiant/evaluations',
            libelle: 'Mes examens',
            icone: Icons.assignment_rounded,
            construire: (_) => const HoraireScreen(ongletInitial: 1),
          ),
          Destination(
            chemin: '/etudiant/presences',
            libelle: 'Présences',
            icone: Icons.fact_check_rounded,
            construire: (_) => const PresencesEtudiantScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'resultats',
        libelle: 'Résultats',
        destinations: [
          Destination(
            chemin: '/etudiant/resultats',
            libelle: 'Mes résultats',
            icone: Icons.bar_chart_rounded,
            construire: (_) => const NotesScreen(),
          ),
          Destination(
            chemin: '/etudiant/bulletins',
            libelle: 'Relevés de cotes',
            icone: Icons.description_rounded,
            construire: (_) => const BulletinsScreen(),
          ),
          Destination(
            chemin: '/etudiant/parcours',
            libelle: 'Mon parcours',
            icone: Icons.route_rounded,
            construire: (_) => const ParcoursScreen(),
          ),
          Destination(
            chemin: '/etudiant/recours',
            libelle: 'Recours',
            icone: Icons.gavel_rounded,
            construire: (_) => const RecoursScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'travaux',
        libelle: 'Encadrement',
        destinations: [
          Destination(
            chemin: '/etudiant/travaux',
            libelle: 'Travaux et devoirs',
            icone: Icons.assignment_rounded,
            construire: (_) => const TravauxScreen(),
          ),
          Destination(
            chemin: '/etudiant/tfc',
            libelle: 'Projet tutoré, mémoire ou thèse',
            icone: Icons.menu_book_rounded,
            construire: (_) => const TfcEtudiantScreen(),
          ),
          Destination(
            chemin: '/etudiant/stages',
            libelle: 'Mes stages',
            icone: Icons.business_center_rounded,
            construire: (_) => const StagesEtudiantScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'finances',
        libelle: 'Finances',
        destinations: [
          _etudiantFrais,
          Destination(
            chemin: '/etudiant/remboursement',
            libelle: 'Mes remboursements',
            icone: Icons.replay_rounded,
            construire: (_) => const RemboursementScreen(),
          ),
          Destination(
            chemin: '/etudiant/dossier-social',
            libelle: 'Dossier social et bourses',
            icone: Icons.volunteer_activism_rounded,
            construire: (_) => const DossierSocialScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'demandes-academiques',
        libelle: 'Démarches',
        destinations: [
          Destination(
            chemin: '/etudiant/reinscription',
            libelle: 'Réinscription',
            icone: Icons.autorenew_rounded,
            construire: (_) => const ReinscriptionScreen(),
          ),
          Destination(
            chemin: '/etudiant/demande-changement-filiere',
            libelle: 'Changement de filière',
            icone: Icons.school_rounded,
            construire: (_) =>
                const NouvelleDemandeScreen(type: 'CHANGEMENT_FILIERE'),
          ),
          Destination(
            chemin: '/etudiant/demande-changement-vacation',
            libelle: 'Changement de vacation',
            icone: Icons.schedule_rounded,
            construire: (_) =>
                const NouvelleDemandeScreen(type: 'CHANGEMENT_VACATION'),
          ),
          Destination(
            chemin: '/etudiant/transfert',
            libelle: 'Transfert',
            icone: Icons.swap_horiz_rounded,
            construire: (_) => const TransfertScreen(),
          ),
          Destination(
            chemin: '/etudiant/attestations',
            libelle: 'Attestations et documents',
            icone: Icons.note_alt_rounded,
            construire: (_) => const AttestationsScreen(),
          ),
          Destination(
            chemin: '/etudiant/demandes-academiques',
            libelle: 'Suivi de mes demandes',
            icone: Icons.fact_check_rounded,
            construire: (_) => const MesDemandesScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'mon-espace',
        libelle: 'Mon espace',
        destinations: [
          Destination(
            chemin: '/etudiant/bibliotheque',
            libelle: 'Bibliothèque',
            icone: Icons.local_library_rounded,
            construire: (_) => const BibliothequeScreen(),
          ),
          Destination(
            chemin: '/etudiant/messagerie',
            libelle: 'Messagerie',
            icone: Icons.mail_rounded,
            iconeContour: Icons.mail_outline_rounded,
            construire: (_) => const MessagerieScreen(),
          ),
          Destination(
            chemin: '/etudiant/profil',
            libelle: 'Mon profil',
            icone: Icons.person_rounded,
            construire: (_) => const EtudiantProfilScreen(),
          ),
          Destination(
            chemin: '/etudiant/profil/documents',
            libelle: 'Pièces déposées',
            icone: Icons.folder_rounded,
            construire: (_) => const MesDocumentsScreen(),
          ),
          Destination(
            chemin: '/etudiant/carte',
            libelle: 'Ma carte',
            icone: Icons.badge_rounded,
            construire: (_) => const CarteEtudiantScreen(),
          ),
          Destination(
            chemin: '/etudiant/parametres',
            libelle: 'Paramètres',
            icone: Icons.settings_rounded,
            construire: (_) => const ParametresEtudiantScreen(),
          ),
        ],
      ),
    ),
  ];

  // ═══════════════════════════════════════════════════════════
  // Portail enseignant
  // ═══════════════════════════════════════════════════════════

  static final Destination _profDashboard = Destination(
    chemin: '/professeur/dashboard',
    libelle: 'Accueil',
    icone: Icons.home_rounded,
    iconeContour: Icons.home_outlined,
    // Le tableau de bord enseignant a besoin de l'utilisateur : il le prend au
    // shell, qui le porte déjà, et retombe sur `AuthProvider`. Le `user!` de
    // départ faisait planter tout le portail (« Null check operator used on a
    // null value ») dès que la destination était construite avant que la
    // session ne soit posée dans le provider.
    construire: (context) {
      final user =
          PortailScope.utilisateur(context) ??
          context.read<AuthProvider>().user;
      if (user == null) return const AccueilGeneriqueScreen();
      return ProfesseurDashboardScreen(user: user);
    },
  );

  static final Destination _profCours = Destination(
    chemin: '/professeur/mes-cours',
    libelle: 'Mes cours',
    icone: Icons.menu_book_rounded,
    iconeContour: Icons.menu_book_outlined,
    construire: (_) => const MesCoursProfesseurScreen(),
  );

  static final Destination _profSmartPresence = Destination(
    chemin: '/professeur/presences/smart',
    libelle: 'Smart Présence',
    icone: Icons.fingerprint_rounded,
    iconeContour: Icons.fingerprint_outlined,
    construire: (_) => const SmartPresenceProfesseurScreen(),
  );

  static final Destination _profSaisieNotes = Destination(
    chemin: '/professeur/notes/saisie',
    libelle: 'Fiche de cotes',
    icone: Icons.edit_note_rounded,
    iconeContour: Icons.edit_note_outlined,
    construire: (_) => const SaisieNotesScreen(),
  );

  static final List<EntreeMenu> professeur = [
    EntreeSimple(_profDashboard),
    EntreeModule(
      ModuleMenu(
        cle: 'prof-cours',
        libelle: 'Enseignement',
        destinations: [
          _profCours,
          // Publier un sujet, joindre ses consignes, relever et corriger les
          // copies. Les quatre routes existaient côté serveur sans qu'aucun
          // client ne les appelle : le circuit était instrumenté du côté qui
          // rend, muet du côté qui demande et qui corrige.
          Destination(
            chemin: '/professeur/mes-cours/travaux',
            libelle: 'Travaux et devoirs',
            icone: Icons.assignment_rounded,
            iconeContour: Icons.assignment_outlined,
            construire: (_) => const TravauxProfesseurScreen(),
          ),
          Destination(
            chemin: '/professeur/mes-cours/supports',
            libelle: 'Syllabus',
            icone: Icons.folder_rounded,
            construire: (_) => const SupportsCoursScreen(),
          ),
          Destination(
            chemin: '/professeur/charge-horaire',
            libelle: 'Ma charge horaire',
            icone: Icons.timelapse_rounded,
            construire: (_) => const MaChargeHoraireScreen(),
          ),
          Destination(
            chemin: '/professeur/mes-cours/planning',
            libelle: 'Horaire',
            icone: Icons.calendar_month_rounded,
            iconeContour: Icons.calendar_month_outlined,
            construire: (_) => const PlanningCoursScreen(),
          ),
          Destination(
            chemin: '/professeur/mes-etudiants',
            libelle: 'Mes étudiants',
            icone: Icons.school_rounded,
            construire: (_) => const MesEtudiantsScreen(),
          ),
          // Confier ses cours pendant une absence, sans prêter son compte.
          Destination(
            chemin: '/professeur/delegations',
            libelle: 'Suppléance',
            icone: Icons.people_alt_rounded,
            iconeContour: Icons.people_alt_outlined,
            construire: (_) => const DelegationsScreen(),
          ),
          ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'prof-presences',
        libelle: 'Présences',
        destinations: [
          _profSmartPresence,
          Destination(
            chemin: '/professeur/presences/saisie',
            libelle: 'Saisie manuelle',
            icone: Icons.fact_check_rounded,
            construire: (_) => const SaisiePresencesScreen(),
          ),
          Destination(
            chemin: '/professeur/presences/historique',
            libelle: 'Historique',
            icone: Icons.history_rounded,
            construire: (_) => const HistoriquePresencesScreen(),
          ),
          Destination(
            chemin: '/professeur/presences/statistiques',
            libelle: 'Statistiques',
            icone: Icons.pie_chart_rounded,
            construire: (_) =>
                const HistoriquePresencesScreen(statistiques: true),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'prof-notes',
        libelle: 'Cotes',
        destinations: [
          _profSaisieNotes,
          Destination(
            chemin: '/professeur/notes/import',
            libelle: 'Importer des cotes',
            icone: Icons.upload_file_rounded,
            construire: (_) => const ImportNotesScreen(),
          ),
          Destination(
            chemin: '/professeur/notes/export',
            libelle: 'Exporter les cotes',
            icone: Icons.download_rounded,
            construire: (_) => const ExportNotesScreen(),
          ),
          Destination(
            chemin: '/professeur/notes/historique',
            libelle: 'Historique des cotes',
            icone: Icons.history_rounded,
            construire: (_) => const HistoriqueNotesScreen(),
          ),
          Destination(
            chemin: '/professeur/deliberation',
            libelle: 'Suivi de mes cotes',
            icone: Icons.balance_rounded,
            construire: (_) => const DeliberationProfesseurScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'prof-evaluations',
        libelle: 'Évaluations',
        destinations: [
          Destination(
            chemin: '/professeur/evaluations/interrogations',
            libelle: 'Interrogations',
            icone: Icons.edit_rounded,
            construire: (_) => const InterrogationsScreen(),
          ),
          Destination(
            chemin: '/professeur/evaluations/tp-td',
            libelle: 'TP / TD',
            icone: Icons.science_rounded,
            construire: (_) => const TravauxPratiquesScreen(),
          ),
          Destination(
            chemin: '/professeur/evaluations/examens',
            libelle: 'Examens programmés',
            icone: Icons.assignment_turned_in_rounded,
            construire: (_) => const ExamensScreen(),
          ),
          Destination(
            chemin: '/professeur/evaluations/baremes',
            libelle: 'Pondération des cotes',
            icone: Icons.balance_rounded,
            construire: (_) => const BaremesScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'prof-encadrement',
        libelle: 'Direction des travaux',
        destinations: [
          Destination(
            chemin: '/professeur/tfc/sujets',
            libelle: 'Sujets de fin de cycle',
            icone: Icons.lightbulb_rounded,
            construire: (_) => const SujetsTfcScreen(),
          ),
          Destination(
            chemin: '/professeur/tfc/encadrements',
            libelle: 'Travaux dirigés',
            icone: Icons.supervisor_account_rounded,
            construire: (_) => const EncadrementsScreen(),
          ),
          Destination(
            chemin: '/professeur/tfc/suivi',
            libelle: 'Avancement des travaux',
            icone: Icons.trending_up_rounded,
            construire: (_) => const SuiviTfcScreen(),
          ),
          Destination(
            chemin: '/professeur/stages/validation',
            libelle: 'Stages à valider',
            icone: Icons.fact_check_rounded,
            construire: (_) => const StagesValidationScreen(),
          ),
          Destination(
            chemin: '/professeur/stages/suivi',
            libelle: 'Suivi des stages',
            icone: Icons.route_rounded,
            construire: (_) => const StagesSuiviScreen(),
          ),
          Destination(
            chemin: '/professeur/stages/rapports',
            libelle: 'Rapports de stage',
            icone: Icons.description_rounded,
            construire: (_) => const RapportsStagesScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'prof-recherche',
        libelle: 'Recherche',
        destinations: [
          Destination(
            chemin: '/professeur/recherche/publications',
            libelle: 'Publications',
            icone: Icons.article_rounded,
            construire: (_) => const PublicationsScreen(),
          ),
          Destination(
            chemin: '/professeur/recherche/projets',
            libelle: 'Projets',
            icone: Icons.science_rounded,
            construire: (_) => const ProjetsRechercheScreen(),
          ),
          Destination(
            chemin: '/professeur/recherche/conferences',
            libelle: 'Conférences',
            icone: Icons.campaign_rounded,
            construire: (_) => const ConferencesScreen(),
          ),
          Destination(
            chemin: '/professeur/recherche/laboratoires',
            libelle: 'Laboratoires',
            icone: Icons.biotech_rounded,
            construire: (_) => const LaboratoiresScreen(),
          ),
        ],
      ),
    ),
    EntreeModule(
      ModuleMenu(
        cle: 'prof-rapports',
        libelle: 'Rapports',
        destinations: [
          Destination(
            chemin: '/professeur/rapports/reussite',
            libelle: 'Réussite',
            icone: Icons.emoji_events_rounded,
            construire: (_) =>
                const RapportProfesseurScreen(type: TypeRapport.reussite),
          ),
          Destination(
            chemin: '/professeur/rapports/presences',
            libelle: 'Présences',
            icone: Icons.check_circle_rounded,
            construire: (_) =>
                const RapportProfesseurScreen(type: TypeRapport.presences),
          ),
          Destination(
            chemin: '/professeur/rapports/notes',
            libelle: 'Résultats du cours',
            icone: Icons.bar_chart_rounded,
            construire: (_) =>
                const RapportProfesseurScreen(type: TypeRapport.notes),
          ),
        ],
      ),
    ),
    EntreeModule(ModuleMenu(cle: 'prof-communication', libelle: 'Communication', destinations: [Destination(
            chemin: '/professeur/calendrier',
            libelle: 'Calendrier',
            icone: Icons.event_note_rounded,
            construire: (_) => const CalendrierScreen(),
          ), Destination(
            chemin: '/professeur/messagerie',
            libelle: 'Messagerie',
            icone: Icons.mail_rounded,
            iconeContour: Icons.mail_outline_rounded,
            construire: (_) => const MessagerieScreen(),
          )])),
    EntreeModule(
      ModuleMenu(
        cle: 'prof-compte',
        libelle: 'Mon espace',
        destinations: [
          Destination(
            chemin: '/professeur/bibliotheque',
            libelle: 'Bibliothèque',
            icone: Icons.local_library_rounded,
            construire: (_) => const BibliothequeScreen(),
          ),
          Destination(
            chemin: '/professeur/parametres',
            libelle: 'Paramètres',
            icone: Icons.settings_rounded,
            construire: (_) => const ParametresProfesseurScreen(),
          ),
          Destination(
            chemin: '/professeur/documents/contrats',
            libelle: 'Mes engagements',
            icone: Icons.assignment_ind_rounded,
            construire: (_) => const MesContratsScreen(),
          ),
        ],
      ),
    ),
  ];

  // ═══════════════════════════════════════════════════════════
  // Destinations atteignables sans figurer au menu
  // ═══════════════════════════════════════════════════════════

  /// Pages ouvertes depuis un tableau de bord ou une notification, mais que le
  /// menu du web n'expose pas non plus. Elles sont routables : sans cela, une
  /// tuile du tableau de bord retomberait sur « écran inconnu ».
  static final List<Destination> horsMenu = [
    Destination(
      chemin: '/notifications',
      libelle: 'Notifications',
      icone: Icons.notifications_rounded,
      construire: (_) => const NotificationsScreen(),
    ),
    Destination(
      chemin: '/etudiant/documents-officiels',
      libelle: 'Documents délivrés',
      icone: Icons.verified_rounded,
      construire: (_) => const DocumentsOfficielsScreen(),
    ),
    _etudiantMarquerPresence,
    Destination(
      chemin: '/etudiant/presences/scanner',
      libelle: 'Scanner QR',
      icone: Icons.qr_code_scanner_rounded,
      construire: (_) => const EtudiantSmartPresenceScreen(),
    ),
    // Retirés des menus le 30/12/2026, écrans conservés : le serveur ne les
    // fait pas vivre. Les remettre dans une section suffit à les rouvrir.
    Destination(
      chemin: '/etudiant/vie-universitaire',
      libelle: 'Vie universitaire',
      icone: Icons.groups_rounded,
      construire: (_) => const VieUniversitaireScreen(),
    ),
    Destination(
      chemin: '/etudiant/emploi',
      libelle: 'Jobs universitaires',
      icone: Icons.work_rounded,
      construire: (_) => const JobsUniversitairesScreen(),
    ),
    Destination(
      chemin: '/etudiant/equivalences-diplomes',
      libelle: 'Équivalences',
      icone: Icons.workspace_premium_rounded,
      construire: (_) => const EquivalencesScreen(),
    ),
    Destination(
      chemin: '/etudiant/evaluer-mes-cours',
      libelle: 'Évaluer mes cours',
      icone: Icons.star_rounded,
      construire: (_) => const EvaluationEnseignantsScreen(),
    ),
    Destination(
      chemin: '/professeur/mon-evaluation',
      libelle: 'Mon évaluation',
      icone: Icons.star_rounded,
      construire: (_) => const MonEvaluationScreen(),
    ),
  ];
}
