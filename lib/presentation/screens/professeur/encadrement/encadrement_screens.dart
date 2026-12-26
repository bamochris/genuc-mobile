import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/professeur_pedagogie_service.dart';
import '../../../providers/annees_academiques_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/formulaire_dynamique.dart';
import '../../../widgets/portail_widgets.dart';
import '../../commun/ecran_ressource.dart';

/// Module « Encadrement » du portail enseignant : sujets de TFC, encadrements,
/// suivi des mémoires, et validation des stages.
///
/// Six pages web pour un même métier — accompagner un étudiant sur un travail
/// long. Elles reposent toutes sur [EcranRessource] et ne déclarent que leur
/// contrat : source, colonnes, actions.

// ─────────────────────────────────────────────────────────────
// TFC : sujets proposés
// ─────────────────────────────────────────────────────────────

class SujetsTfcScreen extends StatelessWidget {
  const SujetsTfcScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<ProfesseurPedagogieService>();
    final professeurId = context.read<AuthProvider>().user?.id ?? '';

    return EcranRessource(
      titre: 'Sujets de fin de cycle',
      sousTitre: 'Examinés par le département avant attribution',
      libelleCreation: 'Proposer un sujet',
      messageVide: 'Aucun sujet proposé.',
      charger: () => service.sujetsTfc(professeurId),
      description: DescriptionFiche(
        icone: Icons.lightbulb_rounded,
        titre: (f) => f.texte('titre', defaut: 'Sujet'),
        sousTitre: (f) => f.texteOuNul('description'),
        statut: (f) => _statutSujet(f),
        details: (f) => [
          LigneDetail(libelle: 'Domaine', valeur: f.texte('domaine')),
          LigneDetail(libelle: 'Année d\'études', valeur: f.texte('niveau')),
          if (f.texte('motifRefus').isNotEmpty)
            LigneDetail(libelle: 'Motif du refus', valeur: f.texte('motifRefus')),
        ],
      ),
      champsCreation: const [
        ChampFormulaire(cle: 'titre', libelle: 'Titre du sujet', obligatoire: true),
        ChampFormulaire(
          cle: 'description',
          libelle: 'Description',
          type: TypeChamp.multiligne,
          obligatoire: true,
        ),
        ChampFormulaire(cle: 'domaine', libelle: 'Domaine'),
        ChampFormulaire(
          cle: 'niveau',
          libelle: 'Année d\'études',
          type: TypeChamp.liste,
          valeurInitiale: 'L3',
          options: {
            'G3': 'G3, graduat (ancien système)',
            'L2': 'L2, licence (ancien système)',
            'L3': 'L3, licence (LMD)',
            'M2': 'M2, master (LMD)',
          },
        ),
      ],
      onCreer: (valeurs) => service.proposerSujet({
        ...valeurs,
        'professeurId': professeurId,
      }),
    );
  }

  /// Le département statue sur le sujet ; le professeur ne le valide pas.
  static (String, Color)? _statutSujet(Fiche f) =>
      switch (f.texte('statut')) {
        'PROPOSE' => ('En examen au département', AppTheme.statutOrange),
        'VALIDE' => ('Validé', AppTheme.statutVert),
        'REFUSE' => ('Refusé', AppTheme.statutRouge),
        'ATTRIBUE' => ('Attribué', AppTheme.statutBleu),
        '' => null,
        final autre => (autre.replaceAll('_', ' '), AppTheme.statutNavy),
      };
}

// ─────────────────────────────────────────────────────────────
// TFC : encadrements
// ─────────────────────────────────────────────────────────────

class EncadrementsScreen extends StatelessWidget {
  const EncadrementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<ProfesseurPedagogieService>();
    final professeurId = context.read<AuthProvider>().user?.id ?? '';

    return EcranRessource(
      titre: 'Travaux dirigés',
      sousTitre: 'Étudiants dont je dirige le travail',
      messageVide: 'Aucun encadrement en cours.',
      libelleCreation: 'Attribuer un sujet',
      optionsDynamiques: {
        'etudiantId': () async => {
              for (final e in await service.etudiantsAEncadrer(professeurId))
                e.id: '${e.texte('matricule')} - ${e.texte('prenom')} '
                    '${e.texte('nom')}',
            },
        'sujetId': () async => {
              for (final s in await service.sujetsTfc(professeurId))
                if (s.texte('statut') == 'VALIDE') s.id: s.texte('titre'),
            },
      },
      champsCreation: const [
        ChampFormulaire(
          cle: 'etudiantId',
          libelle: 'Étudiant',
          type: TypeChamp.liste,
          obligatoire: true,
        ),
        ChampFormulaire(
          cle: 'sujetId',
          libelle: 'Sujet validé par le département',
          type: TypeChamp.liste,
          obligatoire: true,
        ),
      ],
      onCreer: (valeurs) async {
        final auth = context.read<AuthProvider>();
        final annees = context.read<AnneesAcademiquesProvider>();
        await annees.charger(role: auth.user?.role);
        final annee = annees.anneeParDefaut;
        if (annee == null) {
          throw const ApiException('Aucune année académique n\'est ouverte.');
        }
        await service.creerEncadrement({
          ...valeurs,
          'annee': annee,
          'professeurId': professeurId,
          'professeurNom': auth.user?.nomComplet,
        });
      },
      charger: () => service.encadrements(professeurId),
      description: DescriptionFiche(
        icone: Icons.supervisor_account_rounded,
        titre: (f) => f.texte(
          'etudiantNom',
          alias: const ['etudiant', 'nomEtudiant'],
          defaut: 'Étudiant',
        ),
        sousTitre: (f) => f.texteOuNul('sujet', alias: const ['titre']),
        statut: (f) => _statutEncadrement(f.texte('statut')),
        details: (f) => [
          LigneDetail(
            libelle: 'Type',
            valeur: f.texte('libelleType', alias: const ['type']),
          ),
          LigneDetail(libelle: 'Année', valeur: f.texte('annee')),
          if (f.texte('dateSoutenance').isNotEmpty)
            LigneDetail(
              libelle: 'Défense',
              valeur: [
                formatDate(f.texteOuNul('dateSoutenance')),
                if (f.texte('coteSoutenance').isNotEmpty)
                  '${f.texte('coteSoutenance')}/20',
              ].join(', '),
            ),
        ],
      ),
      actions: [
        ActionFiche(
          libelle: 'Défense',
          icone: Icons.task_alt_rounded,
          couleur: AppTheme.statutVert,
          visiblePour: (f) => f.texte('statut') == 'EN_COURS',
          executer: (contexte, fiche) async {
            final defense = await DialogueFormulaire.ouvrir(
              contexte,
              titre: 'Défense de ${fiche.texte('etudiant')}',
              champs: const [
                ChampFormulaire(
                  cle: 'dateDefense',
                  libelle: 'Date de la défense',
                  type: TypeChamp.date,
                  obligatoire: true,
                ),
                ChampFormulaire(
                  cle: 'cote',
                  libelle: 'Cote du jury /20',
                  type: TypeChamp.decimal,
                  obligatoire: true,
                  minimum: 0,
                  maximum: 20,
                ),
              ],
            );
            if (defense == null) return;
            await service.changerStatutEncadrement(
              fiche.id,
              'SOUTENU',
              defense: defense,
            );
          },
        ),
        ActionFiche(
          libelle: 'Rejeter',
          icone: Icons.close_rounded,
          couleur: AppTheme.statutRouge,
          visiblePour: (f) => f.texte('statut') == 'EN_COURS',
          executer: (contexte, fiche) =>
              service.changerStatutEncadrement(fiche.id, 'REJETE'),
        ),
      ],
    );
  }

  static (String, Color)? _statutEncadrement(String code) =>
      switch (code.toUpperCase()) {
        'EN_ATTENTE' => ('En attente', AppTheme.statutOrange),
        'EN_COURS' => ('En cours', AppTheme.statutBleu),
        'SOUTENU' => ('Défendu', AppTheme.statutVert),
        'VALIDE' => ('Validé', AppTheme.statutVert),
        'REJETE' => ('Rejeté', AppTheme.statutRouge),
        '' => null,
        _ => (code.replaceAll('_', ' '), AppTheme.statutNavy),
      };
}

// ─────────────────────────────────────────────────────────────
// TFC : suivi des mémoires
// ─────────────────────────────────────────────────────────────

class SuiviTfcScreen extends StatelessWidget {
  const SuiviTfcScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<ProfesseurPedagogieService>();
    final professeurId = context.read<AuthProvider>().user?.id ?? '';

    return EcranRessource(
      titre: 'Avancement des travaux',
      sousTitre: 'Progression et retours',
      messageVide: 'Aucun mémoire suivi.',
      charger: () => service.suiviMemoires(professeurId),
      description: DescriptionFiche(
        icone: Icons.trending_up_rounded,
        titre: (f) => f.texte(
          'etudiantNom',
          alias: const ['etudiant'],
          defaut: 'Étudiant',
        ),
        sousTitre: (f) => f.texteOuNul('titre', alias: const ['sujet']),
        statut: (f) {
          final progression = f.entier('progression');
          return (
            '$progression %',
            progression >= 80
                ? AppTheme.statutVert
                : progression >= 40
                    ? AppTheme.statutBleu
                    : AppTheme.statutOrange,
          );
        },
        details: (f) => [
          LigneDetail(
            libelle: 'Dernier dépôt',
            valeur: formatDate(f.texteOuNul('dateDepot')),
          ),
          LigneDetail(
            libelle: 'Soutenance',
            valeur: formatDate(f.texteOuNul('dateSoutenance')),
          ),
        ],
      ),
      actions: [
        ActionFiche(
          libelle: 'Progression',
          icone: Icons.tune_rounded,
          executer: (contexte, fiche) async {
            final valeurs = await DialogueFormulaire.ouvrir(
              contexte,
              titre: 'Mettre à jour la progression',
              champs: [
                ChampFormulaire(
                  cle: 'progression',
                  libelle: 'Progression (%)',
                  type: TypeChamp.nombre,
                  obligatoire: true,
                  valeurInitiale: fiche.entier('progression'),
                  minimum: 0,
                  maximum: 100,
                ),
              ],
            );
            if (valeurs == null) return;
            await service.majProgressionMemoire(
              fiche.id,
              (valeurs['progression'] as num).round(),
            );
          },
        ),
        ActionFiche(
          libelle: 'Commenter',
          icone: Icons.comment_rounded,
          couleur: AppTheme.statutViolet,
          executer: (contexte, fiche) async {
            final valeurs = await DialogueFormulaire.ouvrir(
              contexte,
              titre: 'Retour à l\'étudiant',
              libelleValidation: 'Envoyer',
              champs: const [
                ChampFormulaire(
                  cle: 'commentaire',
                  libelle: 'Commentaire',
                  type: TypeChamp.multiligne,
                  obligatoire: true,
                ),
              ],
            );
            if (valeurs == null) return;
            await service.commenterMemoire(
              fiche.id,
              valeurs['commentaire'].toString(),
            );
          },
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Stages : validation, suivi, rapports
// ─────────────────────────────────────────────────────────────

class StagesValidationScreen extends StatelessWidget {
  const StagesValidationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<ProfesseurPedagogieService>();
    final professeurId = context.read<AuthProvider>().user?.id ?? '';

    return EcranRessource(
      titre: 'Stages à valider',
      sousTitre: 'Conventions en attente de mon avis',
      messageVide: 'Aucun stage en attente de validation.',
      charger: () => service.stagesAValider(professeurId),
      description: DescriptionFiche(
        icone: Icons.fact_check_rounded,
        titre: (f) => f.texte('etudiantNom', alias: const ['etudiant'], defaut: 'Étudiant'),
        sousTitre: (f) => f.texteOuNul('entreprise', alias: const ['organisme']),
        statut: (f) => _statutStage(f.texte('statut')),
        details: (f) => [
          LigneDetail(libelle: 'Poste', valeur: f.texte('poste')),
          LigneDetail(
            libelle: 'Période',
            valeur: [
              formatDate(f.texteOuNul('dateDebut')),
              formatDate(f.texteOuNul('dateFin')),
            ].where((d) => d != '—').join(' → '),
          ),
          LigneDetail(libelle: 'Lieu', valeur: f.texte('lieu')),
        ],
      ),
      actions: [
        ActionFiche(
          libelle: 'Valider',
          icone: Icons.check_circle_rounded,
          couleur: AppTheme.statutVert,
          executer: (contexte, fiche) => service.validerStage(fiche.id),
        ),
        ActionFiche(
          libelle: 'Rejeter',
          icone: Icons.cancel_rounded,
          couleur: AppTheme.statutRouge,
          executer: (contexte, fiche) async {
            // Le motif est exigé par le serveur : sans lui, l'étudiant reçoit
            // un refus sans savoir quoi corriger.
            final valeurs = await DialogueFormulaire.ouvrir(
              contexte,
              titre: 'Motif du rejet',
              libelleValidation: 'Rejeter',
              champs: const [
                ChampFormulaire(
                  cle: 'motif',
                  libelle: 'Motif',
                  type: TypeChamp.multiligne,
                  obligatoire: true,
                ),
              ],
            );
            if (valeurs == null) return;
            await service.rejeterStage(fiche.id, valeurs['motif'].toString());
          },
        ),
      ],
    );
  }
}

class StagesSuiviScreen extends StatelessWidget {
  const StagesSuiviScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<ProfesseurPedagogieService>();
    final professeurId = context.read<AuthProvider>().user?.id ?? '';

    return EcranRessource(
      titre: 'Suivi des stages',
      sousTitre: 'Stages en cours sous ma responsabilité',
      messageVide: 'Aucun stage en cours.',
      charger: () => service.suiviStages(professeurId),
      description: DescriptionFiche(
        icone: Icons.route_rounded,
        titre: (f) => f.texte('etudiantNom', alias: const ['etudiant'], defaut: 'Étudiant'),
        sousTitre: (f) => f.texteOuNul('entreprise', alias: const ['organisme']),
        statut: (f) => _statutStage(f.texte('statut')),
        details: (f) => [
          LigneDetail(libelle: 'Encadreur entreprise', valeur: f.texte('encadreur')),
          LigneDetail(
            libelle: 'Période',
            valeur: [
              formatDate(f.texteOuNul('dateDebut')),
              formatDate(f.texteOuNul('dateFin')),
            ].where((d) => d != '—').join(' → '),
          ),
          if (f.contient('progression'))
            LigneDetail(
              libelle: 'Progression',
              valeur: '${f.entier('progression')} %',
            ),
        ],
      ),
    );
  }
}

class RapportsStagesScreen extends StatelessWidget {
  const RapportsStagesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<ProfesseurPedagogieService>();
    final professeurId = context.read<AuthProvider>().user?.id ?? '';

    return EcranRessource(
      titre: 'Rapports de stage',
      sousTitre: 'À lire et à noter',
      messageVide: 'Aucun rapport déposé.',
      charger: () => service.rapportsStages(professeurId),
      description: DescriptionFiche(
        icone: Icons.description_rounded,
        titre: (f) => f.texte('etudiantNom', alias: const ['etudiant'], defaut: 'Étudiant'),
        sousTitre: (f) => f.texteOuNul('titre', alias: const ['entreprise']),
        statut: (f) => f.decimalOuNul('note') != null
            ? ('Noté ${f.decimal('note').toStringAsFixed(1)}', AppTheme.statutVert)
            : ('À évaluer', AppTheme.statutOrange),
        details: (f) => [
          LigneDetail(
            libelle: 'Déposé le',
            valeur: formatDate(f.texteOuNul('dateDepot')),
          ),
          if (f.texte('commentaire').isNotEmpty)
            LigneDetail(libelle: 'Mon retour', valeur: f.texte('commentaire')),
        ],
      ),
      actions: [
        ActionFiche(
          libelle: 'Évaluer',
          icone: Icons.grading_rounded,
          couleur: AppTheme.statutVert,
          visiblePour: (f) => f.decimalOuNul('note') == null,
          executer: (contexte, fiche) async {
            final valeurs = await DialogueFormulaire.ouvrir(
              contexte,
              titre: 'Évaluer ce rapport',
              champs: const [
                ChampFormulaire(
                  cle: 'note',
                  libelle: 'Note sur 20',
                  type: TypeChamp.decimal,
                  obligatoire: true,
                  minimum: 0,
                  maximum: 20,
                ),
                ChampFormulaire(
                  cle: 'commentaire',
                  libelle: 'Commentaire',
                  type: TypeChamp.multiligne,
                ),
              ],
            );
            if (valeurs == null) return;
            await service.validerRapportStage(
              fiche.id,
              note: valeurs['note'] as num?,
              commentaire: valeurs['commentaire']?.toString(),
            );
          },
        ),
      ],
    );
  }
}

(String, Color)? _statutStage(String code) => switch (code.toUpperCase()) {
      'EN_ATTENTE' || 'SOUMIS' => ('En attente', AppTheme.statutOrange),
      'VALIDE' || 'ACCEPTE' => ('Validé', AppTheme.statutVert),
      'EN_COURS' => ('En cours', AppTheme.statutBleu),
      'REJETE' || 'REFUSE' => ('Rejeté', AppTheme.statutRouge),
      'TERMINE' => ('Terminé', AppTheme.statutNavy),
      '' => null,
      _ => (code.replaceAll('_', ' '), AppTheme.statutNavy),
    };
