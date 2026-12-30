import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/professeur/classe_cours.dart';
import '../../../../data/services/professeur_pedagogie_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/portail_widgets.dart';
import '../../../../core/utils/export_liste.dart';
import '../../commun/ecran_ressource.dart';

/// Étudiants d'une classe, pour un cours donné (`/api/cours/{id}/etudiants`).
class EtudiantsCoursScreen extends StatelessWidget {
  final ClasseCours classe;

  const EtudiantsCoursScreen({
    super.key,
    required this.classe,
  });

  @override
  Widget build(BuildContext context) {
    final service = context.read<ProfesseurPedagogieService>();

    return EcranRessource(
      titre: 'Étudiants du cours',
      sousTitre: classe.libelle,
      messageVide: 'Aucun étudiant inscrit dans cette classe.',
      // La liste d'appel sur papier : matricule, nom, promotion. Ni icone
      // ni pastille — ce qui se lit a l'ecran n'est pas ce qui s'imprime.
      colonnesExport: [
        ColonneExport(
          libelle: 'Matricule',
          valeur: (l) => '${l['matricule'] ?? ''}',
        ),
        ColonneExport(
          libelle: 'Nom et prenom',
          valeur: (l) => ['${l['prenom'] ?? ''}', '${l['nom'] ?? ''}']
              .where((v) => v.isNotEmpty)
              .join(' '),
        ),
        ColonneExport(
          libelle: 'Promotion',
          valeur: (l) => '${l['promotion'] ?? ''}',
        ),
        ColonneExport(
          libelle: 'Filiere',
          valeur: (l) => '${l['filiere'] ?? ''}',
        ),
      ],
      charger: () => service.etudiantsDeLaClasse(classe),
      description: DescriptionFiche(
        icone: Icons.groups_rounded,
        titre: (f) => [f.texte('prenom'), f.texte('nom')]
            .where((v) => v.isNotEmpty)
            .join(' '),
        sousTitre: (f) => f.texteOuNul('matricule'),
        // Repasse ce cours au titre d'une dette LMD (UE non validée d'un
        // niveau antérieur) : l'enseignant doit le savoir en notant.
        statut: (f) => f.donnees['dette'] == true
            ? (
                ['Dette', f.texte('niveauOrigineDette'), f.texte('anneeOrigineDette')]
                    .where((v) => v.isNotEmpty)
                    .join(' '),
                AppTheme.statutOrange,
              )
            : null,
        details: (f) => [
          LigneDetail(libelle: 'Promotion', valeur: f.texte('promotion')),
          LigneDetail(libelle: 'Filière', valeur: f.texte('filiere')),
        ],
      ),
    );
  }
}

/// Tous les étudiants que l'enseignant peut atteindre, tous cours confondus
/// (`/api/professeur/etudiants/{id}`).
class MesEtudiantsScreen extends StatelessWidget {
  const MesEtudiantsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<ProfesseurPedagogieService>();
    final professeurId = context.read<AuthProvider>().user?.id ?? '';

    return EcranRessource(
      titre: 'Mes étudiants',
      sousTitre: 'Tous cours confondus',
      messageVide: 'Aucun étudiant trouvé.',
      // La liste d'appel sur papier : matricule, nom, promotion. Ni icone
      // ni pastille — ce qui se lit a l'ecran n'est pas ce qui s'imprime.
      colonnesExport: [
        ColonneExport(
          libelle: 'Matricule',
          valeur: (l) => '${l['matricule'] ?? ''}',
        ),
        ColonneExport(
          libelle: 'Nom et prenom',
          valeur: (l) => ['${l['prenom'] ?? ''}', '${l['nom'] ?? ''}']
              .where((v) => v.isNotEmpty)
              .join(' '),
        ),
        ColonneExport(
          libelle: 'Promotion',
          valeur: (l) => '${l['promotion'] ?? ''}',
        ),
        ColonneExport(
          libelle: 'Vacation',
          valeur: (l) => '${l['vacation'] ?? ''}',
        ),
        ColonneExport(
          libelle: 'Filiere',
          valeur: (l) => '${l['filiere'] ?? ''}',
        ),
      ],
      charger: () => service.mesEtudiants(professeurId),
      description: DescriptionFiche(
        icone: Icons.school_rounded,
        titre: (f) => [f.texte('prenom'), f.texte('nom')]
            .where((v) => v.isNotEmpty)
            .join(' '),
        sousTitre: (f) => f.texteOuNul('matricule'),
        statut: (f) {
          final nb = f.entier('nbNotes');
          return (
            '$nb cote${nb > 1 ? 's' : ''}',
            nb > 0 ? AppTheme.statutVert : AppTheme.statutNavy,
          );
        },
        details: (f) => [
          LigneDetail(libelle: 'Promotion', valeur: f.texte('promotion')),
          LigneDetail(
            libelle: 'Vacation',
            valeur: f.texte('vacation', defaut: '–'),
          ),
          LigneDetail(libelle: 'Filière', valeur: f.texte('filiere')),
        ],
      ),
    );
  }
}
