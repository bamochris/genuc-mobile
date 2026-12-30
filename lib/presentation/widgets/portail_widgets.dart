import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/responsive.dart';
import '../../data/services/appel_api.dart';
import '../navigation/portail_shell.dart';
import 'etat_widgets.dart';
import 'genuc_scaffold.dart';

/// Écran de portail standard : fond de marque, barre de titre, contenu centré
/// et limité en largeur, tiré-pour-rafraîchir.
///
/// Chaque page des portails web est bâtie sur le même gabarit (titre, sous-
/// titre, contenu à `max-width` centré). Le reproduire ici évite que chaque
/// écran mobile réinvente ses marges — c'est ce qui rendait l'application
/// hétérogène d'un écran à l'autre.
///
/// Quand la page est la destination courante du portail (et non une fiche
/// poussée par-dessus), elle récupère du [PortailScope] le tiroir, les onglets
/// de son module, la barre basse et les actions globales : c'est ce qui donne
/// la même navigation à tous les écrans sans qu'aucun n'ait à la déclarer.
class PagePortail extends StatelessWidget {
  final String titre;
  final String? sousTitre;
  final List<Widget> actions;
  final Widget corps;
  final Future<void> Function()? onRafraichir;
  /// Action principale de l'écran : pleine largeur, sous le pouce.
  final Widget? boutonPrincipal;
  final Widget? bottomNavigationBar;

  /// Onglets propres à l'écran (`TabBar`). Malgré son nom, hérité de l'époque
  /// où il alimentait `AppBar.bottom`, il s'affiche désormais **sous** les
  /// raccourcis du portail et les volets du module.
  final PreferredSizeWidget? bottomAppBar;

  const PagePortail({
    super.key,
    required this.titre,
    required this.corps,
    this.sousTitre,
    this.actions = const [],
    this.onRafraichir,
    this.boutonPrincipal,
    this.bottomNavigationBar,
    this.bottomAppBar,
  });

  @override
  Widget build(BuildContext context) {
    final portail = PortailScope.maybeOf(context);

    Widget contenu = ContenuCentre(child: corps);

    if (onRafraichir != null) {
      contenu = RefreshIndicator(onRefresh: onRafraichir!, child: contenu);
    }

    final bandes = <Widget>[
      // « Vous agissez pour X » qualifie la session : au-dessus de tout.
      ?portail?.bandeauDelegation,
      if (bottomAppBar != null) _BandeOnglets(onglets: bottomAppBar!),
    ];

    // Au téléphone, le menu s'ouvre par « Plus » : la barre de titre ne garde
    // que le retour. Sans barre basse (tablette), elle garde le menu.
    final menuEnBas =
        portail?.barreBasse != null && Responsive.estTelephone(context);
    final reculer = menuEnBas ? portail?.reculer : null;

    AppBar barreTitre() => AppBar(
          automaticallyImplyLeading: !menuEnBas,
          leading: reculer == null ? null : BackButton(onPressed: reculer),
          title: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titre, overflow: TextOverflow.ellipsis),
              if (sousTitre != null)
                Text(
                  sousTitre!,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: Colors.white70,
                  ),
                ),
            ],
          ),
          actions: [...actions, ...?portail?.actionsGlobales],
        );

    return GenucScaffold(
      appBar: barreTitre(),
      drawer: portail?.tiroir,
      bottomNavigationBar: bottomNavigationBar ?? portail?.barreBasse,
      body: SafeArea(
        child: Column(
          children: [
            ...bandes,
            Expanded(child: contenu),
            if (boutonPrincipal != null)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: AppTheme.borderOf(context)),
                  ),
                ),
                child: boutonPrincipal,
              ),
          ],
        ),
      ),
    );
  }
}

/// Onglets d'un écran, posés sur leur bande, sous les raccourcis du portail.
///
/// Hauteur bornée depuis `preferredSize` : un `TabBar` placé nu dans une
/// `Column` se débrouille, mais rien ne garantit son intrinsèque quand il
/// porte des icônes ou deux lignes de libellé.
class _BandeOnglets extends StatelessWidget {
  final PreferredSizeWidget onglets;

  const _BandeOnglets({required this.onglets});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppTheme.glass(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: onglets.preferredSize.height, child: onglets),
          Divider(height: 1, thickness: 1, color: AppTheme.borderOf(context)),
        ],
      ),
    );
  }
}

/// Icône de repère, sans plaque ni couleur propre.
class IconePlaque extends StatelessWidget {
  final IconData icone;
  final double taille;

  const IconePlaque({super.key, required this.icone, this.taille = 42});

  @override
  Widget build(BuildContext context) =>
      Icon(icone, size: taille * 0.6, color: AppTheme.iconAccent(context));
}

/// Corps de page qui bascule entre chargement / erreur / vide / contenu.
///
/// Transposition de `<EtatRequete>` du frontend web : sans lui, chaque écran
/// réécrivait ses trois états et en oubliait au moins un — le plus souvent
/// l'erreur, qui restait un écran blanc.
class EtatRequete extends StatelessWidget {
  final bool chargement;
  final String? erreur;
  final bool vide;
  final Future<void> Function() onReessayer;
  final String messageVide;
  final IconData iconeVide;
  final Widget enfant;

  const EtatRequete({
    super.key,
    required this.chargement,
    required this.erreur,
    required this.vide,
    required this.onReessayer,
    required this.enfant,
    this.messageVide = 'Aucune donnée à afficher.',
    this.iconeVide = Icons.inbox_rounded,
  });

  @override
  Widget build(BuildContext context) {
    if (chargement) return const EtatChargement();
    if (erreur != null) return EtatErreur(message: erreur!, onRetry: onReessayer);
    if (vide) {
      // Reste défilable : sans quoi le tiré-pour-rafraîchir ne fonctionne plus
      // dès que la liste est vide — l'écran d'où l'on veut justement réessayer.
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: MediaQuery.sizeOf(context).height * 0.18),
          EtatVide(icon: iconeVide, titre: messageVide),
        ],
      );
    }
    return enfant;
  }
}

/// Un chiffre et son libellé.
class TuileKpi extends StatelessWidget {
  final String valeur;
  final String libelle;
  final String? detail;
  final VoidCallback? onTap;

  const TuileKpi({
    super.key,
    required this.valeur,
    required this.libelle,
    this.detail,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final discret =
        TextStyle(fontSize: 14, color: AppTheme.textSecondaryOf(context));
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.glass(context),
          border: Border.all(color: AppTheme.borderOf(context)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(libelle, style: discret),
            Text(
              valeur,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimaryOf(context),
              ),
            ),
            if (detail != null) Text(detail!, style: discret),
          ],
        ),
      ),
    );
  }
}

/// Rangée de KPI adaptative (2 colonnes sur téléphone, jusqu'à 4 au-delà).
class RangeeKpi extends StatelessWidget {
  final List<TuileKpi> tuiles;

  const RangeeKpi({super.key, required this.tuiles});

  @override
  Widget build(BuildContext context) {
    // Deux par ligne au téléphone ; la hauteur suit le texte, un agrandissement
    // système ne coupe rien.
    return LayoutBuilder(
      builder: (context, contraintes) {
        final parLigne = contraintes.maxWidth < 600 ? 2 : 4;
        return Column(
          children: [
            for (var i = 0; i < tuiles.length; i += parLigne)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = i; j < i + parLigne; j++) ...[
                        if (j > i) const SizedBox(width: 8),
                        Expanded(
                          child: j < tuiles.length
                              ? tuiles[j]
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Titre de bloc, sur son rectangle.
class EnteteSection extends StatelessWidget {
  final String titre;
  final Widget? action;

  const EnteteSection({super.key, required this.titre, this.action});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.estSombre(context)
                      ? Colors.white
                      : AppTheme.rectangleTitre,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    titre,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.texteRectangle,
                    ),
                  ),
                ),
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// Une ligne d'information : l'heure à gauche, le montant, l'état ou l'action à
/// droite.
class LigneListe extends StatelessWidget {
  final String? heure;
  final String titre;
  final String? detail;
  final String? droite;
  final Color? couleurDroite;
  final Widget? action;
  final VoidCallback? onTap;

  const LigneListe({
    super.key,
    required this.titre,
    this.heure,
    this.detail,
    this.droite,
    this.couleurDroite,
    this.action,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final texte = AppTheme.textPrimaryOf(context);
    final fort = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: texte,
    );
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: AppTheme.borderOf(context))),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (heure != null && heure!.isNotEmpty)
              SizedBox(
                width: 64,
                child: Text(sansSecondes(heure!), style: fort),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titre, style: fort),
                  if (detail != null && detail!.isNotEmpty)
                    Text(
                      detail!,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                ],
              ),
            ),
            if (droite != null && droite!.isNotEmpty) ...[
              const SizedBox(width: 12),
              Text(
                droite!,
                textAlign: TextAlign.end,
                style: fort.copyWith(
                  color: couleurDroite == null
                      ? texte
                      : AppTheme.accentLisible(context, couleurDroite!),
                ),
              ),
            ],
            ?action,
          ],
        ),
      ),
    );
  }
}

/// Avertissement ambre : une échéance, une suspension, un manque à savoir.
class Avertissement extends StatelessWidget {
  final String texte;

  const Avertissement({super.key, required this.texte});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.composer(
            AppTheme.ambreFondOf(context), AppTheme.surfaceCarte(context)),
        border: const Border(
          left: BorderSide(color: AppTheme.warning, width: 5),
        ),
      ),
      child: Text(
        texte,
        style: TextStyle(fontSize: 15, color: AppTheme.ambreTexteOf(context)),
      ),
    );
  }
}

/// Demande une confirmation ; le bouton nomme le geste.
Future<bool> confirmer(
  BuildContext context, {
  required String titre,
  required String texte,
  required String action,
  String retour = 'Annuler',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titre),
        content: Text(texte),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(retour),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.errorOf(ctx),
            ),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Carte de contenu : la surface translucide sur laquelle repose chaque bloc.
class CartePortail extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? bordure;

  const CartePortail({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.bordure,
  });

  @override
  Widget build(BuildContext context) {
    final contenu = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppTheme.glass(context),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: bordure ?? AppTheme.borderOf(context)),
      ),
      child: child,
    );

    if (onTap == null) return contenu;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: contenu,
    );
  }
}

/// Pastille de statut lisible dans les deux thèmes.
///
/// Les fonds pastel du web (`#E8F8F2`, `#FEF3C7`…) sont recalculés à partir de
/// la couleur au lieu d'être posés en dur : figés, ils devenaient des aplats
/// clairs sous texte clair en thème sombre.
/// « Vous agissez par délégation pour X, jusqu'au … ».
///
/// Permanent, sur toutes les pages du portail : le délégué se connecte avec son
/// propre compte et voit les cours d'un collègue. Sans ce rappel, la délégation
/// serait pire que le prêt de mot de passe qu'elle remplace — il croirait ces
/// cours siens.
///
/// Plusieurs titulaires à la fois est un cas réel (un chef de travaux qui
/// remplace deux professeurs) : ils sont tous nommés, faute de quoi le bandeau
/// affirmerait une chose fausse à propos des autres.
class BandeauDelegation extends StatelessWidget {
  final List<Fiche> delegations;

  const BandeauDelegation({super.key, required this.delegations});

  @override
  Widget build(BuildContext context) {
    if (delegations.isEmpty) return const SizedBox.shrink();

    final noms = delegations
        .map((d) => d.texte('titulaireNom', defaut: 'un collègue'))
        .toSet()
        .toList();

    // La fin la plus PROCHE : c'est la première échéance qui compte, celle
    // après laquelle une partie de l'accès cesse.
    final fins = delegations
        .map((d) => d.texteOuNul('dateFin'))
        .whereType<String>()
        .toList()
      ..sort();

    final texte = StringBuffer('Vous agissez par délégation pour ')
      ..write(noms.length == 1 ? noms.first : noms.join(', '));
    if (fins.isNotEmpty) {
      texte.write(', jusqu\'au ${formatDate(fins.first)}');
    }
    texte.write('.');

    final (fond, accent) = AppTheme.pastilleDe(context, AppTheme.statutOrange);

    return Material(
      color: fond,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.supervisor_account_rounded, size: 16, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  texte.toString(),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: accent,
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

/// État d'un élément : du texte coloré, sans pastille.
class Pastille extends StatelessWidget {
  final String texte;
  final Color couleur;

  const Pastille({super.key, required this.texte, required this.couleur});

  @override
  Widget build(BuildContext context) => Text(
        texte,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppTheme.accentLisible(context, couleur),
        ),
      );
}

/// Champ de recherche + filtres déroulants, empilés sur téléphone.
class BarreFiltres extends StatelessWidget {
  final String indice;
  final ValueChanged<String>? onRecherche;
  final List<Widget> filtres;
  final TextEditingController? controleur;

  const BarreFiltres({
    super.key,
    this.indice = 'Rechercher…',
    this.onRecherche,
    this.filtres = const [],
    this.controleur,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onRecherche != null)
            TextField(
              controller: controleur,
              onChanged: onRecherche,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: indice,
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
              ),
            ),
          if (filtres.isNotEmpty) ...[
            if (onRecherche != null) const SizedBox(height: 2),
            // Défile horizontalement : trois filtres côte à côte débordaient
            // sur un écran de 360 px.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // Le libellé du champ dépasse son cadre par le haut.
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  for (var i = 0; i < filtres.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    filtres[i],
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Filtre déroulant compact, dimensionné pour la [BarreFiltres].
class FiltreDeroulant<T> extends StatelessWidget {
  final String libelle;
  final T? valeur;
  final List<DropdownMenuItem<T>> options;
  final ValueChanged<T?> onChange;

  const FiltreDeroulant({
    super.key,
    required this.libelle,
    required this.valeur,
    required this.options,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 140, maxWidth: 260),
      child: DropdownButtonFormField<T>(
        initialValue: valeur,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: libelle,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        style: Theme.of(context).textTheme.bodyMedium,
        items: options,
        onChanged: onChange,
      ),
    );
  }
}

/// Tableau à défilement horizontal.
///
/// Les tableaux du web (notes, présences, étudiants) ont 5 à 8 colonnes :
/// comprimés à la largeur d'un téléphone, ils deviennent illisibles. Ils
/// défilent donc dans leur propre boîte, comme les `overflow-x: auto` du web.
class TableauDefilant extends StatelessWidget {
  final List<String> entetes;
  final List<List<Widget>> lignes;
  final double? largeurMin;

  const TableauDefilant({
    super.key,
    required this.entetes,
    required this.lignes,
    this.largeurMin,
  });

  @override
  Widget build(BuildContext context) {
    return CartePortail(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: largeurMin ?? 0),
            child: DataTable(
              headingRowColor: WidgetStatePropertyAll(
                AppTheme.surfaceAlt(context),
              ),
              headingTextStyle: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppTheme.textSecondaryOf(context),
              ),
              dataTextStyle: TextStyle(
                fontSize: 14,
                color: AppTheme.textPrimaryOf(context),
              ),
              columnSpacing: 22,
              horizontalMargin: 16,
              columns: entetes.map((e) => DataColumn(label: Text(e))).toList(),
              rows: lignes
                  .map((l) => DataRow(cells: l.map(DataCell.new).toList()))
                  .toList(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bandeau de message (succès, erreur, information) posé en tête de page.
class BandeauMessage extends StatelessWidget {
  final String message;
  final bool succes;
  final VoidCallback? onFermer;

  const BandeauMessage({
    super.key,
    required this.message,
    this.succes = true,
    this.onFermer,
  });

  @override
  Widget build(BuildContext context) {
    final (fond, couleur) = AppTheme.pastilleDe(
      context,
      succes ? AppTheme.accent : AppTheme.errorOf(context),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: couleur.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(
            succes ? Icons.check_circle_rounded : Icons.error_rounded,
            color: couleur,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: couleur,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (onFermer != null)
            IconButton(
              icon: Icon(Icons.close_rounded, size: 18, color: couleur),
              onPressed: onFermer,
              visualDensity: VisualDensity.compact,
              tooltip: 'Fermer',
            ),
        ],
      ),
    );
  }
}

/// Barre de progression annotée (progression d'un cours, d'un mémoire…).
class BarreProgression extends StatelessWidget {
  final double valeur; // 0..1
  final String? libelle;
  final Color couleur;

  const BarreProgression({
    super.key,
    required this.valeur,
    this.libelle,
    this.couleur = AppTheme.accentLight,
  });

  @override
  Widget build(BuildContext context) {
    // Deux teintes et non une : « 62 % » est du texte sur la carte (4,5:1),
    // la jauge est un aplat (3,0:1). Les confondre condamnait le vert de
    // marque, qui ne franchit pas 4,5:1 sur fond blanc.
    final accent = AppTheme.accentLisible(context, couleur);
    final aplat = AppTheme.accentGraphique(context, couleur);
    final pct = (valeur.clamp(0.0, 1.0) * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (libelle != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    libelle!,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSecondaryOf(context),
                    ),
                  ),
                ),
                Text(
                  '$pct %',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: valeur.clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: AppTheme.surfaceAlt(context),
            valueColor: AlwaysStoppedAnimation(aplat),
          ),
        ),
      ],
    );
  }
}

/// Ligne d'information dense (libellé à gauche, valeur à droite), pour les
/// fiches de détail. Passe en colonne si le texte est long.
class LigneDetail extends StatelessWidget {
  final String libelle;
  final String valeur;
  final IconData? icone;

  const LigneDetail({
    super.key,
    required this.libelle,
    required this.valeur,
    this.icone,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icone != null) ...[
            Icon(icone, size: 16, color: AppTheme.textMutedOf(context)),
            const SizedBox(width: 10),
          ],
          Expanded(
            flex: 2,
            child: Text(
              libelle,
              style: TextStyle(
                fontSize: 14,
                color: AppTheme.textMutedOf(context),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              valeur.isEmpty ? '–' : valeur,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimaryOf(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
