import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/calendrier_academique.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/models/etudiant/dashboard_data_backend.dart';
import '../../../../data/models/etudiant/paiement.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/commun_service.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../navigation/portail_shell.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/devise_provider.dart';
import '../../../providers/student_provider.dart';
import '../../../widgets/portail_widgets.dart';
import '../horaire/horaire_screen.dart' show LigneSeance;

/// Accueil de l'étudiant : le jour, l'argent et ce qui l'attend.
class EtudiantDashboardScreen extends StatefulWidget {
  const EtudiantDashboardScreen({super.key});

  @override
  State<EtudiantDashboardScreen> createState() =>
      _EtudiantDashboardScreenState();
}

class _EtudiantDashboardScreenState extends State<EtudiantDashboardScreen> {
  // `null` : pas encore lu, ou lecture en échec. L'écran le dit au lieu
  // d'annoncer une journée sans cours.
  List<Fiche>? _horaire;
  Fiche? _calendrier;
  List<Fiche>? _travaux;
  List<Fiche>? _pieces;
  bool _lu = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    final id = context.read<AuthProvider>().user?.inscriptionId ?? '';
    if (id.isEmpty) return;
    final service = context.read<EtudiantAcademiqueService>();
    final commun = context.read<CommunService>();

    Future<T?> ouNul<T>(Future<T> lecture) async {
      try {
        return await lecture;
      } on ApiException {
        return null;
      }
    }

    final (_, horaire, calendrier, travaux, pieces) = await (
      context.read<StudentProvider>().loadEssentiels(id),
      ouNul(service.horaire(id)),
      ouNul(commun.calendrier()),
      ouNul(service.travaux(id)),
      ouNul(service.piecesExigees()),
    ).wait;
    if (!mounted) return;
    setState(() {
      _horaire = horaire;
      _calendrier = calendrier;
      _travaux = travaux;
      _pieces = pieces;
      _lu = true;
    });
  }

  Future<void> _choisirVacation(int vacationId) async {
    final id = context.read<AuthProvider>().user?.inscriptionId;
    if (id == null) return;
    final messager = ScaffoldMessenger.of(context);
    try {
      await context.read<StudentProvider>().choisirVacation(id, vacationId);
      messager.showSnackBar(
        const SnackBar(content: Text('Vacation enregistrée.')),
      );
    } on ApiException catch (e) {
      messager.showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppTheme.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final etudiant = context.watch<StudentProvider>();
    final d = etudiant.dashboard;

    return PagePortail(
      titre: 'Accueil',
      onRafraichir: _charger,
      corps: EtatRequete(
        chargement: etudiant.isLoading,
        erreur: etudiant.error,
        vide: d == null,
        messageVide: 'Vos informations académiques apparaîtront ici.',
        onReessayer: _charger,
        enfant: d == null
            ? const SizedBox.shrink()
            : _contenu(context, d, etudiant.situationFinanciere),
      ),
    );
  }

  Widget _contenu(
    BuildContext context,
    DashboardData d,
    SituationFinanciere? situation,
  ) {
    final devise = context.watch<DeviseProvider>().devise;
    final echeance = prochaineEcheance(situation?.dettes ?? const []);

    return ListView(
      padding: Responsive.margePage(context),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        Text(d.nomComplet, style: Theme.of(context).textTheme.titleLarge),
        Text(
          [d.classe, d.anneeAcademique].where((t) => t.isNotEmpty).join(', '),
          style: TextStyle(
            fontSize: 15,
            color: AppTheme.textSecondaryOf(context),
          ),
        ),
        const SizedBox(height: 12),
        if (echeance != null)
          Avertissement(
            texte: '${echeance.libelle} à payer '
                '${echeance.estEnRetard ? 'depuis le' : 'avant le'} '
                '${formatDate(echeance.dateEcheance)} : '
                '${formatMontant(echeance.reste, echeance.devise)}.',
          ),
        if (!d.vacationChoisie && d.vacationsDisponibles.isNotEmpty) ...[
          _ChoixVacation(
            vacations: d.vacationsDisponibles,
            onChoisir: _choisirVacation,
          ),
          const SizedBox(height: 12),
        ],
        _coursDuJour(context),
        const SizedBox(height: 12),
        RangeeKpi(
          tuiles: [
            TuileKpi(
              libelle: 'Moyenne',
              valeur: d.resultatsRetenus || d.moyenneGenerale <= 0
                  ? '–'
                  : '${d.moyenneGenerale.toStringAsFixed(1).replaceAll('.', ',')}'
                      ' / 20',
              detail: d.resultatsRetenus ? 'Résultats retenus' : null,
              onTap: () =>
                  PortailScope.naviguer(context, '/etudiant/resultats'),
            ),
            TuileKpi(
              libelle: 'Crédits validés',
              valeur: d.resultatsRetenus ? '–' : '${d.creditsValides}',
              onTap: () => PortailScope.naviguer(context, '/etudiant/parcours'),
            ),
            TuileKpi(
              libelle: 'Déjà payé',
              valeur: _montant(situation, devise, (t) => t.paye,
                  situation?.totalPaye),
              onTap: () => PortailScope.naviguer(context, '/etudiant/frais'),
            ),
            TuileKpi(
              libelle: 'Reste à payer',
              valeur: _montant(situation, devise, (t) => t.reste,
                  situation?.totalReste),
              onTap: () => PortailScope.naviguer(context, '/etudiant/frais'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _aFaire(context),
      ],
    );
  }

  /// Des frais en plusieurs devises ne s'additionnent pas : un montant par
  /// devise.
  static String _montant(
    SituationFinanciere? s,
    String? devise,
    double Function(TotauxDevise) lire,
    double? total,
  ) {
    if (s == null || total == null) return '–';
    if (s.parDevise.isEmpty) return formatMontant(total, devise);
    return s.parDevise.entries
        .map((e) => formatMontant(lire(e.value), e.key))
        .join('\n');
  }

  Widget _coursDuJour(BuildContext context) {
    final aujourdhui = DateTime.now();
    final suspension = _calendrier == null
        ? null
        : suspensionDuJour(_calendrier!, aujourdhui);
    final seances = [
      for (final s in _horaire ?? const <Fiche>[])
        if (s.texte('jour').toUpperCase() == _jours[aujourdhui.weekday - 1] &&
            (_calendrier == null ||
                creneauALieu(_calendrier!, s.texte('semestre'), aujourdhui)))
          s,
    ]..sort((a, b) => a.texte('heureDebut').compareTo(b.texte('heureDebut')));

    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EnteteSection(titre: 'Cours d\'aujourd\'hui'),
          if (!_lu)
            const Text('Chargement de votre horaire…')
          else if (_horaire == null)
            const Text('Votre horaire n\'a pas pu être chargé.')
          else if (suspension != null)
            Text('Pas de cours aujourd\'hui : $suspension.')
          else if (seances.isEmpty)
            const Text('Aucun cours aujourd\'hui.')
          else
            for (final s in seances) LigneSeance(seance: s),
        ],
      ),
    );
  }

  Widget _aFaire(BuildContext context) {
    final travaux = [
      for (final t in _travaux ?? const <Fiche>[])
        if (t.texteOuNul('dateSoumission') == null) t,
    ];
    final pieces = [
      for (final p in _pieces ?? const <Fiche>[])
        if (p.booleen('obligatoire') && !p.booleen('fournie')) p,
    ];
    final incomplet = _lu && (_travaux == null || _pieces == null);

    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EnteteSection(titre: 'À faire'),
          for (final t in travaux.take(5))
            LigneListe(
              titre: 'Rendre : ${t.texte('titre', defaut: 'travail')}',
              detail: [
                t.texte('cours', alias: const ['coursTitre']),
                if (t.texteOuNul('dateEcheance') != null)
                  'avant le ${formatDate(t.texteOuNul('dateEcheance'))}',
              ].where((v) => v.isNotEmpty).join(', '),
              onTap: () => PortailScope.naviguer(context, '/etudiant/travaux'),
            ),
          for (final p in pieces)
            LigneListe(
              titre: 'Déposer : ${p.texte('libelle')}',
              detail: 'Pièce demandée par l\'établissement',
              onTap: () => PortailScope.naviguer(
                  context, '/etudiant/profil/documents'),
            ),
          if (incomplet)
            const Text('Une partie de la liste n\'a pas pu être chargée.')
          else if (travaux.isEmpty && pieces.isEmpty)
            Text(_lu ? 'Rien à faire pour le moment.' : 'Chargement…'),
        ],
      ),
    );
  }
}

const _jours = [
  'MONDAY',
  'TUESDAY',
  'WEDNESDAY',
  'THURSDAY',
  'FRIDAY',
  'SATURDAY',
  'SUNDAY',
];

/// La dette datée la plus proche encore due.
FraisAcademique? prochaineEcheance(List<FraisAcademique> dettes) {
  final dues = dettes
      .where((f) => f.reste > 0 && f.dateEcheance.isNotEmpty)
      .toList()
    ..sort((a, b) => a.dateEcheance.compareTo(b.dateEcheance));
  return dues.firstOrNull;
}

class _ChoixVacation extends StatefulWidget {
  final List<VacationOptionDto> vacations;
  final Future<void> Function(int) onChoisir;

  const _ChoixVacation({required this.vacations, required this.onChoisir});

  @override
  State<_ChoixVacation> createState() => _ChoixVacationState();
}

class _ChoixVacationState extends State<_ChoixVacation> {
  bool _envoi = false;

  @override
  Widget build(BuildContext context) {
    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EnteteSection(titre: 'Choisissez votre vacation'),
          const Text('Votre inscription n\'a pas encore de vacation. Elle '
              'détermine votre classe et vos horaires.'),
          for (final v in widget.vacations)
            LigneListe(
              titre: v.nom,
              action: ElevatedButton(
                onPressed: _envoi
                    ? null
                    : () async {
                        setState(() => _envoi = true);
                        await widget.onChoisir(v.id);
                        if (mounted) setState(() => _envoi = false);
                      },
                child: const Text('Choisir'),
              ),
            ),
        ],
      ),
    );
  }
}
