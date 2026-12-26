import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/professeur_pedagogie_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/portail_widgets.dart';

/// Statuts d'une cote, dans l'ordre du circuit : le professeur soumet, le chef
/// de département vise, la faculté valide, l'administration publie.
const Map<String, (String, Color)> statutsCotes = {
  'EN_COURS': ('En cours de saisie', AppTheme.statutOrange),
  'SOUMISE': ('Soumise au département', AppTheme.statutBleu),
  'VALIDEE_CHEF': ('Visée par le département', AppTheme.statutBleu),
  'VALIDEE': ('Validée par la faculté ou la section', AppTheme.statutViolet),
  'CONTESTEE': ('En recours', AppTheme.statutRouge),
  'PUBLIEE': ('Publiée', AppTheme.statutVert),
};

/// Historique des cotes encodées par l'enseignant, filtrable par cours et par
/// statut.
class HistoriqueNotesScreen extends StatefulWidget {
  const HistoriqueNotesScreen({super.key});

  @override
  State<HistoriqueNotesScreen> createState() => _HistoriqueNotesScreenState();
}

class _HistoriqueNotesScreenState extends State<HistoriqueNotesScreen> {
  List<Fiche> _historique = const [];
  Map<String, String> _cours = const {};
  String? _filtreCours;
  String? _filtreStatut;

  bool _chargement = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    final professeurId = context.read<AuthProvider>().user?.id ?? '';
    final service = context.read<ProfesseurPedagogieService>();

    setState(() {
      _chargement = true;
      _erreur = null;
    });

    try {
      final cours = await service.mesCours(professeurId);
      final historique = await service.historiqueNotes(professeurId);
      if (!mounted) return;
      setState(() {
        _cours = {for (final c in cours) c.id: c.texte('code')};
        _historique = historique;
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

  List<Fiche> get _filtrees => _historique.where((n) {
        final cours = _filtreCours == null ||
            n.texte('coursId') == _filtreCours;
        final statut =
            _filtreStatut == null || n.texte('statut') == _filtreStatut;
        return cours && statut;
      }).toList();

  @override
  Widget build(BuildContext context) {
    return PagePortail(
      titre: 'Historique des cotes',
      sousTitre: 'Cotes encodées, tous cours confondus',
      onRafraichir: _charger,
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: _historique.isEmpty,
        onReessayer: _charger,
        iconeVide: Icons.history_rounded,
        messageVide: 'Aucune cote encodée.',
        enfant: ListView(
          padding: Responsive.margePage(context),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            BarreFiltres(
              filtres: [
                FiltreDeroulant<String>(
                  libelle: 'Cours',
                  valeur: _filtreCours,
                  options: [
                    const DropdownMenuItem(value: null, child: Text('Tous')),
                    for (final entree in _cours.entries)
                      DropdownMenuItem(
                        value: entree.key,
                        child: Text(entree.value),
                      ),
                  ],
                  onChange: (v) => setState(() => _filtreCours = v),
                ),
                FiltreDeroulant<String>(
                  libelle: 'Statut',
                  valeur: _filtreStatut,
                  options: [
                    const DropdownMenuItem(value: null, child: Text('Tous')),
                    for (final entree in statutsCotes.entries)
                      DropdownMenuItem(
                        value: entree.key,
                        child: Text(entree.value.$1),
                      ),
                  ],
                  onChange: (v) => setState(() => _filtreStatut = v),
                ),
              ],
            ),
            if (_filtrees.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Text(
                  'Aucune cote ne correspond à ces filtres.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMutedOf(context)),
                ),
              )
            else
              for (final note in _filtrees) ...[
                _CarteNoteHistorique(note: note, statuts: statutsCotes),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }
}

class _CarteNoteHistorique extends StatelessWidget {
  final Fiche note;
  final Map<String, (String, Color)> statuts;

  const _CarteNoteHistorique({required this.note, required this.statuts});

  @override
  Widget build(BuildContext context) {
    // `noteRetenue` prime sur `noteFinale` : c'est elle qui compte après
    // rattrapage.
    final valeur =
        note.decimalOuNul('noteRetenue') ?? note.decimalOuNul('noteFinale');
    final statut = statuts[note.texte('statut')] ??
        (note.texte('statut'), AppTheme.statutNavy);

    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [note.texte('etudiantPrenom'), note.texte('etudiantNom')]
                          .where((v) => v.isNotEmpty)
                          .join(' ')
                          .trim()
                          .isEmpty
                      ? '—'
                      : [note.texte('etudiantPrenom'), note.texte('etudiantNom')]
                          .where((v) => v.isNotEmpty)
                          .join(' '),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Pastille(texte: statut.$1, couleur: statut.$2),
            ],
          ),
          const SizedBox(height: 6),
          LigneDetail(libelle: 'Cours', valeur: note.texte('coursCode')),
          LigneDetail(
            libelle: 'Cote',
            valeur: valeur == null ? '—' : '${valeur.toStringAsFixed(2)}/20',
          ),
          LigneDetail(
            libelle: 'Année',
            valeur: note.texte('anneeAcademique', defaut: '—'),
          ),
          LigneDetail(
            libelle: 'Encodée le',
            valeur: formatDateObjet(note.date('creeLe')),
          ),
        ],
      ),
    );
  }
}
