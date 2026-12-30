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
import '../../commun/ecran_ressource.dart';
import '../travaux/travaux_tfc_stages_screens.dart' show verifierTaille;

/// Module « Résultats » du portail étudiant : bulletins, parcours et recours.
///
/// Les trois pages web (`bulletins/Bulletins.jsx`,
/// `parcours/ParcoursAcademique.jsx`, `recours/RecoursAcademiques.jsx`)
/// partagent la même source — la délibération — mais répondent à trois
/// questions différentes : qu'ai-je obtenu, où en suis-je, et comment
/// contester.

// ─────────────────────────────────────────────────────────────
// Bulletins
// ─────────────────────────────────────────────────────────────

class BulletinsScreen extends StatefulWidget {
  const BulletinsScreen({super.key});

  @override
  State<BulletinsScreen> createState() => _BulletinsScreenState();
}

class _BulletinsScreenState extends State<BulletinsScreen> {
  List<String> _annees = const [];
  String? _annee;
  List<Fiche> _bulletins = const [];
  bool _chargement = true;
  String? _erreur;
  String? _message;
  bool _messageSucces = true;
  bool _telechargementEnCours = false;

  String get _inscriptionId =>
      context.read<AuthProvider>().user?.inscriptionId ?? '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    final inscriptionId = _inscriptionId;
    if (inscriptionId.isEmpty) {
      setState(() {
        _chargement = false;
        _erreur = 'Aucune inscription active : relevés indisponibles.';
      });
      return;
    }

    setState(() {
      _chargement = true;
      _erreur = null;
    });
    final service = context.read<EtudiantAcademiqueService>();
    try {
      // Les années disponibles ne sont chargées qu'une fois : elles ne
      // changent pas d'un rafraîchissement à l'autre, et l'échec de cette
      // route ne doit pas empêcher d'afficher les bulletins.
      if (_annees.isEmpty) {
        _annees = await service
            .anneesDisponibles(inscriptionId)
            .catchError((_) => <String>[]);
        _annee ??= _annees.isNotEmpty ? _annees.first : null;
      }
      final bulletins = await service.bulletins(inscriptionId, annee: _annee);
      if (!mounted) return;
      setState(() {
        _bulletins = bulletins;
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
      titre: 'Mes relevés de cotes',
      sousTitre: _annee ?? 'Toutes années',
      onRafraichir: _charger,
      actions: [
        IconButton(
          icon: _telechargementEnCours
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.download_rounded),
          tooltip: 'Télécharger mon relevé',
          onPressed: _telechargementEnCours ? null : _telechargerReleve,
        ),
      ],
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: _bulletins.isEmpty && _annees.isEmpty,
        onReessayer: _charger,
        messageVide: 'Aucun bulletin publié pour le moment.',
        iconeVide: Icons.description_rounded,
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
            if (_annees.isNotEmpty)
              BarreFiltres(
                filtres: [
                  FiltreDeroulant<String>(
                    libelle: 'Année académique',
                    valeur: _annee,
                    options: _annees
                        .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                        .toList(),
                    onChange: (v) {
                      setState(() => _annee = v);
                      _charger();
                    },
                  ),
                ],
              ),
            if (_bulletins.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Text(
                  'Aucun bulletin pour cette année.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMutedOf(context)),
                ),
              )
            else
              for (final bulletin in _bulletins) ...[
                _CarteBulletin(bulletin: bulletin),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }

  Future<void> _telechargerReleve() async {
    setState(() => _telechargementEnCours = true);
    try {
      final octets = await context
          .read<EtudiantAcademiqueService>()
          .telechargerReleve(_inscriptionId, annee: _annee);
      final suffixe = (_annee ?? 'complet').replaceAll('/', '-');
      await Fichiers.enregistrerEtOuvrir(octets, 'releve-$suffixe.pdf');
      if (!mounted) return;
      setState(() {
        _message = 'Relevé téléchargé.';
        _messageSucces = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e is ApiException ? e.message : e.toString();
        _messageSucces = false;
      });
    } finally {
      if (mounted) setState(() => _telechargementEnCours = false);
    }
  }
}

class _CarteBulletin extends StatelessWidget {
  final Fiche bulletin;

  const _CarteBulletin({required this.bulletin});

  @override
  Widget build(BuildContext context) {
    final mention = bulletin.texte('mention');
    final moyenne = bulletin.decimalOuNul('moyenne', alias: const ['moyenneGenerale']);

    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  bulletin.texte(
                    'annee',
                    alias: const ['anneeAcademique', 'type'],
                    defaut: 'Bulletin',
                  ),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              if (mention.isNotEmpty)
                Pastille(
                  texte: libelleMention(mention),
                  couleur: estAjourne(mention)
                      ? AppTheme.statutRouge
                      : AppTheme.statutVert,
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (moyenne != null)
            LigneDetail(
              libelle: 'Moyenne',
              valeur: '${moyenne.toStringAsFixed(2)} / 20',
            ),
          if (bulletin.texte('promotion').isNotEmpty)
            LigneDetail(libelle: 'Promotion', valeur: bulletin.texte('promotion')),
          if (bulletin.texteOuNul('date') != null)
            LigneDetail(
              libelle: 'Publié le',
              valeur: formatDate(bulletin.texteOuNul('date')),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Parcours académique
// ─────────────────────────────────────────────────────────────

class ParcoursScreen extends StatefulWidget {
  const ParcoursScreen({super.key});

  @override
  State<ParcoursScreen> createState() => _ParcoursScreenState();
}

class _ParcoursScreenState extends State<ParcoursScreen> {
  Fiche? _donnees;
  List<Fiche> _dettes = const [];
  List<Fiche> _semestres = const [];
  String? _semestresRetenus;
  bool _chargement = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    final inscriptionId = context.read<AuthProvider>().user?.inscriptionId;
    if (inscriptionId == null || inscriptionId.isEmpty) {
      setState(() {
        _chargement = false;
        _erreur = 'Aucune inscription active : parcours indisponible.';
      });
      return;
    }

    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final service = context.read<EtudiantAcademiqueService>();
      // Les UE en dette sont un complément : leur échec ne doit pas masquer
      // le parcours (le web les tait de même).
      final dettes = service
          .dettesUe(inscriptionId)
          .catchError((_) => const <Fiche>[]);
      String? semestresRetenus;
      final semestres = service
          .resultatsSemestriels(inscriptionId)
          .catchError((Object e) {
        semestresRetenus = e is ApiException ? e.message : 'Non chargés.';
        return const <Fiche>[];
      });
      final donnees = await service.parcours(inscriptionId);
      final listeDettes = await dettes;
      final listeSemestres = await semestres;
      if (!mounted) return;
      setState(() {
        _donnees = donnees;
        _dettes = listeDettes;
        _semestres = listeSemestres;
        _semestresRetenus = semestresRetenus;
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
    // La route rend `{parcours: [...], stats: {...}, evolution: [...]}`.
    final annees = _donnees?.liste('parcours') ?? const <Fiche>[];
    final stats = _donnees?.sousFiche('stats') ?? const Fiche({});

    return PagePortail(
      titre: 'Mon parcours',
      sousTitre: 'Année par année, depuis mon inscription',
      onRafraichir: _charger,
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: annees.isEmpty && stats.donnees.isEmpty && _semestres.isEmpty,
        onReessayer: _charger,
        messageVide: 'Votre parcours n\'a pas encore de donnée délibérée.',
        iconeVide: Icons.route_rounded,
        enfant: ListView(
          padding: Responsive.margePage(context),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            RangeeKpi(
              tuiles: [
                TuileKpi(
                  valeur: '${stats.entier('nbAnnees')}',
                  libelle: 'Années suivies',
                  detail: _periode(stats),
                ),
                TuileKpi(
                  valeur: stats.decimalOuNul('moyenneGenerale') == null
                      ? '–'
                      : stats.decimal('moyenneGenerale').toStringAsFixed(2),
                  libelle: 'Moyenne générale',
                ),
                TuileKpi(
                  valeur: '${stats.entier('totalCredits')}',
                  libelle: 'Crédits validés',
                ),
                TuileKpi(
                  valeur: libelleMention(stats.texteOuNul('meilleureMention')),
                  libelle: 'Meilleure mention',
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (stats.texte('statutActuel').isNotEmpty) ...[
              CartePortail(
                child: Row(
                  children: [
                    Icon(
                      Icons.info_rounded,
                      size: 18,
                      color: AppTheme.iconAccent(context),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Statut actuel : ${stats.texte('statutActuel')}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            if (annees.any((a) => a.texte('decision') == 'ADMIS_RATTRAPAGE'))
              SecondeSessionCarte(
                inscriptionId:
                    context.read<AuthProvider>().user?.inscriptionId ?? '',
                annee: annees
                    .firstWhere(
                        (a) => a.texte('decision') == 'ADMIS_RATTRAPAGE')
                    .texte('anneeAcademique'),
              ),
            if (_semestres.isNotEmpty || _semestresRetenus != null) ...[
              CartePortail(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              const EnteteSection(titre: 'Résultats par semestre'),
              if (_semestresRetenus != null)
                Avertissement(texte: _semestresRetenus!),
              for (final s in _semestres)
                LigneListe(
                  titre: 'Semestre ${s.texte('semestre').replaceAll('S', '')}, '
                      '${s.texte('anneeAcademique')}',
                  detail: [
                    '${s.entier('creditsValides')} crédits validés sur '
                        '${s.entier('creditsTotaux')}',
                    if (s.entier('notesManquantes') > 0)
                      '${s.entier('notesManquantes')} cote(s) manquante(s)',
                  ].join(', '),
                  droite: s.decimalOuNul('moyenne') == null
                      ? '–'
                      : '${s.decimal('moyenne').toStringAsFixed(2)} / 20',
                ),
                ],
              )),
              const SizedBox(height: 20),
            ],
            if (annees.isNotEmpty) const EnteteSection(titre: 'Historique'),
            for (final annee in annees) ...[
              _CarteAnnee(annee: annee),
              const SizedBox(height: 12),
            ],
            if (_dettes.isNotEmpty) ...[
              const SizedBox(height: 8),
              const EnteteSection(
                titre: 'UE en dette',
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  "Unités d'enseignement non validées lors d'un passage avec "
                  "dette. Une UE due doit être validée avant l'attestation de "
                  'réussite.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              for (final dette in _dettes) ...[
                _CarteDetteUe(dette: dette),
                const SizedBox(height: 8),
              ],
            ],
          ],
        ),
      ),
    );
  }

  static String? _periode(Fiche stats) {
    final debut = stats.texte('anneeDebut');
    final fin = stats.texte('anneeFin');
    if (debut.isEmpty && fin.isEmpty) return null;
    return [debut, fin].where((a) => a.isNotEmpty).join(' au ');
  }
}

class _CarteDetteUe extends StatelessWidget {
  final Fiche dette;

  const _CarteDetteUe({required this.dette});

  @override
  Widget build(BuildContext context) {
    final soldee = dette.texte('statut') == 'SOLDEE';
    final code = dette.texte('code');
    final cours = dette.texte('cours');
    final origine = [dette.texte('niveauOrigine'), dette.texte('anneeOrigine')]
        .where((t) => t.isNotEmpty)
        .join(' ');
    return CartePortail(
      child: Row(
        children: [
          Icon(
            soldee ? Icons.check_circle_rounded : Icons.hourglass_top_rounded,
            color: soldee ? AppTheme.statutVert : AppTheme.statutOrange,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [code, cours].where((t) => t.isNotEmpty).join(' : '),
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  [
                    '${dette.entier('credits')} crédits',
                    if (origine.isNotEmpty) 'origine $origine',
                    soldee
                        ? 'validée en ${dette.texte('anneeSolde')}'
                        : 'à valider',
                  ].join(', '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CarteAnnee extends StatelessWidget {
  final Fiche annee;

  const _CarteAnnee({required this.annee});

  @override
  Widget build(BuildContext context) {
    final decision = annee.texte('decision');
    final mention = annee.texte('mention');
    final moyenne = annee.decimalOuNul('moyenne');
    final commentaire = annee.texte('commentaireJury');

    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      annee.texte('anneeAcademique', defaut: 'Année'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    if (annee.texte('promotion').isNotEmpty ||
                        annee.texte('filiere').isNotEmpty)
                      Text(
                        [annee.texte('promotion'), annee.texte('filiere')]
                            .where((v) => v.isNotEmpty)
                            .join(', '),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSecondaryOf(context),
                        ),
                      ),
                  ],
                ),
              ),
              if (decision.isNotEmpty)
                Pastille(
                  texte: libelleDecision(decision).$1,
                  couleur: libelleDecision(decision).$2,
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (moyenne != null)
            LigneDetail(
              libelle: 'Moyenne',
              valeur: '${moyenne.toStringAsFixed(2)} / 20',
            ),
          if (mention.isNotEmpty)
            LigneDetail(libelle: 'Mention', valeur: libelleMention(mention)),
          if (annee.contient('creditsValides'))
            LigneDetail(
              libelle: 'Crédits validés',
              valeur: '${annee.entier('creditsValides')}',
            ),
          if (annee.contient('rang'))
            LigneDetail(libelle: 'Rang', valeur: '${annee.entier('rang')}'),
          if (commentaire.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              commentaire,
              style: TextStyle(
                fontSize: 14,
                fontStyle: FontStyle.italic,
                color: AppTheme.textSecondaryOf(context),
              ),
            ),
          ],
        ],
      ),
    );
  }

}

/// Décision du jury : libellé et couleur, les mêmes que sur le portail web.
(String, Color) libelleDecision(String code) => switch (code) {
      'ADMIS' => ('Admis', AppTheme.statutVert),
      'ADMIS_AVEC_DETTE' => ('Admis avec dette', AppTheme.statutVert),
      'ADMIS_RATTRAPAGE' => ('Renvoyé au rattrapage', AppTheme.statutOrange),
      'REDOUBLE' => ('Redoublement', AppTheme.statutRouge),
      'EXCLU' => ('Exclusion académique', AppTheme.statutRouge),
      'DIPLOME' => ('Cycle réussi', AppTheme.statutVert),
      'EN_ATTENTE' => ('En attente', AppTheme.statutOrange),
      _ => (code.replaceAll('_', ' '), AppTheme.statutNavy),
    };

/// Cours renvoyés en seconde session par la dernière délibération, avec la
/// date de l'examen quand elle est fixée. Rien si le jury n'en renvoie aucun.
class SecondeSessionCarte extends StatefulWidget {
  final String inscriptionId;
  final String annee;

  const SecondeSessionCarte({
    super.key,
    required this.inscriptionId,
    required this.annee,
  });

  @override
  State<SecondeSessionCarte> createState() => _SecondeSessionCarteState();
}

class _SecondeSessionCarteState extends State<SecondeSessionCarte> {
  List<Fiche> _cours = const [];
  Map<String, Fiche> _examens = const {};
  bool _horaireLu = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final service = context.read<EtudiantAcademiqueService>();
    try {
      final cours =
          await service.coursARepasser(widget.inscriptionId, widget.annee);
      if (cours.isEmpty) return;
      var examens = const <Fiche>[];
      var lu = true;
      try {
        examens = await service.examens(widget.inscriptionId);
      } on ApiException {
        lu = false;
      }
      if (!mounted) return;
      setState(() {
        _cours = cours;
        _horaireLu = lu;
        _examens = {
          for (final e in examens)
            if (e.texte('statut') != 'ANNULE' &&
                (e.texte('type') == 'RATTRAPAGE' || e.entier('session') == 2))
              e.texte('coursId'): e,
        };
      });
    } on ApiException catch (e) {
      // 404 : pas de délibération cette année ; 402 : résultats retenus, déjà
      // dits par l'écran.
      if (!mounted || e.statusCode == 404 || e.statusCode == 402) return;
      setState(() => _erreur = e.message);
    }
  }

  String _date(Fiche cours) {
    final examen = _examens[cours.texte('coursId')];
    if (examen == null) {
      return _horaireLu ? 'Date non encore fixée' : 'Horaire non chargé';
    }
    return [
      formatDate(examen.texteOuNul('date')),
      examen.texte('heure'),
      examen.texte('salle'),
    ].where((t) => t.isNotEmpty).join(', ');
  }

  @override
  Widget build(BuildContext context) {
    if (_erreur != null) {
      return BandeauMessage(
        message: 'Cours à repasser non chargés : $_erreur',
        succes: false,
        onFermer: () => setState(() => _erreur = null),
      );
    }
    if (_cours.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: CartePortail(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const EnteteSection(titre: 'Cours à repasser en seconde session'),
            for (final c in _cours)
              LigneDetail(
                libelle: [c.texte('code'), c.texte('cours')]
                    .where((t) => t.isNotEmpty)
                    .join(', '),
                valeur: _date(c),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Recours
// ─────────────────────────────────────────────────────────────

/// Recours pour erreur matérielle, dans les 72 heures de la proclamation.
///
/// Le serveur seul décide si le délai court encore ; l'écran l'affiche et ne
/// propose le formulaire que s'il est ouvert.
class RecoursScreen extends StatefulWidget {
  const RecoursScreen({super.key});

  @override
  State<RecoursScreen> createState() => _RecoursScreenState();
}

class _RecoursScreenState extends State<RecoursScreen> {
  Fiche _delai = const Fiche({});

  static const _motifs = {
    'ERREUR_TRANSCRIPTION': 'Erreur de transcription de la note',
    'ERREUR_CALCUL': 'Erreur de calcul (addition, pondération)',
    'NOTE_OMISE': 'Note omise (cours sans note)',
    'COPIE_PERDUE': 'Copie perdue',
    'NOTE_NON_TRANSMISE': 'Note non transmise par l\'enseignant',
    'IDENTIFICATION_COPIE': 'Copie mal identifiée (nom, matricule)',
  };

  @override
  Widget build(BuildContext context) {
    final service = context.read<EtudiantAcademiqueService>();
    final utilisateurId = context.read<AuthProvider>().user?.id ?? '';

    return EcranRessource(
      titre: 'Recours',
      sousTitre: 'Signaler une erreur dans une note',
      libelleCreation: 'Introduire un recours',
      messageVide: 'Vous n\'avez introduit aucun recours.',
      charger: () async {
        final delai = await service.ouvertureRecours(utilisateurId);
        final recours = await service.recours(utilisateurId);
        if (mounted) setState(() => _delai = delai);
        return recours;
      },
      entete: (_) => _CarteDelaiRecours(delai: _delai),
      description: DescriptionFiche(
        icone: Icons.gavel_rounded,
        titre: (f) => f.sousFiche('cours').texte('nom', defaut: 'Recours'),
        sousTitre: (f) => _libelleMotif(f.texte('type')),
        statut: (f) => _statut(f.texte('statut')),
        details: (f) => [
          LigneDetail(
            libelle: 'Introduit le',
            valeur: formatDate(f.texteOuNul('dateSoumission')),
          ),
          if (f.decimalOuNul('noteAvant') != null)
            LigneDetail(
              libelle: 'Note contestée',
              valeur: f.texte('noteAvant'),
            ),
          if (f.decimalOuNul('noteCorrigee') != null)
            LigneDetail(
              libelle: 'Note corrigée',
              valeur: f.texte('noteCorrigee'),
            ),
          if (f.texteOuNul('dateReponse') != null)
            LigneDetail(
              libelle: 'Réponse le',
              valeur: formatDate(f.texteOuNul('dateReponse')),
            ),
          if (f.texte('reponse').isNotEmpty)
            LigneDetail(libelle: 'Réponse', valeur: f.texte('reponse')),
        ],
      ),
      optionsDynamiques: {
        'coursId': () async => {
              for (final c in await service.coursParUtilisateur(utilisateurId))
                c.id: [
                  c.texte('nom', alias: const ['titre', 'intitule']),
                  if (c.decimalOuNul('note') != null)
                    '${c.texte('note')} / ${c.texte('noteMax', defaut: '20')}',
                ].join(', '),
            },
      },
      champsCreation: const [
        ChampFormulaire(
          cle: 'coursId',
          libelle: 'Cours concerné',
          type: TypeChamp.liste,
          obligatoire: true,
        ),
        ChampFormulaire(
          cle: 'type',
          libelle: 'Motif',
          type: TypeChamp.liste,
          obligatoire: true,
          options: _motifs,
        ),
        ChampFormulaire(
          cle: 'description',
          libelle: 'Explication',
          type: TypeChamp.multiligne,
          obligatoire: true,
          indice: 'Décrivez l\'erreur constatée.',
        ),
        ChampFormulaire(
          cle: 'pieceJointe',
          libelle: 'Pièce jointe, facultative',
          type: TypeChamp.fichier,
          extensions: ['pdf', 'jpg', 'jpeg', 'png'],
        ),
      ],
      onCreer: !_delai.booleen('ouvert')
          ? null
          : (valeurs) async {
              final description = valeurs['description'].toString().trim();
              if (description.length < 10) {
                throw ArgumentError(
                  'Expliquez l\'erreur en dix caractères au moins.',
                );
              }
              final piece = valeurs['pieceJointe'] as FichierChoisi?;
              await service.introduireRecours(
                utilisateurId,
                type: valeurs['type'].toString(),
                coursId: valeurs['coursId'].toString(),
                description: description,
                pieceJointe: piece == null ? null : verifierTaille(piece),
              );
            },
    );
  }

  static String _libelleMotif(String code) =>
      _motifs[code] ??
      switch (code) {
        'ERREUR_NOTE' => 'Erreur de note',
        'ERREUR_MATRICULE' => 'Erreur de matricule',
        'COURS_MANQUANT' => 'Cours manquant',
        'CONTESTATION' => 'Contestation générale',
        'AUTRE' => 'Autre',
        _ => code.replaceAll('_', ' '),
      };

  static (String, Color)? _statut(String code) => switch (code) {
        'SOUMIS' => ('Soumis', AppTheme.statutOrange),
        'EN_COURS' => ('Examiné par le jury', AppTheme.statutBleu),
        'ACCEPTE' => ('Accepté', AppTheme.statutVert),
        'REFUSE' => ('Refusé', AppTheme.statutRouge),
        '' => null,
        _ => (code.replaceAll('_', ' '), AppTheme.statutNavy),
      };
}

class _CarteDelaiRecours extends StatelessWidget {
  final Fiche delai;

  const _CarteDelaiRecours({required this.delai});

  String get _texte {
    if (!delai.booleen('resultatsPublies')) {
      return 'Aucun résultat n\'a encore été proclamé. Le délai de recours '
          's\'ouvre à la proclamation.';
    }
    final limite = formatDate(delai.texteOuNul('dateLimite'), avecHeure: true);
    final resultats = [
      'Résultats',
      delai.texte('proclamation'),
      delai.texte('anneeAcademique'),
    ].where((t) => t.isNotEmpty).join(' ');
    final publies =
        formatDate(delai.texteOuNul('publieeLe'), avecHeure: true);
    return delai.booleen('ouvert')
        ? '$resultats proclamés le $publies. Vous pouvez introduire un '
            'recours jusqu\'au $limite.'
        : '$resultats proclamés le $publies. Le délai de recours a pris fin '
            'le $limite.';
  }

  @override
  Widget build(BuildContext context) {
    final heures = delai.entier('delaiHeures', defaut: 72);
    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EnteteSection(titre: 'Délai de recours'),
          Text(_texte, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 8),
          Text(
            'Le recours est gratuit. Il porte sur un seul cours et sur une '
            'erreur matérielle, dans les $heures heures de la proclamation.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
