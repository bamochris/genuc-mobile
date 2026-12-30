import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/calendrier_academique.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/commun_service.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/student_provider.dart';
import '../../../widgets/etat_widgets.dart';
import '../../../widgets/portail_widgets.dart';
import '../cours/supports_etudiant_screen.dart';

/// Emploi du temps de l'étudiant : cours de la semaine, examens et événements.
///
/// Le web (`etudiant/horaire/Horaire.jsx`) dessine une grille jours × créneaux
/// de 6 colonnes. Cette grille est illisible sur 360 px : les mêmes séances
/// sont donc groupées par jour, dans l'ordre du calendrier, et les trois vues
/// du web (semaine / examens / événements) deviennent trois onglets.
class HoraireScreen extends StatefulWidget {
  /// 0 : semaine, 1 : examens, 2 : calendrier.
  final int ongletInitial;

  const HoraireScreen({super.key, this.ongletInitial = 0});

  @override
  State<HoraireScreen> createState() => _HoraireScreenState();
}

/// Ordre des jours tel qu'affiché par le portail web.
const List<String> _joursSemaine = [
  'MONDAY',
  'TUESDAY',
  'WEDNESDAY',
  'THURSDAY',
  'FRIDAY',
  'SATURDAY',
  'SUNDAY',
];

const Map<String, String> _jourTraduction = {
  'MONDAY': 'Lundi',
  'TUESDAY': 'Mardi',
  'WEDNESDAY': 'Mercredi',
  'THURSDAY': 'Jeudi',
  'FRIDAY': 'Vendredi',
  'SATURDAY': 'Samedi',
  'SUNDAY': 'Dimanche',
};

/// Choix du sélecteur de semestre, alignés sur `admin/GestionHoraires.jsx`.
///
/// La chaîne vide vient en tête et reste le défaut : avant la V66 une grille
/// était ANNUELLE par construction, et aucun créneau existant ne doit
/// disparaître de l'écran de qui que ce soit.
///
/// `ANNUEL` n'est PAS proposé au filtre, et le web l'en écarte de la même
/// façon (`SEMESTRES.filter(s => s.valeur !== 'ANNUEL')`). La valeur existe
/// bien côté serveur — le système classique (graduat G1-G3) enseigne ses cours
/// sur l'année pleine — mais la demander ne rendrait que les cours annuels,
/// c'est-à-dire une grille amputée de tout le reste. Ce n'est pas un emploi du
/// temps, et le libellé se confondrait avec le « Toute l'année » ci-dessous,
/// qui signifie l'inverse : ne rien filtrer.
const Map<String, String> _semestres = {
  '': 'Toute l’année',
  'S1': 'Premier semestre',
  'S2': 'Second semestre',
};

class _HoraireScreenState extends State<HoraireScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _onglets = TabController(
    length: 3,
    vsync: this,
    initialIndex: widget.ongletInitial,
  );

  List<Fiche> _horaires = const [];
  List<Fiche> _examens = const [];
  Fiche _calendrier = const Fiche({});
  Fiche _plage = const Fiche({});
  bool _chargement = true;
  String? _erreur;

  /// Semestre demandé au serveur. Vide = toute l'année.
  String _semestre = '';

  /// Rechargement de la seule grille, quand on change de semestre.
  ///
  /// Distinct de [_chargement] : celui-ci remplace TOUT l'écran par un
  /// indicateur, sélecteur de semestre compris — on ferait donc disparaître le
  /// contrôle qu'on vient d'actionner, et l'étudiant n'aurait plus sous les
  /// yeux le semestre qu'il a demandé.
  bool _chargementGrille = false;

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
    final inscriptionId = context.read<AuthProvider>().user?.inscriptionId;
    if (inscriptionId == null || inscriptionId.isEmpty) {
      setState(() {
        _chargement = false;
        _erreur = 'Aucune inscription active : horaire indisponible.';
      });
      return;
    }

    setState(() {
      _chargement = true;
      _erreur = null;
    });

    final commun = context.read<CommunService>();
    final service = context.read<EtudiantAcademiqueService>();
    try {
      // L'échec d'une route ne vide pas les autres, mais il se dit : une
      // grille vide se lit « aucun cours cette semaine ».
      final pannes = <String>[];
      List<Fiche> panne(String nom) {
        pannes.add(nom);
        return const [];
      }

      final (horaires, examens, calendrier, plage) = await (
        service
            .horaire(inscriptionId, semestre: _semestre)
            .catchError((_) => panne('cours')),
        service.examens(inscriptionId).catchError((_) => panne('examens')),
        commun.calendrier().catchError((_) {
          panne('calendrier');
          return const Fiche({});
        }),
        service.plageHoraire(inscriptionId).catchError((_) {
          panne('heures de la vacation');
          return const Fiche({});
        }),
      ).wait;
      if (!mounted) return;
      setState(() {
        _horaires = horaires;
        _examens = examens;
        _calendrier = calendrier;
        _plage = plage;
        _chargement = false;
        if (pannes.isNotEmpty) {
          _erreur = 'Non chargé : ${pannes.join(', ')}. Réessayez dans un instant.';
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
    }
  }

  /// Recharge la seule grille pour le semestre demandé.
  ///
  /// Le filtre est appliqué PAR LE SERVEUR, pas ici : lui seul sait qu'un
  /// créneau annuel — ou sans semestre déclaré, c'est-à-dire toute grille
  /// antérieure à la V66 — compte dans les deux semestres (`Semestre.concerne`).
  /// Le refaire de ce côté-ci reviendrait à recopier une règle métier, et à la
  /// voir diverger au premier changement.
  ///
  /// Examens et événements ne sont pas rechargés : ils ne portent pas de
  /// semestre, et les redemander à chaque bascule serait deux appels pour rien.
  Future<void> _changerSemestre(String valeur) async {
    if (valeur == _semestre || _chargementGrille) return;
    final inscriptionId = context.read<AuthProvider>().user?.inscriptionId;
    if (inscriptionId == null || inscriptionId.isEmpty) return;

    setState(() {
      _semestre = valeur;
      _chargementGrille = true;
    });

    final service = context.read<EtudiantAcademiqueService>();
    try {
      final grille = await service.horaire(inscriptionId, semestre: valeur);
      if (!mounted) return;
      setState(() {
        _horaires = grille;
        _chargementGrille = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      // L'écran passe en état d'erreur, avec son bouton « Réessayer » — et NON
      // sur une grille vide, qui affirmerait « aucune séance à ce semestre »
      // alors qu'on n'a simplement pas réussi à la charger. `_horaires` reste
      // intact : le rechargement repart du semestre choisi.
      setState(() {
        _erreur = e.message;
        _chargementGrille = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PagePortail(
      titre: 'Mon horaire',
      onRafraichir: _charger,
      bottomAppBar: TabBar(
        controller: _onglets,
        tabs: const [
          Tab(text: 'Semaine'),
          Tab(text: 'Examens'),
          Tab(text: 'Calendrier'),
        ],
      ),
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: false,
        onReessayer: _charger,
        enfant: TabBarView(
          controller: _onglets,
          children: [
            _VueSemaine(
              seances: _horaires,
              semestre: _semestre,
              chargement: _chargementGrille,
              onSemestre: _changerSemestre,
              calendrier: _calendrier,
              plage: _plage,
            ),
            _VueListe(
              fiches: _examens,
              icone: Icons.assignment_rounded,
              messageVide: 'Aucun examen programmé.',
              titre: (f) => f.texte(
                'titre',
                alias: const ['cours', 'coursTitre', 'nomCours'],
                defaut: 'Examen',
              ),
              sousTitre: (f) => [
                formatDate(f.texteOuNul('date')),
                f.texte('heure', alias: const ['heureDebut']),
                f.texte('salle'),
              ].where((v) => v.isNotEmpty && v != '–').join(', '),
              detail: (f) {
                final coef = f.decimalOuNul('coefficient');
                final detail = [
                  switch (f.texte('type')) {
                    'EXAMEN_SESSION' => 'Examen de session',
                    'RATTRAPAGE' => 'Seconde session',
                    'EXAMEN_DIPLO' => 'Examen de fin de cycle',
                    _ => '',
                  },
                  if (coef != null) 'Coefficient ${coef.toStringAsFixed(0)}',
                ].where((v) => v.isNotEmpty).join(', ');
                return detail.isEmpty ? null : detail;
              },
            ),
            _VueListe(
              fiches: _calendrier.liste('evenements'),
              icone: Icons.event_rounded,
              messageVide: 'Le calendrier de l\'année n\'est pas encore publié.',
              titre: (f) => f.texte('titre', defaut: 'Événement'),
              sousTitre: periodeEvenement,
              detail: (f) => [
                typesEvenement[f.texte('type')] ?? '',
                if (f.booleen('suspendCours')) 'Pas de cours',
                f.texte('description'),
              ].where((v) => v.isNotEmpty).join('\n'),
            ),
          ],
        ),
      ),
    );
  }
}

/// La semaine en cours, un jour à la fois : aujourd'hui d'abord.
class _VueSemaine extends StatefulWidget {
  final List<Fiche> seances;
  final String semestre;
  final bool chargement;
  final ValueChanged<String> onSemestre;
  final Fiche calendrier;
  final Fiche plage;

  const _VueSemaine({
    required this.seances,
    required this.semestre,
    required this.chargement,
    required this.onSemestre,
    required this.calendrier,
    required this.plage,
  });

  @override
  State<_VueSemaine> createState() => _VueSemaineState();
}

class _VueSemaineState extends State<_VueSemaine> {
  late DateTime _jour = DateUtils.dateOnly(DateTime.now());

  List<Fiche> _seancesDu(DateTime jour) => widget.seances
      .where((s) =>
          s.texte('jour').toUpperCase() == _joursSemaine[jour.weekday - 1] &&
          // Un semestre choisi à la main se consulte même hors de ses dates.
          (widget.semestre.isNotEmpty ||
              creneauALieu(widget.calendrier, s.texte('semestre'), jour)))
      .toList()
    ..sort((a, b) => a.texte('heureDebut').compareTo(b.texte('heureDebut')));

  @override
  Widget build(BuildContext context) {
    final lundi = DateUtils.addDaysToDate(_jour, 1 - _jour.weekday);
    final jours = [
      for (var i = 0; i < 7; i++) DateUtils.addDaysToDate(lundi, i),
    ];
    // Le dimanche n'apparaît que s'il y a cours ou s'il est affiché.
    if (_jour.weekday != 7 &&
        !widget.seances.any((s) => s.texte('jour').toUpperCase() == 'SUNDAY')) {
      jours.removeLast();
    }
    final seances = _seancesDu(_jour);
    final suspension = suspensionDuJour(widget.calendrier, _jour);
    final classe = context.watch<StudentProvider>().dashboard?.classe ?? '';
    final debut = sansSecondes(widget.plage.texte('heureDebut'));
    final fin = sansSecondes(widget.plage.texte('heureFin'));

    return ListView(
      padding: Responsive.margePage(context),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        if (classe.isNotEmpty)
          Text(classe, style: Theme.of(context).textTheme.titleMedium),
        if (debut.isNotEmpty && fin.isNotEmpty)
          Text('Les cours de votre vacation ont lieu de $debut à $fin.'),
        const SizedBox(height: 12),
        FiltreDeroulant<String>(
          libelle: 'Semestre',
          valeur: widget.semestre,
          options: [
            for (final e in _semestres.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChange: (v) => widget.onSemestre(v ?? ''),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final jour in jours)
              Expanded(
                child: _CaseJour(
                  jour: jour,
                  choisi: jour == _jour,
                  onTap: () => setState(() => _jour = jour),
                ),
              ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: () => setState(
                  () => _jour = DateUtils.addDaysToDate(_jour, -7)),
              child: const Text('Semaine précédente'),
            ),
            TextButton(
              onPressed: () =>
                  setState(() => _jour = DateUtils.addDaysToDate(_jour, 7)),
              child: const Text('Semaine suivante'),
            ),
          ],
        ),
        if (suspension != null)
          Avertissement(texte: 'Pas de cours ce jour : $suspension.'),
        if (widget.chargement)
          const Center(child: CircularProgressIndicator())
        else
          CartePortail(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EnteteSection(
                  titre: '${_jourTraduction[_joursSemaine[_jour.weekday - 1]]} '
                      '${formatDateObjet(_jour)}',
                ),
                if (seances.isEmpty)
                  Text(widget.seances.isEmpty
                      ? 'Votre horaire n\'est pas encore publié.'
                      : 'Aucun cours ce jour.'),
                for (final s in seances) LigneSeance(seance: s),
              ],
            ),
          ),
      ],
    );
  }
}

/// Une séance de l'horaire : l'heure, le cours, puis la salle et le professeur.
class LigneSeance extends StatelessWidget {
  final Fiche seance;

  const LigneSeance({super.key, required this.seance});

  @override
  Widget build(BuildContext context) {
    final coursId = seance.texte('coursId');
    return LigneListe(
      heure: [seance.texte('heureDebut'), seance.texte('heureFin')]
          .where((h) => h.isNotEmpty)
          .join('\n'),
      titre: seance.texte(
        'coursTitre',
        alias: const ['titre', 'cours', 'nomCours'],
        defaut: 'Séance',
      ),
      detail: [
        seance.texte('salleNom', alias: const ['salle']),
        seance.texte('professeurNom', alias: const ['professeur']),
      ].where((t) => t.isNotEmpty).join(', '),
      action: coursId.isEmpty
          ? null
          : TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      SupportsEtudiantScreen(coursIdInitial: coursId),
                ),
              ),
              child: const Text('Supports'),
            ),
    );
  }
}

class _CaseJour extends StatelessWidget {
  final DateTime jour;
  final bool choisi;
  final VoidCallback onTap;

  const _CaseJour({
    required this.jour,
    required this.choisi,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final couleur = choisi ? Colors.white : AppTheme.textPrimaryOf(context);
    final nom = _jourTraduction[_joursSemaine[jour.weekday - 1]]!;
    return Semantics(
      selected: choisi,
      button: true,
      label: '$nom ${jour.day}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: choisi
                ? AppTheme.bleuPlein(context)
                : AppTheme.glass(context),
            border: Border.all(color: AppTheme.borderOf(context)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(nom.substring(0, 3),
                  style: TextStyle(fontSize: 14, color: couleur)),
              Text(
                '${jour.day}',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: couleur,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Liste simple (examens, événements) : même carte, contenu déclaré par
/// l'appelant.
class _VueListe extends StatelessWidget {
  final List<Fiche> fiches;
  final IconData icone;
  final String messageVide;
  final String Function(Fiche) titre;
  final String Function(Fiche) sousTitre;
  final String? Function(Fiche) detail;

  const _VueListe({
    required this.fiches,
    required this.icone,
    required this.messageVide,
    required this.titre,
    required this.sousTitre,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    if (fiches.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height * 0.15),
          EtatVide(icon: icone, titre: messageVide),
        ],
      );
    }

    return ListView.separated(
      padding: Responsive.margePage(context),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: fiches.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final fiche = fiches[i];
        final complement = detail(fiche);
        return CartePortail(
          child: LigneListe(
            titre: titre(fiche),
            detail: [sousTitre(fiche), complement ?? '']
                .where((t) => t.isNotEmpty)
                .join('\n'),
          ),
        );
      },
    );
  }
}
