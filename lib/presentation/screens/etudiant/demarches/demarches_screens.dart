import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fichiers.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/commun_service.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../navigation/portail_shell.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/formulaire_dynamique.dart';
import '../../../widgets/portail_widgets.dart';
import '../../commun/ecran_ressource.dart';
import '../travaux/travaux_tfc_stages_screens.dart' show verifierTaille;
import 'demande_detail_screen.dart';
import 'transfert_demande_screen.dart';

/// Module « Démarches » du portail étudiant.
///
/// Regroupe ce qu'on demande à l'administration : changer de filière ou de
/// vacation, être transféré, obtenir une attestation, faire reconnaître un
/// diplôme étranger — et suivre l'état de tout cela.

/// Libellés des statuts du circuit de visa, repris de
/// `GestionDemandesAcademiques.jsx` (l'emoji du web est écarté : la pastille
/// porte déjà la couleur).
(String, Color)? statutDemande(String code) => switch (code.toUpperCase()) {
      'BROUILLON' => ('Brouillon', AppTheme.statutNavy),
      'SOUMISE' => ('Soumise', AppTheme.statutOrange),
      'EN_VERIFICATION_ADMIN' => ('Vérification administrative', AppTheme.statutBleu),
      'COMPLEMENTS_DEMANDES' => ('Compléments demandés', AppTheme.statutOrange),
      'EN_AVIS_DEPARTEMENT' => ('Avis département', AppTheme.statutBleu),
      'EN_AVIS_DOYEN' => ('Avis du responsable', AppTheme.statutBleu),
      'EN_VALIDATION_SG' => ('Validation SG', AppTheme.statutBleu),
      'VALIDEE' || 'VALIDE' => ('Validée', AppTheme.statutVert),
      'REFUSEE' || 'REFUSE' || 'REJETE' => ('Refusée', AppTheme.statutRouge),
      'ANNULEE' => ('Annulée', AppTheme.statutNavy),
      '' => null,
      _ => (code.replaceAll('_', ' '), AppTheme.statutNavy),
    };

/// Libellés de `TransfertDemande.StatutTransfert`, repris de
/// `SECRETAIRE_ACADEMIQUE/statutsTransfert.jsx`.
///
/// Le circuit de transfert a SON propre jeu de statuts, sans rapport avec
/// celui des demandes académiques : l'écran leur appliquait pourtant
/// [statutDemande], qui n'en connaît aucun. Chaque pastille retombait donc sur
/// le repli « code brut » et affichait « Bouche », « Soumis », « En
/// verification origine » — le nom interne, en l'état.
///
/// `BOUCHE` est bien la valeur déclarée par le serveur, et son sens ne se
/// suppose pas : `TransfertService` la pose à la création en journalisant
/// « Demande créée en brouillon », et les deux seules opérations qu'elle
/// autorise sont la soumission et la suppression. On affiche donc
/// « Brouillon » — le mot que l'application emploie partout ailleurs.
(String, Color)? statutTransfert(String code) => switch (code.toUpperCase()) {
      'BOUCHE' => ('Brouillon', AppTheme.statutNavy),
      'SOUMIS' => ('Soumise', AppTheme.statutOrange),
      'EN_VERIFICATION_ORIGINE' =>
        ('Vérification à l\'origine', AppTheme.statutBleu),
      'QUITUS_DELIVRE' => ('Quitus délivré', AppTheme.statutVert),
      'QUITUS_REFUSE' => ('Quitus refusé', AppTheme.statutRouge),
      'EN_EXAMEN_DESTINATION' =>
        ('Examen à destination', AppTheme.statutBleu),
      'EQUIVALENCES_EN_COURS' =>
        ('Équivalences en cours', AppTheme.statutBleu),
      'DECISION_FINALE' => ('Décision finale', AppTheme.statutBleu),
      'ACCEPTE' => ('Acceptée', AppTheme.statutVert),
      'ACCEPTE_SOUS_CONDITION' =>
        ('Acceptée sous condition', AppTheme.statutOrange),
      'REFUSE' => ('Refusée', AppTheme.statutRouge),
      'ESCALADE_MINISTERIELLE' =>
        ('Escalade ministérielle', AppTheme.statutRouge),
      'CLOTURE' => ('Clôturée', AppTheme.statutNavy),
      '' => null,
      _ => (code.replaceAll('_', ' '), AppTheme.statutNavy),
    };

/// Types réellement PROPOSÉS à la création.
///
/// « Inter-vacation » n'y figure plus, et c'était la valeur par défaut du
/// formulaire : `TransfertDemande` n'a jamais porté ni vacation d'origine ni
/// vacation de destination, aucun service ne traitait ce cas, et le serveur le
/// refuse désormais à la création. Un candidat pressé envoyait une demande
/// inexploitable sans avoir rien choisi, puis attendait une réponse qui ne
/// pouvait pas venir.
///
/// Le changement de vacation se demande par les DEMANDES ACADÉMIQUES
/// (`CHANGEMENT_VACATION`, ci-dessus), où le circuit est complet : vacation
/// actuelle, vacation souhaitée, instruction et visa.
const Map<String, String> typesTransfertProposes = {
  'INTER_FILIERE': 'Inter-filière (changer de filière)',
  'INTER_UNIVERSITAIRE': 'Inter-universitaire (changer d\'établissement)',
};

/// Libellés de TOUS les types, y compris celui qu'on ne propose plus : une
/// demande archivée doit rester lisible, et non afficher « INTER_VACATION »
/// brut dans l'historique.
String libelleTypeTransfert(String code) => switch (code.toUpperCase()) {
      'INTER_VACATION' => 'Inter-vacation',
      'INTER_FILIERE' => 'Inter-filière',
      'INTER_UNIVERSITAIRE' => 'Inter-universitaire',
      '' => 'Transfert',
      _ => code.replaceAll('_', ' '),
    };

/// Titre d'une demande de transfert dans la liste de suivi.
///
/// Le titre ne portait que l'établissement d'accueil. Depuis que le dépôt
/// exige la cascade complète (établissement → filière → promotion), deux
/// demandes vers le même établissement — le cas COURANT, puisqu'un
/// inter-filière n'en change pas — s'affichaient à l'identique : la liste ne
/// les distinguait plus. C'est la filière qui les sépare, elle passe devant.
///
/// Le serveur n'impose aucun des deux champs : `verifierCoherenceDestination`
/// ne vérifie que leur cohérence entre eux, afin que les dossiers anciens
/// restent relisibles. Chaque niveau peut donc manquer, et le titre se replie.
String titreTransfert(Fiche f) {
  final filiere = f.texte('filiereDestinationNom');
  final etablissement = f.texte(
    'universiteDestinationNom',
    alias: const ['universiteDestination', 'destination'],
  );
  if (filiere.isNotEmpty && etablissement.isNotEmpty) {
    return '$filiere, $etablissement';
  }
  if (filiere.isNotEmpty) return filiere;
  if (etablissement.isNotEmpty) return etablissement;
  return 'Demande de transfert';
}

/// Les deux seuls types qu'un étudiant peut introduire lui-même.
///
/// Réorientation, réintégration et suspension existent aussi côté serveur mais
/// sont ouvertes à l'administration (`ROLES_CREATION_MOUVEMENT`) : les
/// proposer ici produirait un refus systématique.
const Map<String, String> _typesOuvertsAEtudiant = {
  'CHANGEMENT_FILIERE': 'Changement de filière',
  'CHANGEMENT_VACATION': 'Changement de vacation',
};

// ─────────────────────────────────────────────────────────────
// Suivi des demandes
// ─────────────────────────────────────────────────────────────

class MesDemandesScreen extends StatelessWidget {
  const MesDemandesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<EtudiantAcademiqueService>();

    return EcranRessource(
      titre: 'Suivi de mes demandes',
      sousTitre: 'Où en sont mes démarches',
      messageVide: 'Vous n\'avez introduit aucune demande.',
      charger: service.mesDemandes,
      filtres: _filtres,
      description: DescriptionFiche(
        icone: Icons.fact_check_rounded,
        titre: (f) => libelleTypeDemande(f.texte('typeDemande')),
        sousTitre: (f) => f.texteOuNul('numeroDemande'),
        statut: (f) => statutDemande(f.texte('statut')),
        details: (f) => [
          LigneDetail(
            libelle: 'Introduite le',
            valeur: formatDate(f.texteOuNul('creeLe', alias: const ['dateCreation'])),
          ),
          if (f.texte('motif').isNotEmpty)
            LigneDetail(libelle: 'Motif', valeur: f.texte('motif')),
        ],
      ),
      actions: [
        ActionFiche(
          libelle: 'Détail',
          executer: (ctx, f) => Navigator.of(ctx).push<void>(
            MaterialPageRoute(builder: (_) => DemandeDetailScreen(id: f.id)),
          ),
        ),
        ActionFiche(
          libelle: 'Soumettre',
          visiblePour: _estACompleter,
          executer: (ctx, f) => service.soumettreDemande(f.id),
        ),
        ActionFiche(
          libelle: 'Ajouter une pièce',
          visiblePour: _estACompleter,
          executer: (ctx, f) async {
            final fichier = await Fichiers.choisir();
            if (fichier == null) return;
            await service.joindreADemande(f.id, verifierTaille(fichier));
          },
        ),
        ActionFiche(
          libelle: 'Annuler la demande',
          destructif: true,
          visiblePour: (f) =>
              const {'BROUILLON', 'SOUMISE'}.contains(f.texte('statut')),
          executer: (ctx, f) async {
            final confirme = await confirmer(
              ctx,
              titre: 'Annuler la demande',
              texte: 'Cette demande sera annulée. Cette action est '
                  'irréversible.',
              action: 'Annuler la demande',
              retour: 'Garder',
            );
            if (confirme) await service.annulerDemande(f.id);
          },
        ),
      ],
    );
  }

  static bool _estACompleter(Fiche f) =>
      const {'BROUILLON', 'COMPLEMENTS_DEMANDES'}.contains(f.texte('statut'));

  static final _filtres = [
    FiltreFiche(
      libelle: 'Type',
      options: {
        for (final code in const [
          'CHANGEMENT_FILIERE',
          'CHANGEMENT_VACATION',
          'REORIENTATION',
          'REINTEGRATION',
          'SUSPENSION',
          'REINSCRIPTION',
        ])
          code: libelleTypeDemande(code),
      },
      valeur: (f) => f.texte('typeDemande'),
    ),
    FiltreFiche(
      libelle: 'Statut',
      options: {
        for (final code in const [
          'BROUILLON',
          'SOUMISE',
          'EN_VERIFICATION_ADMIN',
          'COMPLEMENTS_DEMANDES',
          'EN_AVIS_DEPARTEMENT',
          'EN_AVIS_DOYEN',
          'EN_VALIDATION_SG',
          'VALIDEE',
          'REFUSEE',
          'ANNULEE',
        ])
          code: statutDemande(code)!.$1,
      },
      valeur: (f) => f.texte('statut'),
    ),
  ];
}

String libelleTypeDemande(String code) =>
    _typesOuvertsAEtudiant[code] ??
    switch (code) {
      'REORIENTATION' => 'Réorientation',
      'REINTEGRATION' => 'Réintégration',
      'SUSPENSION' => 'Suspension',
      'REINSCRIPTION' => 'Réinscription',
      '' => 'Demande',
      _ => code.replaceAll('_', ' '),
    };

// ─────────────────────────────────────────────────────────────
// Changement de filière / de vacation
// ─────────────────────────────────────────────────────────────

/// Formulaire de changement de filière ou de vacation.
///
/// Le web en fait deux pages (`NouvelleDemandeFiliere`,
/// `NouvelleDemandeVacation`) mais elles suivent le même circuit : créer un
/// brouillon, puis le soumettre. Seule la cible change — une filière ou une
/// vacation. Elles partagent donc cet écran, paramétré par [type].
class NouvelleDemandeScreen extends StatefulWidget {
  final String type;

  const NouvelleDemandeScreen({super.key, required this.type});

  @override
  State<NouvelleDemandeScreen> createState() => _NouvelleDemandeScreenState();
}

class _NouvelleDemandeScreenState extends State<NouvelleDemandeScreen> {
  final _cleFormulaire = GlobalKey<FormState>();
  final _motif = TextEditingController();

  Map<String, String> _cibles = const {};
  // Lue dans l'inscription : l'étudiant ne déclare pas d'où il vient.
  String _etudiantId = '';
  String _cibleActuelle = '';
  String _nomActuel = '';
  String? _cibleSouhaitee;
  // Promotion d'accueil dans la filière souhaitée. Le serveur l'exige depuis
  // l'audit du 08/10/2026 : sans elle, la réorientation gardait l'ancienne
  // promotion (filière B dans une promotion de A) et la demande est refusée
  // à la validation.
  List<Fiche> _promotions = const [];
  List<Fiche> _vacations = const [];
  String? _vacationSouhaitee;
  String? _erreurPromotions;

  /// Brouillon déjà créé quand un envoi échoue ensuite : une nouvelle
  /// tentative le reprend au lieu d'en créer un second.
  String? _brouillonId;
  bool _pieceEnvoyee = false;
  FichierChoisi? _piece;
  String? _promotionSouhaitee;
  bool _chargementPromotions = false;
  bool _chargement = true;
  bool _envoiEnCours = false;
  String? _erreur;
  String? _message;
  bool _messageSucces = true;

  bool get _estFiliere => widget.type == 'CHANGEMENT_FILIERE';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  @override
  void dispose() {
    _motif.dispose();
    super.dispose();
  }

  Future<void> _charger() async {
    final user = context.read<AuthProvider>().user;
    final universiteId = user?.universiteId ?? '';
    final inscriptionId = user?.inscriptionId ?? '';
    if (universiteId.isEmpty || inscriptionId.isEmpty) {
      setState(() {
        _chargement = false;
        _erreur = 'Votre compte n\'est rattaché à aucune inscription.';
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
      final inscription = await service.inscription(inscriptionId);
      final etudiantId = inscription.texte('etudiantId');
      final String actuelle, nomActuel;
      final List<Fiche> fiches;
      if (_estFiliere) {
        actuelle = inscription.texte('filiereId');
        nomActuel = inscription.texte('filiereNom');
        fiches = (await commun.filieres(universiteId))
            .where((f) => f.id != actuelle)
            .toList();
        _vacations = await commun.vacationsActives(universiteId);
      } else {
        final mienne = (await service.mesVacations(etudiantId))
            .where((v) => v.texte('inscriptionId') == inscriptionId)
            .firstOrNull;
        if (mienne == null) {
          throw const ApiException('Votre inscription n\'a pas encore de '
              'vacation : adressez-vous au secrétariat académique.');
        }
        actuelle = mienne.texte('vacationId');
        nomActuel = mienne.texte('vacationNom');
        fiches = (await commun.vacationsActives(universiteId))
            .where((v) => v.id != actuelle && _estPourMaClasse(v, mienne))
            .toList();
      }
      if (!mounted) return;
      setState(() {
        _etudiantId = etudiantId;
        _cibleActuelle = actuelle;
        _nomActuel = nomActuel;
        _cibles = {
          for (final f in fiches)
            f.id: f.texte('nom', alias: const ['libelle', 'intitule'], defaut: '–'),
        };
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

  /// Même année, et ouverte à ma promotion (sans promotion cochée, une
  /// vacation les dessert toutes).
  static bool _estPourMaClasse(Fiche vacation, Fiche mienne) {
    final promotions = vacation.listeTextes('promotionIds');
    return vacation.texte('anneeAcademiqueId') ==
            mienne.texte('anneeAcademiqueId') &&
        (promotions.isEmpty || promotions.contains(mienne.texte('promotionId')));
  }

  @override
  Widget build(BuildContext context) {
    final libelleCible = _estFiliere ? 'filière' : 'vacation';

    return PagePortail(
      titre: _estFiliere ? 'Changement de filière' : 'Changement de vacation',
      sousTitre: 'Demande adressée à votre établissement',
      onRafraichir: _charger,
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: false,
        onReessayer: _charger,
        enfant: Form(
          key: _cleFormulaire,
          child: ListView(
            padding: const EdgeInsets.all(16),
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
                      'Votre établissement examine la demande et vous répond '
                      'ici. Vous pourrez en '
                      'suivre l\'avancement dans « Suivi de mes demandes ».',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: '${_capitaliser(libelleCible)} actuelle',
                ),
                child: Text(_nomActuel),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _cibleSouhaitee,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: '${_capitaliser(libelleCible)} souhaitée *',
                  helperText: _cibles.isEmpty
                      ? 'Aucune autre $libelleCible ne vous est ouverte.'
                      : null,
                ),
                items: _optionsMenu,
                validator: (v) =>
                    (v == null || v.isEmpty) ? 'Champ obligatoire' : null,
                onChanged: (v) {
                  setState(() => _cibleSouhaitee = v);
                  if (_estFiliere) _chargerPromotions(v);
                },
              ),
              if (_estFiliere) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  // La clé change avec la filière : la sélection précédente,
                  // qui n'appartient plus à la liste, est oubliée.
                  key: ValueKey('promotion-$_cibleSouhaitee'),
                  initialValue: _promotionSouhaitee,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Promotion d\'accueil *',
                    helperText: _cibleSouhaitee == null
                        ? 'Choisissez d\'abord la filière souhaitée.'
                        : _chargementPromotions
                            ? 'Chargement des promotions…'
                            : _erreurPromotions != null
                            ? 'Promotions non chargées : $_erreurPromotions'
                            : (_promotions.isEmpty
                                ? 'Aucune promotion ouverte dans cette filière.'
                                : null),
                  ),
                  items: [
                    for (final p in _promotions)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text(
                          p.texte('libelle',
                              alias: const ['nom', 'niveau'], defaut: '–'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  validator: (v) => (v == null || v.isEmpty)
                      ? 'La promotion d\'accueil est obligatoire'
                      : null,
                  onChanged: (v) => setState(() {
                    _promotionSouhaitee = v;
                    _vacationSouhaitee = null;
                  }),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: ValueKey('vacation-$_promotionSouhaitee'),
                  initialValue: _vacationSouhaitee,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Vacation d\'accueil *',
                    helperText: _promotionSouhaitee == null
                        ? 'Choisissez d\'abord la promotion d\'accueil.'
                        : _vacationsDAccueil.isEmpty
                            ? 'Aucune vacation ouverte pour cette promotion.'
                            : null,
                  ),
                  items: [
                    for (final v in _vacationsDAccueil)
                      DropdownMenuItem(
                        value: v.id,
                        child: Text(
                          v.texte('nom', defaut: '–'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  validator: (v) => (v == null || v.isEmpty)
                      ? 'La vacation d\'accueil est obligatoire'
                      : null,
                  onChanged: (v) => setState(() => _vacationSouhaitee = v),
                ),
              ],
              const SizedBox(height: 14),
              TextFormField(
                controller: _motif,
                maxLines: 5,
                minLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Motif de la demande *',
                  alignLabelWithHint: true,
                  hintText: 'Expliquez les raisons de votre demande.',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Le motif est obligatoire.' : null,
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: _envoiEnCours ? null : _choisirPiece,
                child: Text(
                  _piece?.nom ?? 'Joindre une pièce, facultatif',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _envoiEnCours ? null : _soumettre,
                icon: _envoiEnCours
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
                label: Text(_envoiEnCours ? 'Envoi…' : 'Soumettre ma demande'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Fiche> get _vacationsDAccueil {
    final promotion =
        _promotions.where((p) => p.id == _promotionSouhaitee).firstOrNull;
    if (promotion == null) return const [];
    return _vacations.where((v) {
      final promotions = v.listeTextes('promotionIds');
      return v.texte('anneeAcademiqueId') ==
              promotion.texte('anneeAcademiqueId') &&
          (promotions.isEmpty || promotions.contains(promotion.id));
    }).toList();
  }

  Future<void> _choisirPiece() async {
    final fichier = await Fichiers.choisir();
    if (fichier == null || !mounted) return;
    setState(() {
      _piece = fichier;
      _pieceEnvoyee = false;
    });
  }

  Future<void> _chargerPromotions(String? filiereId) async {
    setState(() {
      _promotions = const [];
      _promotionSouhaitee = null;
      _vacationSouhaitee = null;
      _erreurPromotions = null;
      _chargementPromotions = filiereId != null;
    });
    if (filiereId == null) return;
    try {
      final fiches =
          await context.read<CommunService>().promotionsDeFiliere(filiereId);
      if (!mounted || _cibleSouhaitee != filiereId) return;
      setState(() {
        _promotions = fiches;
        _chargementPromotions = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _chargementPromotions = false;
        _erreurPromotions = e.message;
      });
    }
  }

  List<DropdownMenuItem<String>> get _optionsMenu => _cibles.entries
      .map((e) => DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ))
      .toList();

  static String _capitaliser(String texte) =>
      texte.isEmpty ? texte : texte[0].toUpperCase() + texte.substring(1);

  Future<void> _soumettre() async {
    if (!(_cleFormulaire.currentState?.validate() ?? false)) return;

    final user = context.read<AuthProvider>().user;
    final service = context.read<EtudiantAcademiqueService>();

    setState(() => _envoiEnCours = true);
    try {
      final corps = <String, dynamic>{
        'typeDemande': widget.type,
        'motif': _motif.text.trim(),
        'universiteId': user?.universiteId,
        'etudiantId': _etudiantId,
        'inscriptionId': user?.inscriptionId,
        if (_estFiliere) ...{
          'filiereActuelleId': _cibleActuelle,
          'filiereSouhaiteeId': _cibleSouhaitee,
          'promotionSouhaiteeId': _promotionSouhaitee,
          'vacationSouhaiteeId': _vacationSouhaitee,
        } else ...{
          'vacationActuelleId': _cibleActuelle,
          'vacationSouhaiteeId': _cibleSouhaitee,
        },
      };

      // Deux temps, comme le web : la création rend un BROUILLON, qui ne part
      // en visa qu'une fois soumis. Sans le second appel, la demande reste
      // invisible pour l'administration.
      if (_piece != null) verifierTaille(_piece!);
      final id = _brouillonId ??= (await service.creerDemande(corps)).id;
      if (_piece != null && !_pieceEnvoyee) {
        await service.joindreADemande(id, _piece!);
        _pieceEnvoyee = true;
      }
      await service.soumettreDemande(id);

      if (!mounted) return;
      setState(() {
        _message = 'Demande soumise. Suivez-la dans « Suivi de mes demandes ».';
        _messageSucces = true;
        _motif.clear();
        _cibleSouhaitee = null;
        _promotionSouhaitee = null;
        _vacationSouhaitee = null;
        _promotions = const [];
        _brouillonId = null;
        _piece = null;
      });
      _cleFormulaire.currentState?.reset();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final motif = e is ApiException ? e.message : e.toString();
        _message = _brouillonId == null
            ? motif
            : '$motif La demande est gardée en brouillon dans « Suivi de mes '
                'demandes ».';
        _messageSucces = false;
      });
    } finally {
      if (mounted) setState(() => _envoiEnCours = false);
    }
  }
}

// ─────────────────────────────────────────────────────────────
// Transfert inter-établissements
// ─────────────────────────────────────────────────────────────

/// Suivi des demandes de transfert de l'étudiant.
///
/// Le DÉPÔT vit dans `TransfertDemandeScreen` : la destination est une cascade
/// (établissement → filière → promotion) que la boîte de dialogue déclarative
/// ne sait pas enchaîner.
///
/// Trois défauts corrigés ici le 28/08/2026, dont aucun ne se voyait :
///
/// 1. La LISTE tapait `GET /api/transfert/demandes`, réservée aux rôles
///    d'instruction : l'étudiant recevait un 403 et lisait « aucune demande »
///    quoi qu'il ait déposé. Son dossier vit sous `/mon-dossier`.
/// 2. Les statuts affichés étaient ceux des demandes académiques, qui ne
///    connaissent aucun des états du circuit de transfert : chaque pastille
///    retombait sur le nom interne, et « BOUCHE » s'affichait tel quel.
/// 3. Une demande créée restait un BROUILLON que personne n'instruit : rien
///    ne permettait de la SOUMETTRE.
class TransfertScreen extends StatelessWidget {
  const TransfertScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<EtudiantAcademiqueService>();

    return EcranRessource(
      titre: 'Transfert',
      sousTitre: 'Changer de filière ou d\'établissement',
      libelleCreation: 'Demander un transfert',
      messageVide: 'Aucune demande de transfert.',
      charger: service.mesTransferts,
      description: DescriptionFiche(
        icone: Icons.swap_horiz_rounded,
        titre: titreTransfert,
        // `TransfertDemandeDTO` nomme ce champ `numeroDemande`. On lisait
        // `numeroTransfert`, qui n'existe nulle part : la référence du dossier
        // — la seule chose que le secrétariat demande au guichet — n'a jamais
        // été affichée.
        sousTitre: (f) => f.texteOuNul('numeroDemande'),
        statut: (f) => statutTransfert(f.texte('statut')),
        details: (f) => [
          LigneDetail(
            libelle: 'Type',
            valeur: libelleTypeTransfert(f.texte('typeTransfert')),
          ),
          // Troisième niveau de la cascade : le titre porte les deux premiers,
          // la promotion d'accueil n'avait nulle part où s'afficher alors
          // qu'elle est exigée au dépôt.
          if (f.texte('promotionDestinationLibelle').isNotEmpty)
            LigneDetail(
              libelle: 'Promotion d\'accueil',
              valeur: f.texte('promotionDestinationLibelle'),
            ),
          LigneDetail(
            libelle: 'Introduite le',
            valeur: formatDate(
              f.texteOuNul('creeLe', alias: const ['dateDemande']),
            ),
          ),
          if (f.texte('motif').isNotEmpty)
            LigneDetail(libelle: 'Motif', valeur: f.texte('motif')),
        ],
      ),
      actions: [
        ActionFiche(
          libelle: 'Soumettre',
          visiblePour: _estBrouillon,
          executer: (ctx, f) => service.soumettreTransfert(f.id),
        ),
        ActionFiche(
          libelle: 'Supprimer',
          destructif: true,
          // Une demande soumise ne se retire plus : le serveur la refuse
          // (« Seule une demande en brouillon peut être supprimée ») et
          // n'expliquerait rien de plus qu'un « Requête invalide ».
          visiblePour: _estBrouillon,
          executer: (ctx, f) async {
            final confirme = await confirmer(
              ctx,
              titre: 'Supprimer le brouillon',
              texte: 'Cette demande de transfert sera définitivement retirée.',
              action: 'Supprimer',
            );
            if (confirme) await service.supprimerTransfert(f.id);
          },
        ),
      ],
      // La saisie est confiée à un ÉCRAN, pas à la boîte de dialogue
      // générique : la destination est une cascade — établissement, puis
      // filière, puis promotion —, et le formulaire déclaratif résout ses
      // options une fois pour toutes avant l'ouverture. Voir
      // `TransfertDemandeScreen` pour ce que l'ESU exige de ces trois niveaux.
      onNouveau: (ctx) => Navigator.of(ctx).push<String>(
        MaterialPageRoute(builder: (_) => const TransfertDemandeScreen()),
      ),
    );
  }

  static bool _estBrouillon(Fiche f) =>
      f.texte('statut').toUpperCase() == 'BOUCHE';

}

// ─────────────────────────────────────────────────────────────
// Attestations
// ─────────────────────────────────────────────────────────────

class AttestationsScreen extends StatelessWidget {
  const AttestationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<EtudiantAcademiqueService>();
    final user = context.read<AuthProvider>().user;
    final inscriptionId = user?.inscriptionId ?? '';

    return EcranRessource(
      titre: 'Attestations',
      sousTitre: 'Demander et récupérer mes attestations',
      libelleCreation: 'Demander une attestation',
      messageVide: 'Aucune attestation demandée.',
      entete: (contexte) => CartePortail(
        child: LigneListe(
          titre: 'Documents délivrés',
          detail: 'Générés et signés par l\'établissement',
          droite: 'Ouvrir',
          onTap: () => PortailScope.maybeOf(contexte)
              ?.ouvrir('/etudiant/documents-officiels'),
        ),
      ),
      charger: () => service.attestations(inscriptionId),
      description: DescriptionFiche(
        icone: Icons.note_alt_rounded,
        titre: (f) => _libelleType(f.texte('type')),
        sousTitre: (f) => f.texteOuNul('numeroAttestation'),
        statut: (f) => statutDemande(f.texte('statut')),
        details: (f) => [
          LigneDetail(
            libelle: 'Demandée le',
            valeur: formatDate(f.texteOuNul('dateDemande')),
          ),
          if (f.texteOuNul('dateEmission') != null)
            LigneDetail(
              libelle: 'Émise le',
              valeur: formatDate(f.texteOuNul('dateEmission')),
            ),
          if (f.texte('motif').isNotEmpty)
            LigneDetail(libelle: 'Motif', valeur: f.texte('motif')),
        ],
      ),
      actions: [
        ActionFiche(
          libelle: 'Télécharger',
          // Le PDF n'existe qu'une fois l'attestation émise : proposer le
          // téléchargement d'une demande en attente ne rend qu'un 404.
          visiblePour: (f) => f.texteOuNul('dateEmission') != null ||
              f.texte('statut').toUpperCase().startsWith('VALID'),
          executer: (contexte, fiche) async {
            final octets = await service.attestationPdf(fiche.id);
            await Fichiers.enregistrerEtOuvrir(
              octets,
              'attestation-${fiche.texte('numeroAttestation', defaut: fiche.id)}.pdf',
            );
          },
        ),
      ],
      champsCreation: const [
        ChampFormulaire(
          cle: 'type',
          libelle: 'Type d\'attestation',
          type: TypeChamp.liste,
          obligatoire: true,
          valeurInitiale: 'INSCRIPTION',
          options: {
            'INSCRIPTION': 'Attestation d\'inscription',
            'FREQUENTATION': 'Attestation de fréquentation',
            'REUSSITE': 'Attestation de réussite',
            'AUTRE': 'Autre',
          },
        ),
        ChampFormulaire(
          cle: 'motif',
          libelle: 'Motif de la demande',
          type: TypeChamp.multiligne,
          obligatoire: true,
          indice: 'À quoi cette attestation va-t-elle servir ?',
        ),
      ],
      onCreer: (valeurs) => service.demanderAttestation({
        ...valeurs,
        'inscriptionId': inscriptionId,
      }),
    );
  }

  static String _libelleType(String code) => switch (code) {
        'INSCRIPTION' => 'Attestation d\'inscription',
        'FREQUENTATION' => 'Attestation de fréquentation',
        // Les anciennes demandes portent encore le code DIPLOME.
        'REUSSITE' || 'DIPLOME' => 'Attestation de réussite',
        '' => 'Attestation',
        _ => code.replaceAll('_', ' '),
      };
}

// ─────────────────────────────────────────────────────────────
// Équivalences de diplômes
// ─────────────────────────────────────────────────────────────

class EquivalencesScreen extends StatelessWidget {
  const EquivalencesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<EtudiantAcademiqueService>();
    final user = context.read<AuthProvider>().user;
    final utilisateurId = user?.id ?? '';

    return EcranRessource(
      titre: 'Équivalences de diplômes',
      sousTitre: 'Faire reconnaître un diplôme obtenu ailleurs',
      libelleCreation: 'Demander une équivalence',
      messageVide: 'Aucune demande d\'équivalence.',
      charger: () => service.equivalences(utilisateurId),
      description: DescriptionFiche(
        icone: Icons.workspace_premium_rounded,
        titre: (f) => f.texte('diplomeObtenu', defaut: 'Diplôme'),
        sousTitre: (f) => f.texteOuNul('etablissementOrigine'),
        statut: (f) => statutDemande(f.texte('statut')),
        details: (f) => [
          LigneDetail(
            libelle: 'Niveau demandé',
            valeur: f.texte('niveauDemande'),
          ),
          if (f.texte('niveauAccorde').isNotEmpty)
            LigneDetail(
              libelle: 'Niveau accordé',
              valeur: f.texte('niveauAccorde'),
            ),
          LigneDetail(
            libelle: 'Déposée le',
            valeur: formatDate(f.texteOuNul('dateSoumission')),
          ),
          if (f.texte('decisionMotif').isNotEmpty)
            LigneDetail(libelle: 'Motif de décision', valeur: f.texte('decisionMotif')),
        ],
      ),
      // `utilisateurId` n'est plus transmis : le serveur le comparait au
      // proprietaire de la demande alors qu'il venait, lui aussi, de
      // l'appelant. L'acteur est lu dans le jeton.
      onSupprimer: (fiche) => service.annulerEquivalence(fiche.id),
      champsCreation: [
        const ChampFormulaire(
          cle: 'diplomeObtenu',
          libelle: 'Diplôme obtenu',
          obligatoire: true,
        ),
        const ChampFormulaire(
          cle: 'etablissementOrigine',
          libelle: 'Établissement d\'origine',
          obligatoire: true,
        ),
        const ChampFormulaire(
          cle: 'paysOrigine',
          libelle: 'Pays d\'origine',
          obligatoire: true,
        ),
        ChampFormulaire(
          cle: 'anneeObtention',
          libelle: 'Année d\'obtention',
          type: TypeChamp.nombre,
          minimum: 1950,
          maximum: DateTime.now().year,
        ),
        const ChampFormulaire(cle: 'domaineEtude', libelle: 'Domaine d\'étude'),
        const ChampFormulaire(
          cle: 'niveauDemande',
          libelle: 'Niveau demandé',
          type: TypeChamp.liste,
          obligatoire: true,
          options: {
            'L1': 'Licence 1',
            'L2': 'Licence 2',
            'L3': 'Licence 3',
            'M1': 'Master 1',
            'M2': 'Master 2',
          },
        ),
        const ChampFormulaire(
          cle: 'diplome',
          libelle: 'Diplôme scanné',
          type: TypeChamp.fichier,
          obligatoire: true,
          indice: 'Copie scannée du diplôme (PDF ou image)',
          extensions: ['pdf', 'jpg', 'jpeg', 'png'],
        ),
      ],
      onCreer: (valeurs) => service.demanderEquivalence({
        ...valeurs,
        'userId': utilisateurId,
        'universiteId': user?.universiteId,
      }),
    );
  }
}
