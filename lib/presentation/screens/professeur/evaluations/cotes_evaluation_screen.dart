import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/models/professeur/classe_cours.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/professeur_pedagogie_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/champ_cote.dart';
import '../../../widgets/formulaire_dynamique.dart';
import '../../../widgets/portail_widgets.dart';

/// Cotes d'une interrogation ou d'un TP, étudiant par étudiant.
///
/// Leur moyenne, pondérée par les coefficients, alimente la fiche de cotes.
class CotesEvaluationScreen extends StatefulWidget {
  final Fiche evaluation;

  const CotesEvaluationScreen({super.key, required this.evaluation});

  @override
  State<CotesEvaluationScreen> createState() => _CotesEvaluationScreenState();
}

class _CotesEvaluationScreenState extends State<CotesEvaluationScreen> {
  /// Classes entre lesquelles choisir quand l'évaluation est commune à
  /// plusieurs : on n'affiche jamais deux classes dans une même liste.
  Map<String, ClasseCours> _classes = const {};
  String? _cle;

  List<Fiche> _lignes = const [];
  final Map<String, double?> _saisies = {};
  bool _chargement = true;
  bool _envoi = false;
  String? _erreur;
  String? _message;
  bool _succes = true;

  ProfesseurPedagogieService get _service =>
      context.read<ProfesseurPedagogieService>();

  bool get _classeAChoisir => _classes.length > 1 && _cle == null;

  @override
  void initState() {
    super.initState();
    _preparer();
  }

  Future<void> _preparer() async {
    try {
      if (widget.evaluation.texte('vacationId').isEmpty) {
        final professeurId = context.read<AuthProvider>().user?.id ?? '';
        final toutes = await _service.mesClasses(professeurId);
        if (!mounted) return;
        _classes = {
          for (final e in toutes.entries)
            if (e.value.coursId == widget.evaluation.texte('coursId'))
              e.key: e.value,
        };
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.message;
        _chargement = false;
      });
      return;
    }
    await _charger();
  }

  Future<void> _charger() async {
    setState(() {
      _erreur = null;
      _lignes = const [];
      _saisies.clear();
      _chargement = !_classeAChoisir;
    });
    if (_classeAChoisir) return;
    final cle = _cle;
    try {
      final lignes = await _service.cotesEvaluation(
        widget.evaluation.id,
        _classes[cle]?.parametres ?? const {},
      );
      if (!mounted || cle != _cle) return;
      setState(() {
        _lignes = lignes;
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

  Future<void> _enregistrer() async {
    setState(() {
      _envoi = true;
      _message = null;
    });
    try {
      final reponse = await _service.enregistrerCotesEvaluation(
        widget.evaluation.id,
        [
          for (final s in _saisies.entries)
            {'inscriptionId': int.tryParse(s.key) ?? s.key, 'cote': s.value},
        ],
      );
      if (!mounted) return;
      await _charger();
      if (!mounted) return;
      setState(() {
        _message =
            '${reponse.entier('enregistrees')} cote(s) enregistrée(s). '
            'La fiche de cotes est à jour, en brouillon.';
        _succes = true;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.message;
        _succes = false;
      });
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final attenue = TextStyle(
      fontSize: 13,
      color: AppTheme.textMutedOf(context),
    );

    return PagePortail(
      titre: widget.evaluation.texte('titre', defaut: 'Cotes'),
      sousTitre: [
        _classes[_cle]?.nom ?? widget.evaluation.texte('classe'),
        widget.evaluation.texte('coursTitre'),
      ].where((v) => v.isNotEmpty).join(' : '),
      floatingActionButton: _saisies.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _envoi ? null : _enregistrer,
              icon: const Icon(Icons.save_rounded),
              label: Text(_envoi ? 'Enregistrement…' : 'Enregistrer'),
            ),
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: false,
        onReessayer: _preparer,
        enfant: ListView(
          padding: Responsive.margePage(context).copyWith(bottom: 96),
          children: [
            if (_message != null)
              BandeauMessage(
                message: _message!,
                succes: _succes,
                onFermer: () => setState(() => _message = null),
              ),
            if (_classes.length > 1) ...[
              SelecteurCours(
                libelle: 'Classe',
                valeur: _cle,
                cours: _classes.map((cle, c) => MapEntry(cle, c.nom)),
                onChange: (v) {
                  _cle = v;
                  _charger();
                },
              ),
              const SizedBox(height: 12),
            ],
            Text(
              'Une case vide est un manque de cote et ne compte pas dans la '
              'moyenne. Pour un étudiant absent sans justification, encodez 0. '
              'La moyenne calculée remplace celle de la fiche de cotes.',
              style: attenue,
            ),
            const SizedBox(height: 16),
            if (_lignes.isEmpty)
              Text(
                _classeAChoisir
                    ? 'Choisissez la classe à coter.'
                    : 'Aucun étudiant dans cette classe.',
                style: attenue,
              ),
            for (final l in _lignes) ...[
              CartePortail(
                key: ValueKey('$_cle-${l.texte('inscriptionId')}'),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              l.texte('nom'),
                              l.texte('prenom'),
                            ].where((v) => v.isNotEmpty).join(' '),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(l.texte('matricule'), style: attenue),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 110,
                      child: ChampCote(
                        libelle: 'Cote',
                        valeur: l.decimalOuNul('cote'),
                        onChange: (v) => setState(
                          () => _saisies[l.texte('inscriptionId')] = v,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}
