import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/models/professeur/classe_cours.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/professeur_pedagogie_service.dart';
import '../../../providers/annees_academiques_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/champ_cote.dart';
import '../../../widgets/formulaire_dynamique.dart';
import '../../../widgets/portail_widgets.dart';
import 'historique_notes_screen.dart';
import 'seconde_session.dart';

typedef _Cotes = ({double? tp, double? interrogation, double? examen});

/// Une ligne de la fiche : les cotes à l'écran et celles du serveur.
class _SaisieEtudiant {
  final String inscriptionId;
  final String nom;
  final String matricule;
  final String statut;

  /// Publiée ou passée en seconde session : la première session est close.
  final bool close;

  _Cotes cotes;
  _Cotes enregistrees;

  _SaisieEtudiant({
    required this.inscriptionId,
    required this.nom,
    required this.matricule,
    required this.statut,
    required this.close,
    required this.cotes,
  }) : enregistrees = cotes;

  bool get modifiee => cotes != enregistrees;

  double? finale(Ponderation p) =>
      p.finale(cotes.tp, cotes.interrogation, cotes.examen);

  Map<String, dynamic> versJson(String professeurId) => {
    'inscriptionId': int.tryParse(inscriptionId) ?? inscriptionId,
    'noteTP': cotes.tp,
    'noteInterrogation': cotes.interrogation,
    'noteExamen': cotes.examen,
    'professeurId': professeurId,
  };
}

/// Fiche de cotes d'une classe, pour un cours et une session.
///
/// Reprend le comportement du portail web, y compris l'enregistrement
/// automatique cinq secondes après la dernière frappe : une session d'encodage
/// dure vingt minutes, et perdre la saisie sur un appel entrant est le
/// scénario le plus courant sur téléphone.
class SaisieNotesScreen extends StatefulWidget {
  const SaisieNotesScreen({super.key});

  @override
  State<SaisieNotesScreen> createState() => _SaisieNotesScreenState();
}

class _SaisieNotesScreenState extends State<SaisieNotesScreen> {
  Map<String, ClasseCours> _classes = const {};
  String? _cle;
  int _session = 1;
  Ponderation? _ponderation;

  /// Change quand un changement de fiche est refusé : les listes déroulantes
  /// reviennent alors au choix qui correspond aux cotes affichées.
  int _revision = 0;

  ClasseCours? get _classe => _classes[_cle];

  /// C'est ici que l'année en dur coûtait le plus cher : cet écran enregistre
  /// TOUT SEUL, cinq secondes après la dernière frappe, sur
  /// `POST /api/notes/lot/{coursId}/{annee}`. Un enseignant qui saisissait sans
  /// jamais toucher au champ écrivait ses notes sous un libellé déduit de
  /// l'horloge de son téléphone — invisibles dans l'année qu'il enseigne si
  /// son établissement ne l'a pas ouverte sous ce nom-là.
  String? _annee;

  List<_SaisieEtudiant> _etudiants = [];
  bool _chargement = true;
  bool _chargementEtudiants = false;
  String? _erreur;
  String? _message;
  bool _messageSucces = true;

  Timer? _minuterieAutoEnregistrement;
  bool _enregistrementAuto = false;
  DateTime? _dernierEnregistrement;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _chargerCours());
  }

  @override
  void dispose() {
    // Quitter l'écran dans les cinq secondes ne doit pas perdre la saisie.
    if (_minuterieAutoEnregistrement?.isActive ?? false) {
      _envoyer(_etudiants.where((e) => e.modifiee).toList()).ignore();
    }
    _minuterieAutoEnregistrement?.cancel();
    super.dispose();
  }

  late final ProfesseurPedagogieService _service = context
      .read<ProfesseurPedagogieService>();

  late final String _professeurId = context.read<AuthProvider>().user?.id ?? '';

  Future<void> _chargerCours() async {
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    await _chargerAnnees();
    try {
      final classes = await _service.mesClasses(_professeurId);
      if (!mounted) return;
      setState(() {
        _classes = classes;
        if (!classes.containsKey(_cle)) {
          _cle = null;
          _etudiants = [];
        }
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

  /// L'année vient du référentiel de l'établissement, jamais du calendrier.
  Future<void> _chargerAnnees() async {
    final referentiel = context.read<AnneesAcademiquesProvider>();
    await referentiel.charger(role: context.read<AuthProvider>().user?.role);
    if (!mounted) return;
    setState(() => _annee ??= referentiel.anneeParDefaut);
  }

  Future<void> _chargerPonderation() async {
    final classe = _classe;
    final annee = _annee;
    setState(() => _ponderation = null);
    if (classe == null || annee == null) return;
    try {
      final p = await _service.ponderation(classe.coursId, annee);
      if (mounted && _classe == classe && _annee == annee) {
        setState(() => _ponderation = p);
      }
    } on ApiException {
      // L'aperçu retombe sur 30 / 20 / 50 ; la cote qui compte est au serveur.
    }
  }

  /// Une autre classe, année ou session : la saisie en attente part d'abord.
  Future<void> _changerDeFiche(VoidCallback appliquer) async {
    if (!await _enregistrer(automatique: true)) {
      if (mounted) setState(() => _revision++);
      return;
    }
    if (!mounted) return;
    setState(() {
      appliquer();
      _etudiants = [];
      _message = null;
    });
    await _chargerPonderation();
  }

  Future<void> _chargerEtudiants() async {
    final classe = _classe;
    final annee = _annee;
    if (classe == null) {
      setState(() {
        _message = 'Sélectionnez d\'abord une classe et un cours.';
        _messageSucces = false;
      });
      return;
    }
    if (annee == null) {
      setState(() {
        _message =
            'Aucune année académique n\'est ouverte pour votre '
            'établissement : la saisie est impossible.';
        _messageSucces = false;
      });
      return;
    }
    if (!await _enregistrer(automatique: true) || !mounted) return;

    setState(() => _chargementEtudiants = true);

    try {
      final tous = await _service.etudiantsDeLaClasse(classe);
      final inscrits = tous
          .where((e) => e.texte('anneeAcademique', defaut: annee) == annee)
          .toList();
      final notes = await _service.notesDeLaClasse(classe, annee);

      final parInscription = <String, Fiche>{
        for (final n in notes) n.texte('inscriptionId'): n,
      };

      if (!mounted) return;
      setState(() {
        _etudiants = inscrits.map((e) {
          final note = parInscription[e.id];
          return _SaisieEtudiant(
            inscriptionId: e.id,
            nom: [
              e.texte('nom'),
              e.texte('prenom'),
            ].where((v) => v.isNotEmpty).join(' '),
            matricule: e.texte('matricule'),
            statut: note?.texte('statut') ?? '',
            close:
                note != null &&
                (note.texte('statut') == 'PUBLIEE' ||
                    note.decimalOuNul('noteRattrapage') != null),
            cotes: (
              tp: note?.decimalOuNul('noteTP'),
              interrogation: note?.decimalOuNul('noteInterrogation'),
              examen: note?.decimalOuNul('noteExamen'),
            ),
          );
        }).toList();
        _chargementEtudiants = false;
        if (inscrits.isEmpty) {
          final autres =
              tous.map((e) => e.texte('anneeAcademique')).toSet().join(', ');
          _message = 'Aucun étudiant de cette classe n\'est inscrit en $annee.'
              '${autres.isEmpty ? '' : ' Ils sont inscrits en $autres : '
                  'choisissez cette année académique.'}';
          _messageSucces = false;
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _etudiants = [];
        _chargementEtudiants = false;
        _message = e.message;
        _messageSucces = false;
      });
    }
  }

  void _programmerEnregistrementAuto() {
    _minuterieAutoEnregistrement?.cancel();
    _minuterieAutoEnregistrement = Timer(
      const Duration(seconds: 5),
      () => _enregistrer(automatique: true),
    );
  }

  Future<void> _envoyer(List<_SaisieEtudiant> lignes) =>
      _service.enregistrerNotes(
        coursId: _classe!.coursId,
        annee: _annee!,
        notes: lignes.map((e) => e.versJson(_professeurId)).toList(),
      );

  /// Rend `false` quand des cotes restent à l'écran sans être enregistrées.
  ///
  /// Seules les lignes modifiées partent : renvoyer toute la classe faisait
  /// échouer l'ensemble dès qu'une cote était publiée, et effaçait des visas.
  Future<bool> _enregistrer({bool automatique = false}) async {
    _minuterieAutoEnregistrement?.cancel();
    final lignes = _etudiants.where((e) => e.modifiee).toList();
    if (lignes.isEmpty) {
      if (!automatique) {
        setState(() {
          _message = 'Aucune modification à enregistrer.';
          _messageSucces = true;
        });
      }
      return true;
    }
    final envoyees = {for (final e in lignes) e: e.cotes};
    if (automatique) setState(() => _enregistrementAuto = true);

    try {
      await _envoyer(lignes);
      envoyees.forEach((e, cotes) => e.enregistrees = cotes);
      if (!mounted) return true;
      setState(() {
        _dernierEnregistrement = DateTime.now();
        _enregistrementAuto = false;
        if (!automatique) {
          _message =
              'Brouillon enregistré. Il n\'est pas encore soumis au '
              'chef de département.';
          _messageSucces = true;
        }
      });
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        _enregistrementAuto = false;
        // Même en enregistrement automatique, l'échec est signalé : silencieux,
        // il laisserait croire la saisie sauvegardée alors qu'elle ne l'est pas.
        _message = automatique
            ? 'Enregistrement automatique impossible : ${e.message}'
            : e.message;
        _messageSucces = false;
      });
      return false;
    }
  }

  /// Enregistre les dernières saisies puis soumet les brouillons de la classe.
  Future<void> _soumettre() async {
    final classe = _classe;
    final annee = _annee;
    if (classe == null || annee == null) return;
    if (!await _enregistrer(automatique: true) || !mounted) return;
    try {
      final reponse = await _service.soumettreNotes(classe, annee);
      if (!mounted) return;
      setState(() {
        _message = reponse.texte(
          'message',
          defaut: 'Cotes soumises au chef de département.',
        );
        _messageSucces = true;
      });
      await _chargerEtudiants();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.message;
        _messageSucces = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PagePortail(
      titre: 'Fiche de cotes',
      sousTitre: 'Moyenne annuelle et examen, par classe et par session',
      onRafraichir: _chargerCours,
      actions: [
        if (_etudiants.isNotEmpty)
          TextButton.icon(
            onPressed: _soumettre,
            icon: const Icon(Icons.send_rounded),
            label: const Text('Soumettre'),
          ),
      ],
      boutonPrincipal: _etudiants.isEmpty
          ? null
          : ElevatedButton(
              onPressed: () => _enregistrer(),
              child: const Text('Enregistrer'),
            ),
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: _classes.isEmpty,
        onReessayer: _chargerCours,
        iconeVide: Icons.menu_book_rounded,
        messageVide: 'Aucun cours ne vous est attribué.',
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
            _EtatEnregistrement(
              enCours: _enregistrementAuto,
              dernier: _dernierEnregistrement,
            ),
            SelecteurCours(
              key: ValueKey('classe-$_revision'),
              libelle: 'Classe et cours',
              valeur: _cle,
              cours: _classes.map((cle, c) => MapEntry(cle, c.libelle)),
              onChange: (v) => _changerDeFiche(() => _cle = v),
            ),
            const SizedBox(height: 12),
            Builder(
              builder: (context) {
                final referentiel = context.watch<AnneesAcademiquesProvider>();
                return SelecteurAnnee(
                  key: ValueKey('annee-$_revision'),
                  valeur: _annee,
                  annees: referentiel.annees,
                  anneeActive: referentiel.anneeActive,
                  chargement: referentiel.chargement,
                  onChange: (v) => _changerDeFiche(() => _annee = v),
                );
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey('session-$_revision'),
              initialValue: _session,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Session'),
              items: const [
                DropdownMenuItem(value: 1, child: Text('Première session')),
                DropdownMenuItem(value: 2, child: Text('Seconde session')),
              ],
              onChanged: (v) => _changerDeFiche(() => _session = v ?? 1),
            ),
            if (_ponderation != null) ...[
              const SizedBox(height: 10),
              Text(
                _ponderation!.libelle,
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textMutedOf(context),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_session == 2) ...[
              if (_classe != null && _annee != null)
                SecondeSession(
                  key: ValueKey('$_cle-$_annee'),
                  classe: _classe!,
                  annee: _annee!,
                  ponderation: _ponderation ?? const Ponderation(),
                ),
            ] else ...[
              ElevatedButton.icon(
                onPressed: _chargementEtudiants ? null : _chargerEtudiants,
                icon: const Icon(Icons.groups_rounded, size: 18),
                label: Text(
                  _chargementEtudiants ? 'Chargement…' : 'Ouvrir la fiche',
                ),
              ),
              const SizedBox(height: 20),
              if (_etudiants.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 30),
                  child: Text(
                    _cle == null
                        ? 'Sélectionnez une classe et un cours, puis ouvrez la fiche.'
                        : 'Aucun étudiant affiché pour cette classe.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.textMutedOf(context)),
                  ),
                )
              else ...[
                EnteteSection(
                  titre:
                      '${_etudiants.length} étudiant'
                      '${_etudiants.length > 1 ? 's' : ''}',
                ),
                for (final etudiant in _etudiants) ...[
                  _LigneSaisie(
                    key: ValueKey(etudiant.inscriptionId),
                    etudiant: etudiant,
                    ponderation: _ponderation ?? const Ponderation(),
                    onChange: () {
                      setState(() {});
                      _programmerEnregistrementAuto();
                    },
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Bandeau discret de l'enregistrement automatique.
class _EtatEnregistrement extends StatelessWidget {
  final bool enCours;
  final DateTime? dernier;

  const _EtatEnregistrement({required this.enCours, required this.dernier});

  @override
  Widget build(BuildContext context) {
    if (!enCours && dernier == null) return const SizedBox.shrink();

    final heure = dernier == null
        ? ''
        : '${dernier!.hour.toString().padLeft(2, '0')}:'
              '${dernier!.minute.toString().padLeft(2, '0')}:'
              '${dernier!.second.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(
            enCours ? Icons.sync_rounded : Icons.check_circle_rounded,
            size: 15,
            color: AppTheme.accentLisible(
              context,
              enCours ? AppTheme.warning : AppTheme.success,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              enCours
                  ? 'Enregistrement automatique…'
                  : 'Enregistré automatiquement à $heure',
              style: TextStyle(
                fontSize: 14,
                color: AppTheme.textMutedOf(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Une ligne de la fiche. Le tableau du web ne tient pas sur un téléphone :
/// chaque étudiant occupe une carte.
class _LigneSaisie extends StatelessWidget {
  final _SaisieEtudiant etudiant;
  final Ponderation ponderation;
  final VoidCallback onChange;

  const _LigneSaisie({
    super.key,
    required this.etudiant,
    required this.ponderation,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final finale = etudiant.finale(ponderation);
    final cotes = etudiant.cotes;
    final annuelle = ponderation.moyenneAnnuelle(cotes.tp, cotes.interrogation);
    void changer(_Cotes nouvelles) {
      etudiant.cotes = nouvelles;
      onChange();
    }

    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      etudiant.nom,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [
                        etudiant.matricule,
                        statutsCotes[etudiant.statut]?.$1 ?? '',
                      ].where((v) => v.isNotEmpty).join(', '),
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textMutedOf(context),
                      ),
                    ),
                  ],
                ),
              ),
              Pastille(
                texte: finale == null ? '–' : '${finale.toStringAsFixed(2)}/20',
                couleur: finale == null
                    ? AppTheme.statutNavy
                    : (finale >= 10
                          ? AppTheme.statutVert
                          : AppTheme.statutRouge),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LigneOuColonne(
            espacement: 10,
            seuil: 420,
            enfants: [
              ChampCote(
                libelle: 'TP',
                valeur: cotes.tp,
                actif: !etudiant.close,
                onChange: (v) => changer((
                  tp: v,
                  interrogation: etudiant.cotes.interrogation,
                  examen: etudiant.cotes.examen,
                )),
              ),
              ChampCote(
                libelle: 'Interrogations',
                valeur: cotes.interrogation,
                actif: !etudiant.close,
                onChange: (v) => changer((
                  tp: etudiant.cotes.tp,
                  interrogation: v,
                  examen: etudiant.cotes.examen,
                )),
              ),
              ChampCote(
                libelle: 'Examen',
                valeur: cotes.examen,
                actif: !etudiant.close,
                onChange: (v) => changer((
                  tp: etudiant.cotes.tp,
                  interrogation: etudiant.cotes.interrogation,
                  examen: v,
                )),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Moyenne annuelle : ${annuelle?.toStringAsFixed(2) ?? '–'}',
            style: TextStyle(
              fontSize: 14,
              color: AppTheme.textSecondaryOf(context),
            ),
          ),
        ],
      ),
    );
  }
}
