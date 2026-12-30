import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/errors/api_exception.dart';
import '../../core/utils/sons_notifications.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/responsive.dart';
import '../../data/services/appel_api.dart';
import '../../data/services/commun_service.dart';
import '../../data/services/etudiant_academique_service.dart';
import '../../data/services/professeur_pedagogie_service.dart';
import '../../domain/entities/user.dart';
import '../config/destinations.dart';
import '../providers/auth_provider.dart';
import '../providers/notification_provider.dart';
import '../providers/student_provider.dart';
import '../providers/theme_provider.dart';
import '../screens/etudiant/notifications/notifications_screen.dart';
import '../widgets/genuc_scaffold.dart';
import '../widgets/portail_widgets.dart';

/// Habillage du portail, exposé aux écrans qu'il contient.
///
/// Les écrans sont des pages autonomes (`PagePortail`) : ils portent leur
/// propre barre de titre. Plutôt que de les envelopper dans un second
/// `Scaffold` — deux barres empilées, deux zones de défilement —, le shell
/// leur passe par ici ce qui relève de la navigation : le tiroir, les onglets
/// du module courant, la barre basse et les actions globales. Une page ouverte
/// par `Navigator.push` (fiche d'un cours, détail d'un paiement) n'est pas
/// descendante du shell : elle ne trouve pas ce scope et s'affiche donc avec
/// une simple flèche de retour, ce qui est le comportement attendu.
class PortailScope extends InheritedWidget {
  final Widget tiroir;
  final Widget? barreBasse;



  /// Bandeau « vous agissez par délégation pour X », ou `null`.
  ///
  /// Il est PERMANENT, sur toutes les pages du portail. Sans lui, la
  /// délégation serait pire que le prêt de mot de passe qu'elle remplace : le
  /// délégué croirait ces cours siens, et n'aurait aucun moyen de savoir que
  /// ce qu'il voit appartient à un collègue.
  final Widget? bandeauDelegation;

  final List<Widget> actionsGlobales;

  /// Ouvre une destination par son chemin web.
  final void Function(String chemin) ouvrir;

  /// Revient à l'écran précédent ; `null` quand il n'y en a pas.
  final VoidCallback? reculer;

  final String cheminCourant;

  /// Utilisateur de la session, pour les destinations qui en ont besoin.
  final User user;

  const PortailScope({
    super.key,
    required this.tiroir,
    required this.barreBasse,
    required this.bandeauDelegation,
    required this.actionsGlobales,
    required this.ouvrir,
    required this.reculer,
    required this.cheminCourant,
    required this.user,
    required super.child,
  });

  static PortailScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PortailScope>();

  /// Utilisateur porté par le shell, ou `null` hors portail.
  ///
  /// Les destinations le lisent ici plutôt que dans `AuthProvider` : le
  /// tableau de bord enseignant y faisait un `user!` qui transformait toute
  /// session non encore restaurée en écran rouge.
  static User? utilisateur(BuildContext context) => maybeOf(context)?.user;

  /// Ouvre une destination depuis n'importe où sous le shell.
  ///
  /// Depuis une page poussée par-dessus (hors scope), retombe sur une
  /// fermeture de la pile : l'utilisateur revient au portail, qui reste sur sa
  /// destination courante. Mieux que de ne rien faire du tout.
  static void naviguer(BuildContext context, String chemin) {
    final scope = maybeOf(context);
    if (scope != null) {
      scope.ouvrir(chemin);
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  bool updateShouldNotify(PortailScope ancien) =>
      ancien.cheminCourant != cheminCourant ||
      ancien.bandeauDelegation != bandeauDelegation ||
      ancien.barreBasse != barreBasse;
}

/// Portail complet : menu, historique interne et écran courant.
///
/// Remplace l'ancien `HomeScreen`, qui n'affichait que le tableau de bord et
/// aiguillait le menu par comparaison de libellés — la moitié des entrées
/// tombant sur « écran à venir » alors que les écrans existaient.
class PortailShell extends StatefulWidget {
  final User user;

  /// Destination ouverte d'emblée : la page d'une notification touchée.
  final String? depart;

  const PortailShell({super.key, required this.user, this.depart});

  @override
  State<PortailShell> createState() => _PortailShellState();
}

class _PortailShellState extends State<PortailShell> {
  late final String _role = widget.user.role?.toUpperCase() ?? '';

  /// Historique interne au portail : le bouton retour du système y recule
  /// avant de quitter l'application, comme le fait le navigateur sur le web.
  late List<String> _pile = {
    MenuPortail.accueil(_role),
    ?widget.depart,
  }.toList();

  /// Modules ouverts par l'établissement. Vide = tout est actif.
  Map<String, bool> _modules = const {};

  /// Projet tutoré, mémoire ou thèse selon le niveau ; vide si l'année de
  /// l'étudiant n'en comporte pas, `null` tant que le serveur n'a pas répondu.
  String? _travail;

  /// Délégations EN VIGUEUR dont je suis le délégué. Alimente le bandeau
  /// permanent : le délégué doit savoir, sur chaque page, en quel nom il agit.
  List<Fiche> _delegationsRecues = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _chargerEssentiels();
      _chargerModules();
      _chargerNiveau();
      _chargerDelegations();
    });
  }

  Future<void> _chargerEssentiels() async {
    final inscriptionId = widget.user.inscriptionId;
    final futures = <Future<void>>[
      context.read<NotificationProvider>().loadNotifications(),
    ];
    if (inscriptionId != null && inscriptionId.isNotEmpty) {
      futures.add(context.read<StudentProvider>().loadEssentiels(inscriptionId));
    }
    await Future.wait(futures);
  }

  Future<void> _chargerNiveau() async {
    final inscriptionId = widget.user.inscriptionId ?? '';
    if (_role != 'ETUDIANT' || inscriptionId.isEmpty) return;
    try {
      final niveau =
          await context.read<EtudiantAcademiqueService>().niveau(inscriptionId);
      if (mounted) setState(() => _travail = niveau.texte('travail'));
    } on ApiException {
      // L'entrée garde son libellé général ; l'écran dira ce qu'il en est.
    }
  }

  /// Le menu du web est filtré par `universite.modulesActifs`. Sans ce
  /// chargement, le mobile proposerait la bibliothèque ou les stages à des
  /// établissements qui les ont fermés — et chaque clic finirait en 403.
  Future<void> _chargerModules() async {
    final universiteId = widget.user.universiteId;
    if (universiteId == null || universiteId.isEmpty) return;
    if (_role != 'ETUDIANT' && _role != 'PROFESSEUR') return;

    try {
      final modules =
          await context.read<CommunService>().modulesActifs(universiteId);
      if (!mounted) return;
      setState(() => _modules = modules);
    } catch (_) {
      // Échec = on n'ampute rien : un menu complet vaut mieux qu'un menu vide.
    }
  }

  /// `/api/delegations/pour-moi` est ouvert à tout compte authentifié : un
  /// compte doit toujours pouvoir savoir en quel nom il agit. L'appel est donc
  /// fait pour tous les rôles, et son échec ne coûte rien — sans bandeau,
  /// l'écran reste exactement ce qu'il était.
  Future<void> _chargerDelegations() async {
    try {
      final recues =
          await context.read<ProfesseurPedagogieService>().delegationsPourMoi();
      if (!mounted) return;
      setState(() => _delegationsRecues =
          recues.where((d) => d.booleen('enVigueur')).toList());
    } catch (_) {
      // Rien : pas de bandeau plutôt qu'un message d'erreur sur toutes les
      // pages du portail.
    }
  }

  List<EntreeMenu> get _entrees =>
      MenuPortail.filtrer(MenuPortail.pourRole(_role), _modules);

  String get _cheminCourant => _pile.last;

  void _ouvrir(String chemin) {
    if (chemin == _cheminCourant) return;
    setState(() {
      // Revenir sur une destination déjà visitée n'empile pas un doublon :
      // l'aller-retour tableau de bord → cours → tableau de bord laisserait
      // sinon une pile qui grossit sans fin.
      _pile.remove(chemin);
      _pile = [..._pile, chemin];
    });
  }

  void _reculer() {
    if (_pile.length <= 1) return;
    setState(() => _pile = _pile.sublist(0, _pile.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final destination = MenuPortail.destination(_cheminCourant);

    return PopScope(
      canPop: _pile.length <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _reculer();
      },
      child: PortailScope(
        cheminCourant: _cheminCourant,
        tiroir: _Tiroir(
          user: widget.user,
          entrees: _entrees,
          cheminCourant: _cheminCourant,
          travail: _travail,
          onOuvrir: _ouvrir,
        ),
        barreBasse: _barreBasse(),
        bandeauDelegation: _delegationsRecues.isEmpty
            ? null
            : BandeauDelegation(delegations: _delegationsRecues),
        actionsGlobales: _actionsGlobales(),
        ouvrir: _ouvrir,
        reculer: _pile.length > 1 ? _reculer : null,
        user: widget.user,
        // `Builder` : l'écran doit être construit **sous** le scope, sinon il
        // n'y trouve ni le tiroir ni l'utilisateur (le contexte du shell est
        // au-dessus de l'InheritedWidget qu'il vient de poser).
        child: KeyedSubtree(
          key: ValueKey(_cheminCourant),
          child: Builder(
            builder: (context) =>
                destination?.construire(context) ??
                _EcranInconnu(chemin: _cheminCourant, onAccueil: _reculer),
          ),
        ),
      ),
    );
  }

  Widget? _barreBasse() {
    final destinations = MenuPortail.barreBasse(_role);
    if (destinations.isEmpty) return null;

    // Une destination fermée par l'établissement disparaît de la barre : elle
    // y occuperait une place de choix pour n'ouvrir qu'un refus.
    final visibles = destinations
        .where((d) => MenuPortail.destinationActive(d.$1.chemin, _modules))
        .toList();
    if (visibles.isEmpty) return null;

    return _BarreBasse(
      destinations: visibles,
      cheminCourant: _cheminCourant,
      onOuvrir: _ouvrir,
    );
  }

  List<Widget> _actionsGlobales() {
    final estSombre = Theme.of(context).brightness == Brightness.dark;
    final messagerie = switch (_role) {
      'ETUDIANT' => '/etudiant/messagerie',
      'PROFESSEUR' => '/professeur/messagerie',
      _ => null,
    };
    return [
      if (messagerie != null)
        _BoutonCompteur(
          icone: Icons.mail_outline_rounded,
          libelle: 'Messagerie',
          compte: context.select<StudentProvider, int>(
              (p) => p.dashboard?.stats.messagesNonLus ?? 0),
          onPressed: () => _ouvrir(messagerie),
        ),
      Builder(
        builder: (context) => _BoutonCompteur(
          icone: Icons.notifications_none_rounded,
          libelle: 'Notifications',
          compte:
              context.select<NotificationProvider, int>((p) => p.unreadCount),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => NotificationsScreen(ouvrir: _ouvrir)),
          ),
        ),
      ),
      PopupMenuButton<Object>(
        tooltip: 'Thème, sons et déconnexion',
        onSelected: (choix) => switch (choix) {
          SonGenuc() =>
            SonsNotifications.regler(choix, !SonsNotifications.actifs[choix]!.value),
          ThemeMode() => context.read<ThemeProvider>().setThemeMode(choix),
          _ => _confirmerDeconnexion(),
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: estSombre ? ThemeMode.light : ThemeMode.dark,
            child: Text(estSombre ? 'Thème clair' : 'Thème sombre'),
          ),
          for (final s in SonGenuc.values)
            CheckedPopupMenuItem(
              value: s,
              checked: SonsNotifications.actifs[s]!.value,
              child: Text('Son : ${s.libelle.toLowerCase()}'),
            ),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'quitter', child: Text('Déconnexion')),
        ],
      ),
    ];
  }

  Future<void> _confirmerDeconnexion() async {
    final confirme = await confirmer(
      context,
      titre: 'Déconnexion',
      texte: 'Voulez-vous vous déconnecter ?',
      action: 'Déconnexion',
    );
    if (!confirme || !mounted) return;
    // `_RacineAuthentifiee` ramène seule vers l'écran de connexion.
    await context.read<AuthProvider>().logout();
  }
}

// ─────────────────────────────────────────────────────────────
// Tiroir de navigation
// ─────────────────────────────────────────────────────────────

/// Menu du portail : texte seul, titres ambre, entrée courante en blanc. Fond
/// marine opaque dans les deux thèmes, comme le menu du web.
class _Tiroir extends StatelessWidget {
  final User user;
  final List<EntreeMenu> entrees;
  final String cheminCourant;
  final String? travail;
  final void Function(String) onOuvrir;

  const _Tiroir({
    required this.user,
    required this.entrees,
    required this.cheminCourant,
    required this.travail,
    required this.onOuvrir,
  });

  String? _libelle(Destination d) {
    if (d.chemin != '/etudiant/tfc' || travail == null) return d.libelle;
    return travail!.isEmpty ? null : travail;
  }

  @override
  Widget build(BuildContext context) {
    final classe = context.select<StudentProvider, String>(
        (p) => p.dashboard?.classe ?? '');

    Widget ligne(Destination d) {
      final libelle = _libelle(d);
      if (libelle == null) return const SizedBox.shrink();
      return _LigneTiroir(
        libelle: libelle,
        actif: d.chemin == cheminCourant,
        onTap: () {
          Navigator.of(context).pop();
          onOuvrir(d.chemin);
        },
      );
    }

    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  Image.asset(
                    'assets/images/logo-genuc.png',
                    height: 34,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'GENUC',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final entree in entrees)
                    ...switch (entree) {
                      EntreeSimple(:final destination) => [ligne(destination)],
                      EntreeModule(:final module) => [
                          _TitreTiroir(titre: module.libelle),
                          for (final d in module.destinations) ligne(d),
                        ],
                    },
                  const SizedBox(height: 12),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0x29FFFFFF))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.nomComplet ?? user.email ?? 'Utilisateur',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    (user.role ?? '').toUpperCase() == 'PROFESSEUR'
                        ? 'Professeur'
                        : classe,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFB4C5E4),
                      fontSize: 15,
                    ),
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

class _TitreTiroir extends StatelessWidget {
  final String titre;

  const _TitreTiroir({required this.titre});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12, bottom: 8),
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0x1FFFFFFF))),
      ),
      child: Semantics(
        header: true,
        child: Text(
          titre,
          style: const TextStyle(
            color: Color(0xFFF2B95C),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _LigneTiroir extends StatelessWidget {
  final String libelle;
  final bool actif;
  final VoidCallback onTap;

  const _LigneTiroir({
    required this.libelle,
    required this.actif,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: actif ? Colors.white : const Color(0x47000000),
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Semantics(
            selected: actif,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                libelle,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: actif ? AppTheme.primary : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Les quatre gestes répétés, à portée de pouce, plus l'accès au menu complet.
class _BarreBasse extends StatelessWidget {
  final List<(Destination, String, String)> destinations;
  final String cheminCourant;
  final void Function(String) onOuvrir;

  const _BarreBasse({
    required this.destinations,
    required this.cheminCourant,
    required this.onOuvrir,
  });

  /// Le module reste allumé quand on passe d'un volet à l'autre : [racine]
  /// couvre tout le sous-arbre de la destination.
  bool _actif(String racine) =>
      cheminCourant == racine || cheminCourant.startsWith('$racine/');

  @override
  Widget build(BuildContext context) {
    // Sur tablette et au-delà, le tiroir tient à l'écran : la barre basse
    // ferait double emploi et mangerait de la hauteur.
    if (!Responsive.estTelephone(context)) return const SizedBox.shrink();

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(top: BorderSide(color: AppTheme.borderOf(context))),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (final (destination, racine, libelle) in destinations)
                Expanded(
                  child: _BoutonBarre(
                    icone: destination.glyphe(actif: _actif(racine)),
                    libelle: libelle,
                    actif: _actif(racine),
                    onTap: () => onOuvrir(destination.chemin),
                  ),
                ),
              Expanded(
                child: Builder(
                  builder: (context) => _BoutonBarre(
                    icone: Icons.menu_rounded,
                    libelle: 'Plus',
                    actif: false,
                    onTap: () => Scaffold.of(context).openDrawer(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoutonBarre extends StatelessWidget {
  final IconData icone;
  final String libelle;
  final bool actif;
  final VoidCallback onTap;

  const _BoutonBarre({
    required this.icone,
    required this.libelle,
    required this.actif,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final couleur = actif
        ? AppTheme.iconAccent(context)
        : AppTheme.textSecondaryOf(context);

    return Semantics(
      selected: actif,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: actif ? couleur : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icone, size: 22, color: couleur),
              const SizedBox(height: 3),
              Text(
                libelle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: actif ? FontWeight.w700 : FontWeight.w500,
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

class _BoutonCompteur extends StatelessWidget {
  final IconData icone;
  final String libelle;
  final int compte;
  final VoidCallback onPressed;

  const _BoutonCompteur({
    required this.icone,
    required this.libelle,
    required this.compte,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: compte > 0 ? '$libelle, $compte non lus' : libelle,
      onPressed: onPressed,
      icon: Badge(
        isLabelVisible: compte > 0,
        backgroundColor: AppTheme.error,
        textColor: Colors.white,
        label: Text(compte > 99 ? '99+' : '$compte'),
        child: Icon(icone),
      ),
    );
  }
}

/// Chemin sans destination : ne devrait pas arriver, mais vaut mieux qu'un
/// écran blanc si une action rapide vise une route retirée du tableau.
class _EcranInconnu extends StatelessWidget {
  final String chemin;
  final VoidCallback onAccueil;

  const _EcranInconnu({required this.chemin, required this.onAccueil});

  @override
  Widget build(BuildContext context) {
    return GenucScaffold(
      appBar: AppBar(title: const Text('Page introuvable')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.explore_off_rounded,
                size: 48,
                color: AppTheme.textMutedOf(context),
              ),
              const SizedBox(height: 16),
              Text('Aucun écran pour « $chemin ».',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: onAccueil,
                child: const Text('Revenir'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
