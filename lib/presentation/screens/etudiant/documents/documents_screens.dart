import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fichiers.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../../data/services/fichiers_prives.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/formulaire_dynamique.dart';
import '../../../widgets/portail_widgets.dart';
import '../../commun/ecran_ressource.dart';

/// Documents de l'étudiant : pièces personnelles téléversées, documents
/// officiels générés par l'établissement, et carte d'étudiant.

// ─────────────────────────────────────────────────────────────
// Mes documents (pièces téléversées)
// ─────────────────────────────────────────────────────────────

class MesDocumentsScreen extends StatefulWidget {
  const MesDocumentsScreen({super.key});

  @override
  State<MesDocumentsScreen> createState() => _MesDocumentsScreenState();
}

class _MesDocumentsScreenState extends State<MesDocumentsScreen> {
  static const _tailleMax = 5 * 1024 * 1024;

  /// Pièces exigées par l'établissement, dans son vocabulaire : l'écran n'en
  /// écrit aucune lui-même.
  List<Fiche> _exigees = const [];
  String? _erreurExigences;

  /// Change après un envoi fait depuis l'en-tête, pour relire la liste.
  int _version = 0;

  Future<List<Fiche>> _charger(
    EtudiantAcademiqueService service,
    String inscriptionId,
  ) async {
    var exigees = const <Fiche>[];
    String? erreur;
    try {
      exigees = await service.piecesExigees();
    } on ApiException catch (e) {
      erreur = e.message;
    }
    final deposees = await service.documentsPersonnels(inscriptionId);
    if (mounted) {
      setState(() {
        _exigees = exigees;
        _erreurExigences = erreur;
      });
    }
    return deposees;
  }

  Future<bool> _envoyer(String type) async {
    final service = context.read<EtudiantAcademiqueService>();
    final inscriptionId =
        context.read<AuthProvider>().user?.inscriptionId ?? '';
    final fichier =
        await Fichiers.choisir(extensions: const ['pdf', 'jpg', 'jpeg', 'png']);
    if (fichier == null) return false;
    if (fichier.taille > _tailleMax) {
      throw ArgumentError('Fichier trop lourd (${fichier.tailleLisible}). '
          'Maximum accepté : 5 Mo.');
    }
    await service.televerserDocument(
      inscriptionId: inscriptionId,
      type: type,
      cheminFichier: fichier.chemin,
      nomFichier: fichier.nom,
    );
    return true;
  }

  Future<void> _fournir(String type) async {
    final messager = ScaffoldMessenger.of(context);
    try {
      if (!await _envoyer(type) || !mounted) return;
      setState(() => _version++);
      messager.showSnackBar(const SnackBar(content: Text('Pièce envoyée.')));
    } catch (e) {
      messager.showSnackBar(SnackBar(
        content: Text(switch (e) {
          ApiException() => e.message,
          ArgumentError() => '${e.message}',
          _ => 'La pièce n\'a pas pu être envoyée.',
        }),
        backgroundColor: AppTheme.error,
      ));
    }
  }

  Future<void> _nouvelle(BuildContext contexte) async {
    final choix = await DialogueFormulaire.ouvrir(
      contexte,
      titre: 'Envoyer une pièce',
      libelleValidation: 'Choisir le fichier',
      champs: [
        ChampFormulaire(
          cle: 'type',
          libelle: 'Nature de la pièce',
          type: TypeChamp.liste,
          obligatoire: true,
          options: {
            for (final f in _exigees)
              if (f.texte('typeEtudiant').isNotEmpty)
                f.texte('typeEtudiant'): f.texte('libelle'),
            'AUTRE': 'Autre document',
          },
        ),
      ],
    );
    if (choix != null && mounted) await _envoyer(choix['type'].toString());
  }

  @override
  Widget build(BuildContext context) {
    final service = context.read<EtudiantAcademiqueService>();
    final inscriptionId =
        context.read<AuthProvider>().user?.inscriptionId ?? '';

    return EcranRessource(
      key: ValueKey(_version),
      titre: 'Pièces déposées',
      sousTitre: 'PDF, JPG ou PNG, 5 Mo au plus',
      libelleCreation: 'Envoyer une pièce',
      messageVide: 'Aucune pièce envoyée depuis votre compte.',
      charger: () => _charger(service, inscriptionId),
      onNouveau: _nouvelle,
      entete: (_) => _entete(service),
      description: DescriptionFiche(
        icone: Icons.folder_rounded,
        titre: (f) => f.texte(
          'nomFichier',
          alias: const ['nom', 'libelle'],
          defaut: 'Document',
        ),
        sousTitre: (f) => _libelleType(f.texte('type')),
        statut: (f) {
          final code = f.texte('statut', alias: const ['statutValidation']);
          return code.isEmpty ? null : _statut(code);
        },
        details: (f) => [
          LigneDetail(
            libelle: 'Envoyée le',
            valeur: formatDate(
              f.texteOuNul('dateDepot', alias: const ['creeLe', 'dateUpload']),
            ),
          ),
        ],
      ),
      onSupprimer: (fiche) => service.supprimerDocument(fiche.id),
      actions: [
        // Le chemin de stockage n'ouvre rien tel quel : la pièce s'obtient par
        // `/api/fichiers`, avec le jeton.
        ActionFiche(
          libelle: 'Ouvrir',
          visiblePour: (f) => f.texte('url', alias: const ['lien']).isNotEmpty,
          executer: (contexte, fiche) async {
            await service.ouvrirRessource(
              fiche.texte('url', alias: const ['lien']),
              nomPropose: fiche.texte('nomFichier', alias: const ['nom']),
            );
          },
        ),
      ],
    );
  }

  Widget _entete(EtudiantAcademiqueService service) {
    if (_erreurExigences != null) {
      return Avertissement(
        texte: 'Pièces exigées non chargées : $_erreurExigences',
      );
    }
    if (_exigees.isEmpty) return const SizedBox.shrink();
    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EnteteSection(titre: 'Pièces demandées'),
          for (final f in _exigees)
            LigneListe(
              titre: f.texte('libelle'),
              detail: f.texteOuNul('urlDossier') != null
                  ? 'Fournie avec votre dossier d\'admission'
                  : f.booleen('fournie')
                      ? 'Fournie'
                      : f.booleen('obligatoire')
                          ? 'Obligatoire, à fournir'
                          : 'Facultative',
              action: f.texteOuNul('urlDossier') != null
                  ? TextButton(
                      onPressed: () => service.ouvrirRessource(
                        f.texte('urlDossier'),
                        nomPropose: f.texte('libelle'),
                      ),
                      child: const Text('Voir'),
                    )
                  : f.booleen('fournie') || f.texte('typeEtudiant').isEmpty
                      ? null
                      : TextButton(
                          onPressed: () => _fournir(f.texte('typeEtudiant')),
                          child: const Text('Envoyer'),
                        ),
            ),
        ],
      ),
    );
  }

  String _libelleType(String code) {
    for (final f in _exigees) {
      if (f.texte('typeEtudiant') == code && f.texte('libelle').isNotEmpty) {
        return f.texte('libelle');
      }
    }
    if (code == 'AUTRE') return 'Autre document';
    final mots = code.toLowerCase().replaceAll('_', ' ');
    return mots.isEmpty ? '' : '${mots[0].toUpperCase()}${mots.substring(1)}';
  }

  static (String, Color) _statut(String code) => switch (code.toUpperCase()) {
        'VALIDE' || 'VALIDEE' || 'ACCEPTE' => ('Validée', AppTheme.statutVert),
        'REJETE' || 'REFUSE' => ('Rejetée', AppTheme.statutRouge),
        _ => ('En attente', AppTheme.statutOrange),
      };
}

// ─────────────────────────────────────────────────────────────
// Documents officiels
// ─────────────────────────────────────────────────────────────

/// Documents que l'établissement génère à la demande (certificat de
/// scolarité, relevé officiel…).
/// Documents officiels : le CATALOGUE de l'établissement, ligne par ligne.
///
/// ── Ce que cet écran lisait, et ce que le serveur envoie ────────────────
///
/// `DocumentsOfficielsService.mapperDocument` rend `type`, `label`,
/// `description`, `typeSource`, `fraisCodeRequis`, `statut`, `canDownload`,
/// `canRequest`, `motif`, et — pour un document déjà émis — `documentId` et
/// `dateGeneration`. L'écran lisait `libelle`, `numero` et `dateEmission` :
/// trois clés qui n'existent dans aucune réponse. Le titre retombait donc sur
/// le CODE brut (« CERTIFICAT_SCOLARITE »), le sous-titre et la date restaient
/// vides en permanence.
///
/// Il ignorait surtout `statut` et `canDownload` : « Télécharger » était
/// proposé sur toutes les lignes, y compris celles en attente de paiement ou
/// de traitement — un bouton qui ne pouvait que retourner une erreur.
///
/// ── Pourquoi le formulaire « Demander » disparaît ───────────────────────
///
/// Il proposait quatre types écrits en dur. Or le catalogue est un
/// PARAMÉTRAGE d'établissement (`DocumentOfficielConfig`) : demander un code
/// absent de ce paramétrage renvoie « Document officiel introuvable ». La
/// demande se fait donc sur la ligne du document voulu, comme sur le web —
/// c'est la seule liste qui soit sûrement la bonne.
class DocumentsOfficielsScreen extends StatelessWidget {
  const DocumentsOfficielsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.read<EtudiantAcademiqueService>();
    final inscriptionId =
        context.read<AuthProvider>().user?.inscriptionId ?? '';

    return EcranRessource(
      titre: 'Documents délivrés',
      sousTitre: 'Générés et signés par l\'établissement',
      messageVide: 'Aucun document officiel n\'est configuré pour votre '
          'établissement.',
      charger: () => service.documentsOfficiels(inscriptionId),
      description: DescriptionFiche(
        icone: Icons.verified_rounded,
        titre: (f) => f.texte('label', alias: const ['libelle'], defaut: 'Document'),
        sousTitre: (f) => f.texteOuNul('description'),
        statut: (f) => _statutDocument(f.texte('statut')),
        details: (f) => [
          if (f.texteOuNul('dateGeneration') != null)
            LigneDetail(
              libelle: 'Généré le',
              valeur: formatDate(f.texteOuNul('dateGeneration')),
            ),
          if (f.texte('fraisCodeRequis').isNotEmpty)
            LigneDetail(
              libelle: 'Frais lié',
              valeur: f.texte('fraisCodeRequis'),
            ),
          // Le motif dit POURQUOI le document n'est pas disponible : paiement
          // attendu, demande en cours, demande rejetée. Sans lui, un écran qui
          // n'offre aucun bouton n'explique rien.
          if (f.texte('motif').isNotEmpty)
            LigneDetail(libelle: 'À savoir', valeur: f.texte('motif')),
        ],
      ),
      actions: [
        ActionFiche(
          libelle: 'Télécharger',
          visiblePour: _peutTelecharger,
          executer: (contexte, fiche) async {
            final type = fiche.texte('type');
            final octets = await service.genererDocument(inscriptionId, type);
            await Fichiers.enregistrerEtOuvrir(
              octets,
              '${type.toLowerCase()}.pdf',
            );
          },
        ),
        ActionFiche(
          libelle: 'Demander',
          visiblePour: (f) => f.donnees['canRequest'] == true,
          executer: (contexte, fiche) =>
              service.demanderDocument(inscriptionId, fiche.texte('type')),
        ),
      ],
    );
  }

  /// `canDownload` fait foi ; `statut` reste en second recours pour une
  /// réponse plus ancienne qui ne porterait pas le drapeau.
  static bool _peutTelecharger(Fiche f) =>
      f.donnees['canDownload'] == true || f.texte('statut') == 'DISPONIBLE';

  static (String, Color)? _statutDocument(String code) => switch (code) {
        'DISPONIBLE' => ('Disponible', AppTheme.statutVert),
        'DEMANDE_EN_COURS' => ('Demande en cours', AppTheme.statutOrange),
        'PAIEMENT_REQUIS' => ('Paiement requis', AppTheme.statutRouge),
        // Document réservé aux étudiants à jour de leurs frais (réglable par
        // document côté administration) : il n'est pas payant, il est retenu.
        'FRAIS_IMPAYES' => ('Frais à régler', AppTheme.statutRouge),
        'A_DEMANDER' => ('À demander', AppTheme.statutBleu),
        _ => null,
      };
}

// ─────────────────────────────────────────────────────────────
// Carte d'étudiant
// ─────────────────────────────────────────────────────────────

class CarteEtudiantScreen extends StatefulWidget {
  const CarteEtudiantScreen({super.key});

  @override
  State<CarteEtudiantScreen> createState() => _CarteEtudiantScreenState();
}

class _CarteEtudiantScreenState extends State<CarteEtudiantScreen> {
  Fiche? _carte;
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
        _erreur = 'Aucune inscription active : carte indisponible.';
      });
      return;
    }

    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final carte = await context
          .read<EtudiantAcademiqueService>()
          .carteEtudiant(inscriptionId);
      if (!mounted) return;
      setState(() {
        _carte = carte;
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
    final carte = _carte;

    return PagePortail(
      titre: 'Ma carte d\'étudiant',
      onRafraichir: _charger,
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: carte == null || carte.donnees.isEmpty,
        onReessayer: _charger,
        messageVide: 'Votre carte n\'a pas encore été émise.',
        iconeVide: Icons.badge_rounded,
        enfant: ListView(
          padding: Responsive.margePage(context),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _VisuelCarte(carte: carte ?? const Fiche({})),
            const SizedBox(height: 20),
            CartePortail(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const EnteteSection(
                    titre: 'Informations',
                  ),
                  LigneDetail(
                    libelle: 'Numéro de carte',
                    valeur: carte?.texte('numeroCarte', alias: const ['numero']) ?? '',
                  ),
                  LigneDetail(
                    libelle: 'Matricule',
                    valeur: carte?.texte('matricule') ?? '',
                  ),
                  LigneDetail(
                    libelle: 'Émise le',
                    valeur: formatDate(carte?.texteOuNul('dateEmission')),
                  ),
                  LigneDetail(
                    libelle: 'Valable jusqu\'au',
                    valeur: formatDate(carte?.texteOuNul('dateExpiration')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Recto de la carte, aux couleurs de l'établissement.
class _VisuelCarte extends StatelessWidget {
  final Fiche carte;

  const _VisuelCarte({required this.carte});

  @override
  Widget build(BuildContext context) {
    final nom = carte.texte(
      'nomComplet',
      alias: const ['nom', 'etudiantNom'],
      defaut: context.read<AuthProvider>().user?.nomComplet ?? 'Étudiant',
    );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.primary,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.school_rounded, color: Colors.white, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  carte.texte('universiteNom', defaut: 'GENUC'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            nom,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              carte.texte('filiere'),
              carte.texte('promotion'),
            ].where((v) => v.isNotEmpty).join(', '),
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _ChampCarte(
                libelle: 'Matricule',
                valeur: carte.texte('matricule', defaut: '–'),
              ),
              const SizedBox(width: 24),
              _ChampCarte(
                libelle: 'Année',
                // « — » et non une année déduite de l'horloge : une carte
                // d'étudiant est une PIÈCE. Y imprimer une année que le
                // serveur n'a pas donnée, c'est la faire mentir — et le
                // porteur n'a aucun moyen de s'en apercevoir.
                valeur: carte.texte('anneeAcademique', defaut: '–'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChampCarte extends StatelessWidget {
  final String libelle;
  final String valeur;

  const _ChampCarte({required this.libelle, required this.valeur});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          libelle.toUpperCase(),
          style: const TextStyle(
            color: Colors.white60,
            fontSize: 14,
            letterSpacing: 1,
          ),
        ),
        Text(
          valeur,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
