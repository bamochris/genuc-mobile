import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/etudiant/note.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/student_provider.dart';
import '../../../widgets/etat_widgets.dart';
import '../../../widgets/portail_widgets.dart';
import '../resultats/resultats_screens.dart' show libelleDecision;
import 'releve_screen.dart';

/// Écran Notes et Résultats de l'étudiant.
///
/// Correspond à `Resultats.jsx` du portail web : résumé (moyenne, crédits,
/// mention) puis détail des notes par cours avec les composantes
/// TP / Interrogation / Examen / Finale.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  List<String> _annees = const [];

  /// Année choisie ; `null` tant que l'étudiant n'a rien choisi : le serveur
  /// rend alors l'année en cours.
  String? _annee;
  List<Fiche> _parcours = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    final studentProvider = context.read<StudentProvider>();
    final service = context.read<EtudiantAcademiqueService>();
    final inscriptionId = context.read<AuthProvider>().user?.inscriptionId;
    if (inscriptionId == null || inscriptionId.isEmpty) return;

    // Le choix d'année, la mention et la décision complètent les notes : leur
    // échec ne doit pas les cacher.
    final (_, annees, parcours) = await (
      studentProvider.loadNotes(inscriptionId, annee: _annee),
      service.anneesDisponibles(inscriptionId).catchError((_) => <String>[]),
      service.parcours(inscriptionId).catchError((_) => const Fiche({})),
    ).wait;
    if (!mounted) return;
    setState(() {
      _annees = annees;
      _parcours = parcours.liste('parcours');
    });
  }

  void _choisirAnnee(String? annee) {
    if (annee == null) return;
    setState(() => _annee = annee);
    _charger();
  }

  @override
  Widget build(BuildContext context) {
    final studentProvider = context.watch<StudentProvider>();
    final resultat = studentProvider.notesResultat;
    final annee = _annee ?? resultat?.anneeAcademique ?? '';

    return PagePortail(
      titre: 'Mes résultats',
      actions: [
        IconButton(
          icon: const Icon(Icons.description_rounded),
          tooltip: 'Relevé de notes',
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ReleveScreen()),
            );
          },
        ),
      ],
      corps: studentProvider.isLoading
          ? const EtatChargement(message: 'Chargement de vos résultats…')
          : studentProvider.error != null
              ? EtatErreur(
                  message: studentProvider.error!,
                  onRetry: _charger,
                )
              : _ContenuNotes(
                  resultat: resultat,
                  // Une année sans cote détaillée (en cours, ou ancienne)
                  // doit quand même figurer dans la liste.
                  annees: {
                    if (annee.isNotEmpty) annee,
                    ..._annees,
                    for (final p in _parcours)
                      if (p.texte('anneeAcademique').isNotEmpty)
                        p.texte('anneeAcademique'),
                  }.toList()
                    ..sort((a, b) => b.compareTo(a)),
                  annee: annee.isEmpty ? null : annee,
                  deliberation: _parcours
                          .where((p) => p.texte('anneeAcademique') == annee)
                          .lastOrNull ??
                      const Fiche({}),
                  onAnnee: _choisirAnnee,
                  onRetry: _charger,
                ),
    );
  }
}

class _ContenuNotes extends StatelessWidget {
  final NotesResultat? resultat;
  final List<String> annees;
  final String? annee;

  /// Délibération publiée de l'année affichée ; vide s'il n'y en a pas.
  final Fiche deliberation;
  final ValueChanged<String?> onAnnee;
  final Future<void> Function() onRetry;

  const _ContenuNotes({
    required this.resultat,
    required this.annees,
    required this.annee,
    required this.deliberation,
    required this.onAnnee,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRetry,
      child: ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (annees.length > 1)
            BarreFiltres(
              filtres: [
                FiltreDeroulant<String>(
                  libelle: 'Année académique',
                  valeur: annee,
                  options: [
                    for (final a in annees)
                      DropdownMenuItem(value: a, child: Text(a)),
                  ],
                  onChange: onAnnee,
                ),
              ],
            ),
          ..._corps(context),
        ],
      ),
    );
  }

  List<Widget> _corps(BuildContext context) {
    if (resultat?.estRetenu == true) {
      // Frais impayés : le serveur retient les notes (402) et dit ce qui
      // reste dû. « Aucune note publiée » aurait menti sur la cause.
      return [
        EtatVide(
          icon: Icons.lock_rounded,
          titre: 'Résultats retenus',
          message: resultat!.retenue,
        ),
      ];
    }
    final notes = resultat?.notes ?? const <Note>[];
    if (notes.isEmpty && deliberation.donnees.isEmpty) {
      return const [
        EtatVide(
          icon: Icons.assessment_rounded,
          titre: 'Aucune note publiée',
          message:
              'Vos résultats apparaîtront ici une fois publiés par vos professeurs.',
        ),
      ];
    }

    final decision = deliberation.texte('decision');
    final mention = deliberation.texteOuNul('mention');
    final moyenne = notes.isEmpty
        ? deliberation.decimalOuNul('moyenne')
        : resultat!.moyenneGenerale;
    final credits = notes.isEmpty
        ? deliberation.entier('creditsValides')
        : resultat!.creditsValides;

    return [
      RangeeKpi(
        tuiles: [
          TuileKpi(
            libelle: 'Moyenne générale',
            valeur: moyenne == null
                ? '–'
                : '${moyenne.toStringAsFixed(2).replaceAll('.', ',')} / 20',
          ),
          TuileKpi(libelle: 'Crédits validés', valeur: '$credits'),
          if (mention != null)
            TuileKpi(libelle: 'Mention', valeur: libelleMention(mention)),
          if (decision.isNotEmpty)
            TuileKpi(
              libelle: 'Décision du jury',
              valeur: libelleDecision(decision).$1,
            ),
        ],
      ),
      const SizedBox(height: 16),
      const EnteteSection(titre: 'Détail des résultats'),
      if (notes.isEmpty)
        const Text(
          'Le détail des cotes de cette année n\'est pas disponible ici. '
          'Demandez votre relevé de cotes.',
          style: TextStyle(fontSize: 15),
        ),
      for (final n in notes)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _NoteTile(note: n),
        ),
    ];
  }
}

class _NoteTile extends StatelessWidget {
  final Note note;

  const _NoteTile({required this.note});

  @override
  Widget build(BuildContext context) {
    final reussie = note.estValide;
    final couleur = reussie ? AppTheme.success : AppTheme.error;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppTheme.borderOf(context)),
      ),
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
                      note.coursTitre,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${note.coursCode}, ${note.credits} crédits',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppTheme.textSecondaryOf(context),
                            fontSize: 14,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    note.noteAffichee,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: couleur,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  if (note.mention != null && !const {'–', '—'}.contains(note.mention))
                    PillBadge(
                      label: libelleMention(note.mention),
                      color: couleur,
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _SousNote(label: 'TP', valeur: note.noteTP),
              _SousNote(label: 'Interro', valeur: note.noteInterrogation),
              _SousNote(label: 'Examen', valeur: note.noteExamen),
            ],
          ),
        ],
      ),
    );
  }
}

class _SousNote extends StatelessWidget {
  final String label;
  final double? valeur;

  const _SousNote({required this.label, this.valeur});

  @override
  Widget build(BuildContext context) {
    final texte = valeur != null ? valeur!.toStringAsFixed(2) : '–';
    return Expanded(
      child: Column(
        children: [
          Text(
            texte,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppTheme.textSecondaryOf(context),
                  fontSize: 14,
                ),
          ),
        ],
      ),
    );
  }
}
