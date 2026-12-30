import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fichiers.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../../data/services/fichiers_prives.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/formulaire_dynamique.dart';
import '../../../widgets/portail_widgets.dart';
import '../../commun/ecran_ressource.dart';

/// Travaux et devoirs, TFC et stage : les trois productions écrites que
/// l'étudiant dépose au cours de son cursus.

// ─────────────────────────────────────────────────────────────
// Travaux et devoirs
// ─────────────────────────────────────────────────────────────

class TravauxScreen extends StatelessWidget {
  const TravauxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<EtudiantAcademiqueService>();
    final inscriptionId =
        context.read<AuthProvider>().user?.inscriptionId ?? '';

    return EcranRessource(
      titre: 'Travaux et devoirs',
      sousTitre: 'À rendre et déjà rendus',
      messageVide: 'Aucun travail demandé pour le moment.',
      charger: () => service.travaux(inscriptionId),
      description: DescriptionFiche(
        icone: Icons.assignment_rounded,
        titre: (f) => f.texte('titre', defaut: 'Travail'),
        sousTitre: (f) => f.texteOuNul('cours', alias: const ['coursTitre']),
        statut: (f) => _statutTravail(f),
        details: (f) => [
          LigneDetail(
            libelle: 'À rendre avant le',
            valeur: formatDate(f.texteOuNul('dateEcheance'), avecHeure: true),
          ),
          if (f.texteOuNul('dateSoumission') != null)
            LigneDetail(
              libelle: 'Rendu le',
              valeur: formatDate(f.texteOuNul('dateSoumission'), avecHeure: true),
            ),
          if (f.decimalOuNul('note') != null)
            LigneDetail(
              libelle: 'Note',
              // Le dénominateur était le COEFFICIENT, qui est un poids dans la
              // moyenne et non un barème : une copie notée 15,5 sur un travail
              // de coefficient 2 s'affichait « 15.5 / 2 ». Le portail web, lui,
              // écrit « /20 » — la convention de tous les écrans de notes.
              valeur: '${f.decimal('note').toStringAsFixed(1)} / 20',
            ),
          if (f.decimalOuNul('coefficient') != null)
            LigneDetail(
              libelle: 'Coefficient',
              valeur: f.decimal('coefficient').toStringAsFixed(1),
            ),
          if (f.texte('commentaireCorrection').isNotEmpty)
            LigneDetail(
              libelle: 'Correction',
              valeur: f.texte('commentaireCorrection'),
            ),
        ],
      ),
      actions: [
        // Les consignes et la copie corrigée sont des fichiers du serveur :
        // leur chemin de stockage n'ouvre rien tel quel, il faut les demander
        // avec le jeton. `ouvrirRessource` accepte aussi une vraie adresse,
        // ces deux champs étant saisis à la main par l'enseignant.
        ActionFiche(
          libelle: 'Consignes',
          visiblePour: (f) => f.texte('urlConsignes').isNotEmpty,
          executer: (contexte, fiche) async {
            // L'adresse rendue par le serveur d'abord : le chemin de stockage
            // ne reste qu'un repli pour une réponse antérieure au 05/09/2026.
            await service.ouvrirRessource(
              fiche.texte('urlTelechargementConsignes',
                  alias: const ['urlConsignes']),
              nomPropose: fiche.texte(
                'nomFichierConsignes',
                defaut: 'consignes_${fiche.texte('titre', defaut: 'travail')}',
              ),
            );
          },
        ),
        // La copie corrigée n'était proposée QUE par le web : l'étudiant
        // mobile voyait sa note et le commentaire, jamais le document sur
        // lequel ils portent.
        ActionFiche(
          libelle: 'Ma copie corrigée',
          visiblePour: (f) => f.texte('urlCorrection').isNotEmpty,
          executer: (contexte, fiche) async {
            await service.ouvrirRessource(
              fiche.texte('urlTelechargementCorrection',
                  alias: const ['urlCorrection']),
              nomPropose: fiche.texte(
                'nomFichierCorrection',
                defaut: 'correction_${fiche.texte('titre', defaut: 'travail')}',
              ),
            );
          },
        ),
        ActionFiche(
          libelle: 'Déposer',
          // Un travail déjà rendu n'est plus déposable : le serveur refuse la
          // seconde soumission, et proposer le bouton laisse croire l'inverse.
          visiblePour: (f) => f.texteOuNul('dateSoumission') == null,
          executer: (contexte, fiche) async {
            final fichier = await Fichiers.choisir();
            if (fichier == null) return;
            verifierTaille(fichier);
            await service.soumettreTravail(
              inscriptionId: inscriptionId,
              travailId: fiche.id,
              cheminFichier: fichier.chemin,
              nomFichier: fichier.nom,
            );
          },
        ),
      ],
    );
  }

  static (String, Color)? _statutTravail(Fiche f) {
    if (f.decimalOuNul('note') != null) {
      return ('Corrigé', AppTheme.statutVert);
    }
    if (f.texteOuNul('dateSoumission') != null) {
      return ('Rendu', AppTheme.statutBleu);
    }
    final echeance = f.date('dateEcheance');
    if (echeance != null && echeance.isBefore(DateTime.now())) {
      return ('En retard', AppTheme.statutRouge);
    }
    return ('À rendre', AppTheme.statutOrange);
  }
}

// ─────────────────────────────────────────────────────────────
// TFC / mémoire
// ─────────────────────────────────────────────────────────────

/// Suivi du travail de fin de cycle : sujet, encadreur, chapitres, retours.
///
/// Son nom suit le niveau de l'étudiant (projet tutoré, mémoire, thèse ou
/// TFC) ; le serveur le donne.
class TfcEtudiantScreen extends StatefulWidget {
  const TfcEtudiantScreen({super.key});

  @override
  State<TfcEtudiantScreen> createState() => _TfcEtudiantScreenState();
}

class _TfcEtudiantScreenState extends State<TfcEtudiantScreen> {
  Fiche _reponse = const Fiche({});
  Fiche _niveau = const Fiche({});
  bool _chargement = true;
  bool _depotEnCours = false;
  String? _erreur;
  String? _message;
  bool _messageSucces = true;

  String get _inscriptionId =>
      context.read<AuthProvider>().user?.inscriptionId ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    if (_inscriptionId.isEmpty) {
      setState(() {
        _chargement = false;
        _erreur = 'Aucune inscription active : travail de fin de cycle indisponible.';
      });
      return;
    }

    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final service = context.read<EtudiantAcademiqueService>();
      // Le niveau ne sert qu'aux libellés : son échec ne masque pas le travail.
      final niveau = service
          .niveau(_inscriptionId)
          .catchError((_) => const Fiche({}));
      final reponse = await service.tfc(_inscriptionId);
      final lu = await niveau;
      if (!mounted) return;
      setState(() {
        _reponse = reponse;
        _niveau = lu;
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

  static const _statuts = <String, (String, Color)>{
    'EN_ATTENTE': ('En attente de validation', AppTheme.statutOrange),
    'EN_COURS': ('En cours de rédaction', AppTheme.statutBleu),
    'SOUTENU': ('Défendu', AppTheme.statutVert),
    'VALIDE': ('Validé', AppTheme.statutVert),
    'REJETE': ('Rejeté', AppTheme.statutRouge),
  };

  static const _statutsChapitre = <String, (String, Color)>{
    'A_DEPOSER': ('À déposer', AppTheme.statutNavy),
    'DEPOSE': ('En attente de correction', AppTheme.statutBleu),
    'VALIDE': ('Validé', AppTheme.statutVert),
    'REVISION': ('Révision demandée', AppTheme.statutOrange),
  };

  /// Seuls ces chapitres attendent un fichier.
  List<Fiche> get _aDeposer => _reponse
      .liste('chapitres')
      .where((c) => const {'A_DEPOSER', 'REVISION'}.contains(c.texte('statut')))
      .toList();

  String get _messageVide {
    final cycle = _niveau.texte('cycle');
    if (cycle.isEmpty) {
      return 'Aucun travail de fin de cycle ne vous est encore attribué.';
    }
    return 'Le sujet s\'attribue en dernière année du cycle $cycle. '
        'Vous êtes en ${_niveau.texte('niveau')}.';
  }

  @override
  Widget build(BuildContext context) {
    final tfc = _reponse.sousFiche('tfc');
    final statut = _statuts[tfc.texte('statut')];

    return PagePortail(
      titre: _niveau.texte('travail', defaut: 'Travail de fin de cycle'),
      sousTitre: 'Sujet, encadrement et chapitres',
      onRafraichir: _charger,
      boutonPrincipal:
          tfc.texte('statut') != 'EN_COURS' || _aDeposer.isEmpty
              ? null
              : ElevatedButton(
                  onPressed: _depotEnCours ? null : _deposer,
                  child: Text(_depotEnCours ? 'Envoi…' : 'Déposer un chapitre'),
                ),
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: tfc.donnees.isEmpty,
        onReessayer: _charger,
        messageVide: _messageVide,
        iconeVide: Icons.menu_book_rounded,
        enfant: ListView(
          padding: Responsive.margePage(context).copyWith(bottom: 96),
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
                  Text(
                    tfc.texte('sujet', defaut: 'Sujet à préciser'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  if (statut != null) ...[
                    const SizedBox(height: 8),
                    Pastille(texte: statut.$1, couleur: statut.$2),
                  ],
                  const SizedBox(height: 12),
                  BarreProgression(
                    valeur: tfc.entier('progression') / 100,
                    libelle: 'Progression',
                  ),
                  const SizedBox(height: 14),
                  LigneDetail(
                    libelle: 'Type',
                    valeur: tfc.texte('libelleType', alias: const ['type']),
                  ),
                  LigneDetail(
                    libelle: 'Encadreur',
                    valeur: tfc.texte('encadreur', defaut: 'Non attribué'),
                  ),
                  LigneDetail(
                    libelle: 'Département',
                    valeur: tfc.texte('departement'),
                  ),
                  LigneDetail(
                    libelle: 'Année',
                    valeur: tfc.texte('anneeAcademique'),
                  ),
                  LigneDetail(
                    libelle: 'À rendre avant le',
                    valeur: formatDate(tfc.texteOuNul('dateLimite')),
                  ),
                  LigneDetail(
                    libelle: 'Défense',
                    valeur: formatDate(tfc.texteOuNul('dateSoutenance')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const EnteteSection(
              titre: 'Chapitres',
            ),
            if (_reponse.liste('chapitres').isEmpty)
              Text(
                'Aucun chapitre prévu pour le moment.',
                style: TextStyle(color: AppTheme.textMutedOf(context)),
              ),
            for (final chapitre in _reponse.liste('chapitres')) ...[
              _carteChapitre(chapitre),
              const SizedBox(height: 10),
            ],
            if (_reponse.liste('commentaires').isNotEmpty) ...[
              const SizedBox(height: 10),
              const EnteteSection(
                titre: 'Retours de l\'encadreur',
              ),
              for (final commentaire in _reponse.liste('commentaires')) ...[
                CartePortail(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        commentaire.texte('message'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          commentaire.texte('auteur'),
                          formatDate(
                            commentaire.texteOuNul('date'),
                            avecHeure: true,
                          ),
                        ].where((t) => t.isNotEmpty).join(', '),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textMutedOf(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _carteChapitre(Fiche chapitre) {
    final statut = _statutsChapitre[chapitre.texte('statut')];
    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            chapitre.texte('titre', defaut: 'Chapitre'),
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (statut != null) ...[
            const SizedBox(height: 6),
            Pastille(texte: statut.$1, couleur: statut.$2),
          ],
          const SizedBox(height: 8),
          if (chapitre.texte('description').isNotEmpty)
            LigneDetail(
              libelle: 'Contenu',
              valeur: chapitre.texte('description'),
            ),
          if (chapitre.texteOuNul('dateDepot') != null)
            LigneDetail(
              libelle: 'Déposé le',
              valeur: formatDate(chapitre.texteOuNul('dateDepot')),
            ),
          if (chapitre.texte('retour').isNotEmpty)
            LigneDetail(libelle: 'Retour', valeur: chapitre.texte('retour')),
          if (chapitre.texte('url').isNotEmpty)
            TextButton.icon(
              onPressed: () => _agir(
                () => context.read<EtudiantAcademiqueService>().ouvrirRessource(
                      chapitre.texte('url'),
                      nomPropose: chapitre.texte('titre', defaut: 'chapitre'),
                    ),
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('Ouvrir'),
            ),
        ],
      ),
    );
  }

  /// Exécute [action] et affiche son échec, ou [succes] puis la fiche à jour.
  Future<void> _agir(Future<void> Function() action, {String? succes}) async {
    try {
      await action();
      if (!mounted || succes == null) return;
      setState(() {
        _message = succes;
        _messageSucces = true;
      });
      await _charger();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e is ApiException ? e.message : e.toString();
        _messageSucces = false;
      });
    }
  }

  Future<void> _deposer() async {
    final valeurs = await DialogueFormulaire.ouvrir(
      context,
      titre: 'Déposer un chapitre',
      libelleValidation: 'Déposer',
      champs: [
        ChampFormulaire(
          cle: 'chapitreId',
          libelle: 'Chapitre concerné',
          type: TypeChamp.liste,
          obligatoire: true,
          options: {
            for (final c in _aDeposer)
              c.id: c.texte('statut') == 'REVISION'
                  ? '${c.texte('titre')} (révision demandée)'
                  : c.texte('titre'),
          },
        ),
        const ChampFormulaire(
          cle: 'fichier',
          libelle: 'Fichier',
          type: TypeChamp.fichier,
          obligatoire: true,
          extensions: ['pdf', 'doc', 'docx'],
        ),
      ],
    );
    if (valeurs == null || !mounted) return;

    final service = context.read<EtudiantAcademiqueService>();
    setState(() => _depotEnCours = true);
    await _agir(
      () => service.deposerChapitre(
        inscriptionId: _inscriptionId,
        chapitreId: valeurs['chapitreId'].toString(),
        fichier: verifierTaille(valeurs['fichier'] as FichierChoisi),
      ),
      succes: 'Chapitre déposé.',
    );
    if (mounted) setState(() => _depotEnCours = false);
  }
}

/// Refuse un fichier que le serveur rejetterait de toute façon.
FichierChoisi verifierTaille(FichierChoisi fichier) {
  if (fichier.taille <= Fichiers.tailleMaxOctets) return fichier;
  throw ApiException(
    'Fichier trop lourd (${fichier.tailleLisible}). '
    'Maximum accepté : ${Fichiers.tailleMaxLisible}.',
  );
}

// ─────────────────────────────────────────────────────────────
// Stages
// ─────────────────────────────────────────────────────────────

/// Offres de stage et suivi du stage en cours.
class StagesEtudiantScreen extends StatefulWidget {
  const StagesEtudiantScreen({super.key});

  @override
  State<StagesEtudiantScreen> createState() => _StagesEtudiantScreenState();
}

class _StagesEtudiantScreenState extends State<StagesEtudiantScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _onglets = TabController(length: 2, vsync: this);

  Fiche? _monStage;
  List<Fiche> _offres = const [];
  bool _chargement = true;
  String? _erreur;
  String? _message;
  bool _messageSucces = true;

  String get _inscriptionId =>
      context.read<AuthProvider>().user?.inscriptionId ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  @override
  void dispose() {
    _onglets.dispose();
    super.dispose();
  }

  Future<void> _charger() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    final service = context.read<EtudiantAcademiqueService>();
    try {
      if (_inscriptionId.isEmpty) {
        throw const ApiException(
          'Aucune inscription active : stage indisponible.',
        );
      }
      final stage = await service.stage(_inscriptionId);
      final offres = await service.offresStages();
      if (!mounted) return;
      setState(() {
        _monStage = stage;
        _offres = offres;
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
    return PagePortail(
      titre: 'Mes stages',
      sousTitre: 'Offres et suivi',
      onRafraichir: _charger,
      bottomAppBar: TabBar(
        controller: _onglets,
        tabs: const [Tab(text: 'Mon stage'), Tab(text: 'Offres')],
      ),
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: false,
        onReessayer: _charger,
        enfant: Column(
          children: [
            if (_message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: BandeauMessage(
                  message: _message!,
                  succes: _messageSucces,
                  onFermer: () => setState(() => _message = null),
                ),
              ),
            Expanded(
              child: TabBarView(
                controller: _onglets,
                children: [_vueMonStage(), _vueOffres()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _vueMonStage() {
    final stage = _monStage;
    if (stage == null || stage.donnees.isEmpty) {
      return ListView(
        padding: Responsive.margePage(context),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 60),
          CartePortail(
            child: Column(
              children: [
                Icon(
                  Icons.business_center_rounded,
                  size: 40,
                  color: AppTheme.textMutedOf(context),
                ),
                const SizedBox(height: 12),
                Text(
                  'Aucun stage déclaré.',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                Text(
                  'Vous avez trouvé une entreprise ? Déclarez votre stage : '
                  'votre établissement le valide ensuite.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppTheme.textSecondaryOf(context),
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _declarer,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Déclarer un stage'),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: Responsive.margePage(context),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        CartePortail(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      stage.texte(
                        'entreprise',
                        alias: const ['organisme', 'titre'],
                        defaut: 'Stage',
                      ),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  if (stage.texte('statut').isNotEmpty)
                    Pastille(
                      texte: _libelleStatut(stage.texte('statut')),
                      couleur: _couleurStatut(stage.texte('statut')),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              LigneDetail(
                libelle: 'Responsable',
                valeur: stage.texte('responsable'),
              ),
              LigneDetail(
                libelle: 'Tuteur',
                valeur: stage.texte('tuteur', defaut: 'Non attribué'),
              ),
              LigneDetail(
                libelle: 'Période',
                valeur: [
                  formatDate(stage.texteOuNul('dateDebut')),
                  formatDate(stage.texteOuNul('dateFin')),
                ].where((d) => d != '–').join(' au '),
              ),
              LigneDetail(libelle: 'Adresse', valeur: stage.texte('adresse')),
              if (stage.texte('motifRejet').isNotEmpty)
                LigneDetail(
                  libelle: 'Motif du rejet',
                  valeur: stage.texte('motifRejet'),
                ),
              if (stage.texteOuNul('rapportDate') != null)
                LigneDetail(
                  libelle: 'Rapport déposé le',
                  valeur: formatDate(stage.texteOuNul('rapportDate')),
                ),
              if (stage.texte('avis').isNotEmpty)
                LigneDetail(
                  libelle: 'Avis du tuteur',
                  valeur: stage.texte('avis'),
                ),
            ],
          ),
        ),
        // Le rapport se dépose une fois, sur un stage accepté.
        if (stage.texte('rapportUrl').isEmpty &&
            const {'EN_COURS', 'TERMINE'}.contains(stage.texte('statut'))) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _deposerRapport,
            icon: const Icon(Icons.upload_file_rounded, size: 18),
            label: const Text('Déposer mon rapport de stage'),
          ),
        ],
      ],
    );
  }

  Widget _vueOffres() {
    if (_offres.isEmpty) {
      return ListView(
        padding: Responsive.margePage(context),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 80),
          Text(
            'Aucune offre de stage publiée.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textMutedOf(context)),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: Responsive.margePage(context),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: _offres.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        final offre = _offres[i];
        return CartePortail(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                offre.texte('titre', alias: const ['poste'], defaut: 'Offre'),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                offre.texte('entreprise', alias: const ['organisme']),
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSecondaryOf(context),
                ),
              ),
              if (offre.texte('description').isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  offre.texte('description'),
                  style: TextStyle(
                    fontSize: 14,
                    color: AppTheme.textSecondaryOf(context),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              LigneDetail(
                libelle: 'Lieu',
                valeur: offre.texte('localisation', defaut: 'À définir'),
              ),
              if (offre.contient('dureeSemaines'))
                LigneDetail(
                  libelle: 'Durée',
                  valeur: '${offre.entier('dureeSemaines')} semaines',
                ),
              LigneDetail(
                libelle: 'Rémunération',
                valeur: offre.decimalOuNul('remuneration') == null
                    ? 'Non rémunéré'
                    : '${offre.texte('remuneration')} USD',
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed:
                      offre.booleen('postule') ? null : () => _postuler(offre),
                  icon: const Icon(Icons.send_rounded, size: 16),
                  label: Text(offre.booleen('postule') ? 'Postulé' : 'Postuler'),
                  style: TextButton.styleFrom(
                    foregroundColor:
                        AppTheme.accentLisible(context, AppTheme.statutVert),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static Color _couleurStatut(String code) => switch (code.toUpperCase()) {
        'VALIDE' || 'EN_COURS' => AppTheme.statutVert,
        'TERMINE' => AppTheme.statutNavy,
        'REJETE' || 'REFUSE' => AppTheme.statutRouge,
        _ => AppTheme.statutOrange,
      };

  static String _libelleStatut(String code) => switch (code) {
        'EN_ATTENTE' => 'En attente de validation',
        'VALIDE' => 'Validé',
        'REJETE' => 'Rejeté',
        'EN_COURS' => 'En cours',
        'TERMINE' => 'Terminé',
        'SUSPENDU' => 'Suspendu',
        _ => code.replaceAll('_', ' '),
      };

  Future<void> _agir(Future<void> Function() action, String succes) async {
    try {
      await action();
      if (!mounted) return;
      setState(() {
        _message = succes;
        _messageSucces = true;
      });
      await _charger();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e is ApiException ? e.message : e.toString();
        _messageSucces = false;
      });
    }
  }

  Future<void> _postuler(Fiche offre) => _agir(
        () => context
            .read<EtudiantAcademiqueService>()
            .postulerStage(offre.id, _inscriptionId),
        'Candidature envoyée.',
      );

  Future<void> _declarer() async {
    final valeurs = await DialogueFormulaire.ouvrir(
      context,
      titre: 'Déclarer un stage',
      champs: const [
        ChampFormulaire(
          cle: 'entreprise',
          libelle: 'Entreprise ou organisation',
          obligatoire: true,
        ),
        ChampFormulaire(cle: 'adresse', libelle: 'Adresse'),
        ChampFormulaire(cle: 'telephone', libelle: 'Téléphone'),
        ChampFormulaire(cle: 'responsable', libelle: 'Responsable'),
        ChampFormulaire(
          cle: 'emailResponsable',
          libelle: 'Adresse e-mail du responsable',
        ),
        ChampFormulaire(
          cle: 'dateDebut',
          libelle: 'Date de début',
          type: TypeChamp.date,
          obligatoire: true,
        ),
        ChampFormulaire(
          cle: 'dateFin',
          libelle: 'Date de fin',
          type: TypeChamp.date,
          obligatoire: true,
        ),
        ChampFormulaire(
          cle: 'description',
          libelle: 'Description des missions',
          type: TypeChamp.multiligne,
        ),
        ChampFormulaire(
          cle: 'convention',
          libelle: 'Convention de stage',
          type: TypeChamp.fichier,
          extensions: ['pdf', 'doc', 'docx'],
        ),
      ],
    );
    if (valeurs == null || !mounted) return;
    final service = context.read<EtudiantAcademiqueService>();
    await _agir(() async {
      final convention = valeurs['convention'];
      if (convention is FichierChoisi) verifierTaille(convention);
      await service.declarerStage(_inscriptionId, valeurs);
    }, 'Stage enregistré. Il attend la validation de votre établissement.');
  }

  Future<void> _deposerRapport() async {
    final fichier =
        await Fichiers.choisir(extensions: const ['pdf', 'doc', 'docx']);
    if (fichier == null || !mounted) return;
    final service = context.read<EtudiantAcademiqueService>();
    await _agir(
      () async => service.deposerRapportStage(
        inscriptionId: _inscriptionId,
        stageId: _monStage!.id,
        fichier: verifierTaille(fichier),
      ),
      'Rapport de stage déposé.',
    );
  }
}
