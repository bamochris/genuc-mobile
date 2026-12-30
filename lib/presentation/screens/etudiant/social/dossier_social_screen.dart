import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fichiers.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/formulaire_dynamique.dart';
import '../../../widgets/portail_widgets.dart';
import '../travaux/travaux_tfc_stages_screens.dart' show verifierTaille;

const _bourses = {
  'EXCELLENCE': 'Bourse d\'excellence',
  'SOCIALE': 'Bourse sociale',
  'SPORTIVE': 'Bourse sportive',
  'CULTURELLE': 'Bourse culturelle',
  'MERITE': 'Bourse au mérite',
};

const _situations = {
  'CELIBATAIRE': 'Célibataire',
  'MARIE': 'Marié(e)',
  'DIVORCE': 'Divorcé(e)',
  'VEUF': 'Veuf ou veuve',
};

/// Pièces du dossier : le champ garde l'adresse du fichier déjà envoyé.
const _pieces = {
  'urlCertificatScolarite': 'Attestation de fréquentation',
  'urlBulletinNotes': 'Relevé de cotes',
  'urlAttestationRevenus': 'Attestation de revenus',
  'urlCertificatHandicap': 'Attestation médicale de handicap',
  'urlLettreMotivation': 'Lettre de motivation',
};

/// Dossier social et demande de bourse : UN dossier par étudiant, qu'il peut
/// compléter ensuite.
class DossierSocialScreen extends StatefulWidget {
  const DossierSocialScreen({super.key});

  @override
  State<DossierSocialScreen> createState() => _DossierSocialScreenState();
}

class _DossierSocialScreenState extends State<DossierSocialScreen> {
  Fiche _dossier = const Fiche({});
  String _etudiantId = '';
  bool _chargement = true;
  bool _envoi = false;
  String? _erreur;
  String? _message;
  bool _messageSucces = true;

  bool get _existe => _dossier.id.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    final service = context.read<EtudiantAcademiqueService>();
    final user = context.read<AuthProvider>().user;
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final id = await service.etudiantIdDe(user);
      final dossier = await service.dossierSocial(id);
      if (!mounted) return;
      setState(() {
        _etudiantId = id;
        _dossier = dossier;
        _chargement = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _dossier;
    final statut = switch (d.texte('statut')) {
      'EN_ATTENTE' => ('En attente', AppTheme.statutOrange),
      'EN_ETUDE' => ('En étude', AppTheme.statutBleu),
      'VALIDE' => ('Validé', AppTheme.statutVert),
      'REJETE' => ('Rejeté', AppTheme.statutRouge),
      _ => null,
    };
    final bourse = d.sousFiche('bourse');

    return PagePortail(
      titre: 'Dossier social et bourses',
      onRafraichir: _charger,
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: false,
        onReessayer: _charger,
        enfant: ListView(
          padding: Responsive.margePage(context),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (_message != null)
              BandeauMessage(
                message: _message!,
                succes: _messageSucces,
                onFermer: () => setState(() => _message = null),
              ),
            CartePortail(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const EnteteSection(titre: 'Mon dossier'),
                  if (!_existe)
                    const Text('Vous n\'avez pas encore déposé de dossier.')
                  else ...[
                    if (statut != null) ...[
                      Pastille(texte: statut.$1, couleur: statut.$2),
                      const SizedBox(height: 8),
                    ],
                    LigneDetail(
                      libelle: 'Situation familiale',
                      valeur: _situations[d.texte('situationFamiliale')] ??
                          d.texte('situationFamiliale'),
                    ),
                    LigneDetail(
                      libelle: 'Revenu du foyer',
                      valeur:
                          formatMontant(d.decimal('revenuMensuelFoyer'), 'USD'),
                    ),
                    LigneDetail(
                      libelle: 'Personnes à charge',
                      valeur: '${d.entier('nombrePersonnesCharge')}',
                    ),
                    if (d.booleen('demandeBourse'))
                      LigneDetail(
                        libelle: 'Bourse demandée',
                        valeur: _bourses[d.texte('typeBourseDemandee')] ??
                            d.texte('typeBourseDemandee'),
                      ),
                    for (final p in _pieces.entries)
                      if (d.texte(p.key).isNotEmpty)
                        LigneDetail(libelle: p.value, valeur: 'Fournie'),
                    if (d.texte('commentaireAdmin').isNotEmpty)
                      LigneDetail(
                        libelle: 'Réponse du service',
                        valeur: d.texte('commentaireAdmin'),
                      ),
                    if (bourse.donnees.isNotEmpty)
                      LigneDetail(
                        libelle: 'Bourse accordée',
                        valeur: '${formatMontant(bourse.decimal('montantParMois'), 'USD')} '
                            'par mois, ${bourse.entier('dureeMois')} mois',
                      ),
                  ],
                  // Un dossier jugé ne se modifie plus.
                  if (!const {'VALIDE', 'REJETE'}
                      .contains(d.texte('statut'))) ...[
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: _envoi ? null : _remplir,
                      child: Text(_envoi
                          ? 'Envoi…'
                          : _existe
                              ? 'Modifier mon dossier'
                              : 'Déposer un dossier'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            _CarteSimulation(
              service: context.read<EtudiantAcademiqueService>(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _remplir() async {
    final valeurs = await DialogueFormulaire.ouvrir(
      context,
      titre: _existe ? 'Modifier mon dossier' : 'Déposer un dossier',
      valeurs: _existe
          ? {for (final c in _champs) c.cle: _dossier.donnees[c.cle]}
          : const {},
      champs: _champs,
    );
    if (valeurs == null || !mounted) return;

    final service = context.read<EtudiantAcademiqueService>();
    final inscriptionId = context.read<AuthProvider>().user?.inscriptionId ?? '';
    setState(() => _envoi = true);
    try {
      final corps = <String, dynamic>{
        // Le serveur remplace TOUS les champs : on lui rend aussi ceux que le
        // formulaire ne montre pas.
        for (final p in _pieces.keys) p: _dossier.texteOuNul(p),
        for (final c in _champs)
          if (c.type != TypeChamp.fichier) c.cle: valeurs[c.cle],
        'nombrePersonnesCharge': valeurs['nombrePersonnesCharge'] ?? 0,
        'nombreEnfants': valeurs['nombreEnfants'] ?? 0,
        'handicap': valeurs['handicap'] == true,
        'logementPropre': valeurs['logementPropre'] == true,
        'demandeBourse': valeurs['demandeBourse'] == true,
      };
      for (final p in _pieces.keys) {
        final fichier = valeurs['fichier_$p'];
        if (fichier is! FichierChoisi) continue;
        verifierTaille(fichier);
        final depot = await service.televerserDocument(
          inscriptionId: inscriptionId,
          type: 'AUTRE',
          cheminFichier: fichier.chemin,
          nomFichier: fichier.nom,
        );
        corps[p] = depot.texte('url');
      }
      if (_existe) {
        await service.majDossierSocial(_dossier.id, corps);
      } else {
        await service.deposerDossierSocial(
          corps,
          etudiantId: _etudiantId,
          inscriptionId: inscriptionId,
        );
      }
      if (!mounted) return;
      setState(() {
        _message = 'Dossier enregistré.';
        _messageSucces = true;
      });
      await _charger();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e is ApiException ? e.message : e.toString();
        _messageSucces = false;
      });
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  static final _champs = [
    const ChampFormulaire(
      cle: 'situationFamiliale',
      libelle: 'Situation familiale',
      type: TypeChamp.liste,
      obligatoire: true,
      options: _situations,
    ),
    const ChampFormulaire(
      cle: 'professionParent',
      libelle: 'Profession du parent ou tuteur',
    ),
    const ChampFormulaire(
      cle: 'revenuMensuelFoyer',
      libelle: 'Revenu mensuel du foyer (USD)',
      type: TypeChamp.decimal,
      obligatoire: true,
      minimum: 0,
    ),
    const ChampFormulaire(cle: 'sourceRevenu', libelle: 'Source du revenu'),
    const ChampFormulaire(
      cle: 'nombrePersonnesCharge',
      libelle: 'Personnes à charge',
      type: TypeChamp.nombre,
      minimum: 0,
    ),
    const ChampFormulaire(
      cle: 'nombreEnfants',
      libelle: 'Nombre d\'enfants',
      type: TypeChamp.nombre,
      minimum: 0,
    ),
    const ChampFormulaire(
      cle: 'typeLogement',
      libelle: 'Logement',
      type: TypeChamp.liste,
      options: {
        'LOCATAIRE': 'Locataire',
        'PROPRIETAIRE': 'Propriétaire',
        'HEBERGE': 'Hébergé',
      },
    ),
    const ChampFormulaire(
      cle: 'logementPropre',
      libelle: 'Logement à moi',
      type: TypeChamp.bascule,
    ),
    const ChampFormulaire(
      cle: 'handicap',
      libelle: 'Situation de handicap',
      type: TypeChamp.bascule,
    ),
    const ChampFormulaire(cle: 'typeHandicap', libelle: 'Nature du handicap'),
    const ChampFormulaire(
      cle: 'problemesSante',
      libelle: 'Problèmes de santé',
      type: TypeChamp.multiligne,
    ),
    const ChampFormulaire(
      cle: 'demandeBourse',
      libelle: 'Je demande une bourse',
      type: TypeChamp.bascule,
    ),
    const ChampFormulaire(
      cle: 'typeBourseDemandee',
      libelle: 'Type de bourse',
      type: TypeChamp.liste,
      valeurInitiale: 'SOCIALE',
      options: _bourses,
    ),
    const ChampFormulaire(
      cle: 'montantDemande',
      libelle: 'Montant demandé (USD)',
      type: TypeChamp.decimal,
      minimum: 0,
    ),
    for (final p in _pieces.entries)
      ChampFormulaire(
        cle: 'fichier_${p.key}',
        libelle: p.value,
        type: TypeChamp.fichier,
        extensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      ),
  ];
}

/// Simulateur de bourse : trois chiffres suffisent à donner une estimation,
/// avant d'engager la saisie du dossier complet.
class _CarteSimulation extends StatefulWidget {
  final EtudiantAcademiqueService service;

  const _CarteSimulation({required this.service});

  @override
  State<_CarteSimulation> createState() => _CarteSimulationState();
}

class _CarteSimulationState extends State<_CarteSimulation> {
  String? _resultat;
  bool _enCours = false;

  @override
  Widget build(BuildContext context) {
    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.calculate_rounded,
                size: 18,
                color: AppTheme.iconAccent(context),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Simuler mon éligibilité',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Estimation indicative : seule la commission sociale décide.',
            style: TextStyle(
              fontSize: 14,
              color: AppTheme.textSecondaryOf(context),
            ),
          ),
          if (_resultat != null) ...[
            const SizedBox(height: 10),
            Text(
              _resultat!,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppTheme.accentLisible(context, AppTheme.statutVert),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _enCours ? null : _simuler,
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: Text(_enCours ? 'Calcul…' : 'Lancer la simulation'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _simuler() async {
    final valeurs = await DialogueFormulaire.ouvrir(
      context,
      titre: 'Simulation de bourse',
      libelleValidation: 'Calculer',
      champs: const [
        ChampFormulaire(
          cle: 'revenuMensuelFoyer',
          libelle: 'Revenu mensuel du foyer (USD)',
          type: TypeChamp.decimal,
          obligatoire: true,
          minimum: 0,
        ),
        ChampFormulaire(
          cle: 'nombrePersonnesCharge',
          libelle: 'Personnes à charge',
          type: TypeChamp.nombre,
          minimum: 0,
        ),
        ChampFormulaire(
          cle: 'nombreEnfants',
          libelle: 'Nombre d\'enfants',
          type: TypeChamp.nombre,
          minimum: 0,
        ),
        ChampFormulaire(
          cle: 'typeBourseDemandee',
          libelle: 'Type de bourse',
          type: TypeChamp.liste,
          valeurInitiale: 'SOCIALE',
          options: _bourses,
        ),
        ChampFormulaire(
          cle: 'handicap',
          libelle: 'Situation de handicap',
          type: TypeChamp.bascule,
        ),
      ],
    );
    if (valeurs == null || !mounted) return;

    setState(() => _enCours = true);
    try {
      final estimation = await widget.service
          .simulerBourse({...valeurs, 'demandeBourse': true});
      if (!mounted) return;
      final montant = estimation.decimalOuNul('montantEstime');
      final type = estimation.texte('type');
      final details = estimation.texte('details');
      setState(() {
        _resultat = montant == null
            ? (details.isEmpty ? 'Aucune estimation disponible.' : details)
            : '${formatMontant(montant, 'USD')} par mois'
                '${type.isEmpty ? '' : ', ${_bourses[type] ?? type}'}'
                '${details.isEmpty ? '' : '\n$details'}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() =>
          _resultat = e is ApiException ? e.message : 'Simulation indisponible.');
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }
}
