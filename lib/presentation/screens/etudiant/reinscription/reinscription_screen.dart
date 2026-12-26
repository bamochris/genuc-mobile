import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/commun_service.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/student_provider.dart';
import '../../../widgets/portail_widgets.dart';
import '../demarches/demarches_screens.dart' show statutDemande;

/// Demande de réinscription pour l'année suivante.
///
/// Transposition de `etudiant/reinscription/Reinscription.jsx`. Le web
/// contrôle trois prérequis avant d'autoriser l'envoi — année ouverte, dossier
/// complet, dettes soldées — et les affiche un par un. Les reproduire ici est
/// le cœur de l'écran : sans eux, l'étudiant envoie une demande que le
/// secrétariat rejettera, sans savoir ce qui manquait.
class ReinscriptionScreen extends StatefulWidget {
  const ReinscriptionScreen({super.key});

  @override
  State<ReinscriptionScreen> createState() => _ReinscriptionScreenState();
}

class _ReinscriptionScreenState extends State<ReinscriptionScreen> {
  List<Fiche> _annees = const [];
  List<Fiche> _vacations = const [];
  List<Fiche> _documents = const [];
  Fiche? _demandeExistante;
  String _etudiantId = '';
  double _soldeDu = 0;

  String? _anneeId;
  String? _vacationId;
  final _commentaire = TextEditingController();
  bool _declareBourse = false;

  bool _chargement = true;
  bool _envoi = false;
  String? _erreur;
  String? _message;
  bool _messageSucces = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  @override
  void dispose() {
    _commentaire.dispose();
    super.dispose();
  }

  Future<void> _charger() async {
    final user = context.read<AuthProvider>().user;
    final inscriptionId = user?.inscriptionId ?? '';
    final universiteId = user?.universiteId ?? '';

    setState(() {
      _chargement = true;
      _erreur = null;
    });

    final service = context.read<EtudiantAcademiqueService>();
    final commun = context.read<CommunService>();
    final finances = context.read<StudentProvider>();
    try {
      if (inscriptionId.isEmpty || universiteId.isEmpty) {
        throw const ApiException(
            'Votre compte n\'est rattaché à aucune inscription.');
      }
      // Un échec se dit : tu, il ferait passer une dette pour soldée ou une
      // demande en cours pour absente.
      final inscription = await service.inscription(inscriptionId);
      final demandes = await service.mesDemandes();
      final annees = await commun.anneesAcademiques();
      final vacations = await commun.vacationsOuvertes(universiteId);
      final documents = await service.documentsPersonnels(inscriptionId);
      await finances.loadSituationFinanciere();
      final situation = finances.situationFinanciere;
      if (finances.error != null || situation == null) {
        throw const ApiException(
            'Votre situation financière n\'a pas pu être chargée.');
      }

      if (!mounted) return;
      setState(() {
        _etudiantId = inscription.texte('etudiantId');
        _soldeDu = situation.totalReste;
        _annees = annees;
        _vacations = vacations;
        _documents = documents;
        _demandeExistante = demandes
            .where((d) => d.texte('typeDemande') == 'REINSCRIPTION')
            .firstOrNull;
        _anneeId ??= annees.where((a) => a.booleen('active')).firstOrNull?.id;
        _chargement = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e is ApiException ? e.message : e.toString();
        _chargement = false;
      });
    }
  }

  /// Les trois pièces que le web exige aussi.
  static const _piecesRequises = {
    'PHOTO_IDENTITE': 'photo d\'identité',
    'DIPLOME_ETAT': 'diplôme d\'État',
    'ACTE_NAISSANCE': 'acte de naissance',
  };

  List<String> get _piecesManquantes => [
        for (final MapEntry(key: type, value: nom) in _piecesRequises.entries)
          if (!_documents
              .any((d) => d.texte('type') == type && d.booleen('valide')))
            nom,
      ];

  /// Une demande refusée, annulée ou de l'an passé n'empêche pas d'en déposer
  /// une autre.
  bool get _demandeEnCours => const {
        'SOUMISE',
        'EN_VERIFICATION_ADMIN',
        'COMPLEMENTS_DEMANDES',
        'EN_AVIS_DEPARTEMENT',
        'EN_AVIS_DOYEN',
        'EN_VALIDATION_SG',
      }.contains(_demandeExistante?.texte('statut'));

  /// Une vacation se recrée chaque année : seules celles de l'année choisie.
  List<Fiche> get _vacationsDeLAnnee => _vacations
      .where((v) => v.texte('anneeAcademiqueId').isEmpty ||
          v.texte('anneeAcademiqueId') == _anneeId)
      .toList();

  bool get _anneeOuverte => _annees.isNotEmpty;

  List<(String, bool)> get _prerequis => [
        ('Une année académique est ouverte à la réinscription', _anneeOuverte),
        (
          _piecesManquantes.isEmpty
              ? 'Les pièces de mon dossier sont validées'
              : 'Pièces à faire valider : ${_piecesManquantes.join(', ')}',
          _piecesManquantes.isEmpty
        ),
        ('Mes frais sont soldés', _soldeDu <= 0),
      ];

  bool get _peutEnvoyer =>
      !_demandeEnCours &&
      _anneeId != null &&
      (_vacationsDeLAnnee.isEmpty || _vacationId != null) &&
      _prerequis.every((p) => p.$2);

  @override
  Widget build(BuildContext context) {
    return PagePortail(
      titre: 'Réinscription',
      sousTitre: 'Demander mon inscription pour l\'année suivante',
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

            if (_demandeExistante != null) ...[
              CartePortail(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _demandeEnCours
                                ? 'Demande en cours'
                                : 'Ma dernière demande',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        ?_pastilleStatut(),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LigneDetail(
                      libelle: 'Numéro',
                      valeur: _demandeExistante!.texte('numeroDemande'),
                    ),
                    LigneDetail(
                      libelle: 'Introduite le',
                      valeur: formatDate(
                        _demandeExistante!.texteOuNul(
                          'creeLe',
                          alias: const ['dateCreation'],
                        ),
                      ),
                    ),
                    if (_demandeExistante!.texte('commentaireFinal').isNotEmpty)
                      LigneDetail(
                        libelle: 'Réponse',
                        valeur: _demandeExistante!.texte('commentaireFinal'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],

            const EnteteSection(
              titre: 'Conditions à remplir',
              icone: Icons.checklist_rounded,
            ),
            CartePortail(
              child: Column(
                children: [
                  for (final (libelle, rempli) in _prerequis)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Icon(
                            rempli ? Icons.check_circle_rounded : Icons.cancel_rounded,
                            size: 18,
                            color: AppTheme.accentLisible(
                              context,
                              rempli ? AppTheme.statutVert : AppTheme.statutRouge,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              libelle,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.textSecondaryOf(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_soldeDu > 0) ...[
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Reste dû : ${formatMontant(_soldeDu)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color:
                              AppTheme.accentLisible(context, AppTheme.error),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),

            const EnteteSection(
              titre: 'Ma demande',
              icone: Icons.edit_rounded,
            ),
            CartePortail(
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _anneeId,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(labelText: 'Année académique *'),
                    items: _annees
                        .map((a) => DropdownMenuItem(
                              value: a.id,
                              child: Text(
                                a.texte('libelle', alias: const ['nom']),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() {
                      _anneeId = v;
                      _vacationId = null;
                    }),
                  ),
                  if (_vacationsDeLAnnee.isEmpty) ...[
                    const SizedBox(height: 14),
                    const Text('Aucune vacation ouverte pour cette année : '
                        'votre vacation actuelle sera reconduite.'),
                  ] else ...[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      key: ValueKey('vacation-$_anneeId'),
                      initialValue: _vacationId,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Vacation souhaitée *'),
                      items: _vacationsDeLAnnee
                          .map((v) => DropdownMenuItem(
                                value: v.id,
                                child: Text(
                                  [
                                    v.texte('nom'),
                                    if (v.decimalOuNul('fraisInscription') != null)
                                      '(${formatMontant(v.decimal('fraisInscription'), v.texte('deviseFrais'))})',
                                  ].join(' '),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => _vacationId = v),
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: _commentaire,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Commentaire',
                      alignLabelWithHint: true,
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _declareBourse,
                    title: const Text('Je souhaite demander une bourse'),
                    onChanged: (v) => setState(() => _declareBourse = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _peutEnvoyer && !_envoi ? _envoyer : null,
              icon: _envoi
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded),
              label: Text(
                _demandeEnCours
                    ? 'Demande déjà introduite'
                    : _envoi
                        ? 'Envoi…'
                        : 'Envoyer ma demande',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget? _pastilleStatut() {
    final statut = statutDemande(_demandeExistante!.texte('statut'));
    if (statut == null) return null;
    return Pastille(texte: statut.$1, couleur: statut.$2);
  }

  Future<void> _envoyer() async {
    final user = context.read<AuthProvider>().user;
    final service = context.read<EtudiantAcademiqueService>();

    setState(() => _envoi = true);
    try {
      // Deux temps, comme les autres démarches : la création rend un
      // brouillon, invisible du secrétariat tant qu'il n'est pas soumis.
      final creee = await service.creerDemande({
        'typeDemande': 'REINSCRIPTION',
        'universiteId': user?.universiteId,
        'etudiantId': _etudiantId,
        'inscriptionId': user?.inscriptionId,
        'motif': 'Réinscription pour l\'année académique '
            '${_annees.where((a) => a.id == _anneeId).first.texte('libelle')}',
        'justificationEtudiant': [
          if (_declareBourse) 'Souhaite déposer une demande de bourse.',
          _commentaire.text.trim(),
        ].join(' ').trim(),
        'vacationSouhaiteeId': ?_vacationId,
      });
      final id = creee.id;
      if (id.isNotEmpty) await service.soumettreDemande(id);

      if (!mounted) return;
      setState(() {
        _message = 'Demande de réinscription envoyée.';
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
}
