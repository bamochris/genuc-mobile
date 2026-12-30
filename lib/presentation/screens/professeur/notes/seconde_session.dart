import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/professeur/classe_cours.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/professeur_pedagogie_service.dart';
import '../../../widgets/champ_cote.dart';
import '../../../widgets/portail_widgets.dart';

/// Fiche de seconde session. Instruction 021/MINESU/2019, § 60 : seule la cote
/// d'examen change, la moyenne annuelle reste acquise.
class SecondeSession extends StatefulWidget {
  final ClasseCours classe;
  final String annee;
  final Ponderation ponderation;

  const SecondeSession({
    super.key,
    required this.classe,
    required this.annee,
    required this.ponderation,
  });

  @override
  State<SecondeSession> createState() => _SecondeSessionState();
}

class _SecondeSessionState extends State<SecondeSession> {
  List<Fiche>? _lignes;
  final Map<String, double?> _saisies = {};
  bool _tous = false;
  bool _envoi = false;
  String? _message;
  bool _succes = true;

  ProfesseurPedagogieService get _service =>
      context.read<ProfesseurPedagogieService>();

  @override
  void initState() {
    super.initState();
    _charger();
  }

  static bool _dejaCotee(Fiche n) => n.decimalOuNul('noteRattrapage') != null;

  /// Encodable : première session publiée, ou cote pas encore visée.
  static bool _ouverte(Fiche n) =>
      n.texte('statut') == (_dejaCotee(n) ? 'SOUMISE' : 'PUBLIEE');

  Future<void> _charger() async {
    try {
      final notes = await _service.notesDeLaClasse(widget.classe, widget.annee);
      if (!mounted) return;
      setState(() {
        _saisies.clear();
        _lignes = notes
            .where((n) => n.texte('statut') == 'PUBLIEE' || _dejaCotee(n))
            .toList();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _lignes = const [];
        _message = e.message;
        _succes = false;
      });
    }
  }

  Future<void> _transmettre() async {
    setState(() {
      _envoi = true;
      _message = null;
    });
    try {
      final reponse = await _service.enregistrerSecondeSession(
        widget.classe.coursId,
        widget.annee,
        [
          for (final s in _saisies.entries)
            if (s.value != null)
              {'noteId': int.tryParse(s.key) ?? s.key, 'noteExamen': s.value},
        ],
      );
      if (!mounted) return;
      setState(() {
        _message =
            '${reponse.entier('enregistrees')} cote(s) de seconde '
            'session transmise(s) au chef de département.';
        _succes = true;
        _lignes = null;
      });
      await _charger();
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
    final lignes = _lignes;
    final visibles = (lignes ?? const <Fiche>[])
        .where(
          (n) =>
              _tous ||
              _dejaCotee(n) ||
              (n.decimalOuNul('noteRetenue', alias: const ['noteFinale']) ??
                      0) <
                  widget.ponderation.seuilReussite,
        )
        .toList();
    final attenue = TextStyle(
      fontSize: 14,
      color: AppTheme.textMutedOf(context),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_message != null)
          BandeauMessage(
            message: _message!,
            succes: _succes,
            onFermer: () => setState(() => _message = null),
          ),
        Text(
          'Seule la cote d\'examen change. La moyenne annuelle reste celle de '
          'la première session, et la cote retenue ne descend pas sous celle '
          'déjà obtenue. Inscrivez 0 pour un étudiant absent.',
          style: attenue,
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            'Afficher aussi les étudiants qui ont '
            '${widget.ponderation.seuilReussite
                .toString()
                .replaceAll(RegExp(r'\.0$'), '')} ou plus',
          ),
          value: _tous,
          onChanged: (v) => setState(() => _tous = v ?? false),
        ),
        if (lignes == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (visibles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Text(
              'Aucun étudiant à présenter en seconde session. Les cotes de '
              'première session doivent d\'abord être publiées.',
              textAlign: TextAlign.center,
              style: attenue,
            ),
          )
        else ...[
          for (final n in visibles) ...[_ligne(n), const SizedBox(height: 10)],
          ElevatedButton(
            onPressed: _envoi || !_saisies.values.any((v) => v != null)
                ? null
                : _transmettre,
            child: Text(
              _envoi ? 'Enregistrement…' : 'Transmettre au chef de département',
            ),
          ),
        ],
      ],
    );
  }

  Widget _ligne(Fiche n) {
    final retenue = _saisies.containsKey(n.id)
        ? widget.ponderation.secondeSession(n, _saisies[n.id])
        : n.decimalOuNul('noteRetenue');
    String cote(double? v) => v == null ? '–' : v.toStringAsFixed(2);

    return CartePortail(
      key: ValueKey('seconde-${n.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              n.texte('etudiantNom'),
              n.texte('etudiantPrenom'),
            ].where((v) => v.isNotEmpty).join(' '),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          LigneDetail(libelle: 'Matricule', valeur: n.texte('matricule')),
          LigneDetail(
            libelle: 'Moyenne annuelle',
            valeur: cote(
              widget.ponderation.moyenneAnnuelle(
                n.decimalOuNul('noteTP'),
                n.decimalOuNul('noteInterrogation'),
              ),
            ),
          ),
          LigneDetail(
            libelle: '1re session',
            valeur:
                'examen ${cote(n.decimalOuNul('noteExamen'))}, '
                'cote ${cote(n.decimalOuNul('noteFinale'))}',
          ),
          LigneDetail(libelle: 'Cote retenue', valeur: cote(retenue)),
          const SizedBox(height: 10),
          ChampCote(
            libelle: 'Examen, 2e session',
            valeur: n.decimalOuNul('noteRattrapage'),
            actif: _ouverte(n),
            onChange: (v) => setState(() => _saisies[n.id] = v),
          ),
        ],
      ),
    );
  }
}
