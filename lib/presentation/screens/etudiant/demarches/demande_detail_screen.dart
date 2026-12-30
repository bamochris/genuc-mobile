import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../../data/services/fichiers_prives.dart';
import '../../../widgets/portail_widgets.dart';
import 'demarches_screens.dart' show libelleTypeDemande, statutDemande;

/// Une étape du circuit : son nom, sa date et ce qui a été décidé.
typedef EtapeDemande = ({String titre, String? date, String texte});

const _avis = {
  'FAVORABLE': 'Avis favorable',
  'FAVORABLE_SOUS_CONDITIONS': 'Avis favorable sous conditions',
  'DEMANDE_COMPLEMENTS': 'Compléments demandés',
  'REFUS': 'Refus motivé',
};

/// Étapes déjà franchies et étape en cours, comme `DemandeTimeline.jsx`.
List<EtapeDemande> etapesDemande(Fiche d) {
  final statut = d.texte('statut');
  // Au stade de la validation finale, un avis absent ne viendra plus.
  final manquant = statut == 'EN_VALIDATION_SG' ? 'Non rendu' : 'En attente';

  EtapeDemande etape(String titre, String suffixe) {
    final avis = d.texte('avis$suffixe');
    final conditions = d.texte('conditions$suffixe');
    return (
      titre: titre,
      date: d.texteOuNul('dateAvis$suffixe'),
      texte: avis.isEmpty
          ? manquant
          : [
              _avis[avis] ?? avis,
              d.texte('commentaire$suffixe'),
              if (conditions.isNotEmpty) 'Conditions : $conditions',
            ].where((t) => t.isNotEmpty).join('\n'),
    );
  }

  return [
    if (statut == 'BROUILLON')
      (
        titre: 'Demande enregistrée',
        date: d.texteOuNul('creeLe'),
        texte: 'Pas encore soumise',
      )
    else
      (titre: 'Demande soumise', date: d.texteOuNul('creeLe'), texte: ''),
    if (d.texte('avisAppariteur').isNotEmpty ||
        const {'EN_VERIFICATION_ADMIN', 'COMPLEMENTS_DEMANDES'}
            .contains(statut))
      etape('Vérification administrative', 'Appariteur'),
    if (d.texte('avisChefDepartement').isNotEmpty ||
        const {'EN_AVIS_DEPARTEMENT', 'EN_AVIS_DOYEN', 'EN_VALIDATION_SG'}
            .contains(statut))
      etape('Avis du département', 'ChefDepartement'),
    if (d.texte('avisDoyen').isNotEmpty ||
        statut == 'EN_AVIS_DOYEN' ||
        (statut == 'EN_VALIDATION_SG' &&
            const {'CHANGEMENT_FILIERE', 'REORIENTATION'}
                .contains(d.texte('typeDemande'))))
      etape('Avis du responsable', 'Doyen'),
    if (statut == 'ANNULEE')
      (titre: 'Demande annulée', date: null, texte: '')
    else
      (
        titre: 'Validation finale',
        date: d.texteOuNul('valideeLe', alias: const ['dateDecisionFinale']),
        texte: [
          switch (statut) {
            'VALIDEE' => 'Demande validée',
            'REFUSEE' => 'Demande refusée',
            _ => 'En attente',
          },
          d.texte('commentaireFinal'),
        ].where((t) => t.isNotEmpty).join('\n'),
      ),
  ];
}

class DemandeDetailScreen extends StatefulWidget {
  final String id;

  const DemandeDetailScreen({super.key, required this.id});

  @override
  State<DemandeDetailScreen> createState() => _DemandeDetailScreenState();
}

class _DemandeDetailScreenState extends State<DemandeDetailScreen> {
  Fiche? _demande;

  /// `null` : la lecture des pièces a échoué, ce qui n'est pas « aucune ».
  List<Fiche>? _pieces;
  bool _chargement = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    final service = context.read<EtudiantAcademiqueService>();
    try {
      final demande = await service.demande(widget.id);
      List<Fiche>? pieces;
      try {
        pieces = await service.piecesDemande(widget.id);
      } on ApiException {
        pieces = null;
      }
      if (!mounted) return;
      setState(() {
        _demande = demande;
        _pieces = pieces;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    } finally {
      if (mounted) setState(() => _chargement = false);
    }
  }

  Future<void> _ouvrirPiece(Fiche piece) async {
    final messager = ScaffoldMessenger.of(context);
    try {
      await context.read<EtudiantAcademiqueService>().ouvrirRessource(
            piece.texte('urlFichier'),
            nomPropose: piece.texte('nomFichier'),
          );
    } on ApiException catch (e) {
      messager.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _demande ?? const Fiche({});
    final statut = statutDemande(d.texte('statut'));
    final discret =
        TextStyle(fontSize: 14, color: AppTheme.textSecondaryOf(context));

    return PagePortail(
      titre: 'Détail de la demande',
      onRafraichir: _charger,
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: d.donnees.isEmpty,
        messageVide: 'Demande introuvable.',
        onReessayer: _charger,
        enfant: ListView(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text(libelleTypeDemande(d.texte('typeDemande')),
                style: Theme.of(context).textTheme.titleLarge),
            Text('Demande ${d.texte('numeroDemande')}', style: discret),
            if (statut != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Pastille(texte: statut.$1, couleur: statut.$2),
              ),
            ],
            const SizedBox(height: 16),
            CartePortail(
              child: Column(
                children: [
                  for (final (libelle, valeur) in [
                    ('Introduite le', formatDate(d.texteOuNul('creeLe'))),
                    ('Objet', d.texte('motif')),
                    ('Justification', d.texte('justificationEtudiant')),
                    ('Filière actuelle', d.texte('filiereActuelleNom')),
                    ('Promotion actuelle', d.texte('promotionActuelleNom')),
                    ('Option actuelle', d.texte('mentionActuelle')),
                    ('Vacation actuelle', d.texte('vacationActuelleNom')),
                    ('Filière souhaitée', d.texte('filiereSouhaiteeNom')),
                    ('Promotion d\'accueil', d.texte('promotionSouhaiteeNom')),
                    ('Option souhaitée', d.texte('mentionSouhaitee')),
                    ('Vacation souhaitée', d.texte('vacationSouhaiteeNom')),
                  ])
                    if (valeur.isNotEmpty)
                      LigneDetail(libelle: libelle, valeur: valeur),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const EnteteSection(titre: 'Étapes de validation'),
            CartePortail(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final e in etapesDemande(d))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [e.titre, if (e.date != null) formatDate(e.date)]
                                .join(', '),
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                          if (e.texte.isNotEmpty) Text(e.texte, style: discret),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const EnteteSection(titre: 'Pièces jointes'),
            if (_pieces == null)
              Text('Les pièces jointes n\'ont pas pu être chargées.',
                  style: discret)
            else if (_pieces!.isEmpty)
              Text('Aucune pièce jointe.', style: discret)
            else
              for (final p in _pieces!)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton(
                    onPressed: () => _ouvrirPiece(p),
                    child: Text(p.texte('nomFichier', defaut: 'Pièce jointe')),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
