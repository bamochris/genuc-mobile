// lib/presentation/screens/etudiant/paiements/tachpay_flow.dart
//
// Flux de paiement TachPay mobile — TROIS écrans, pas plus.
//
//   ① Mes frais        : ce que l'étudiant doit (cases à cocher)
//   ② Paiement         : opérateur mobile money + téléphone (pré-rempli)
//   ③ Confirmation     : référence, polling du statut, bon PDF
//
// Design : fond clair, logo TachPay en header, une action par écran.
// Le contenu du paiement n'est JAMAIS accessible sans session — tout le
// flux est atteint depuis l'app connectée.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/fichiers.dart';
import '../../../../data/services/tachpay_service.dart';
import '../../../../data/services/recu_historique_service.dart';
import '../../../../core/utils/dio_client.dart';
import 'pdf_viewer_screen.dart';
import 'dettes_anterieures.dart';
import 'mes_recus_screen.dart';

/// Point d'entrée du flux — pousse les 3 écrans en séquence.
void ouvrirFluxTachPay(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => const TachPayEcranFrais()),
  );
}

class TachPayEcranFrais extends StatefulWidget {
  const TachPayEcranFrais({super.key});

  @override
  State<TachPayEcranFrais> createState() => _TachPayEcranFraisState();
}

class _TachPayEcranFraisState extends State<TachPayEcranFrais> {
  // `DioClient()` est un SINGLETON (`_instance ??= …`) : on récupère donc le
  // client de l'application, avec son pot à cookies et ses intercepteurs de
  // session. Ce qui était écrit ici — `Dependencies.creer()` — construisait en
  // revanche un `CacheService` NEUF à chaque ouverture du flux, et celui-ci
  // arme un `Timer.periodic` dans son constructeur que personne ne libère :
  // un minuteur de plus à chaque visite de l'écran de paiement. Le commentaire
  // d'origine affirmait justement qu'on ne recréait rien.
  late final TachPayService _tach;

  CheckoutContext? _ctx;
  MoyensPaiement _moyens = const MoyensPaiement.aucun();
  Set<int> _coches = {};
  bool _chargement = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _tach = TachPayService(DioClient().dio);
    _charger();
  }

  Future<void> _charger() async {
    try {
      final ctx = await _tach.checkoutContext();
      // Un échec de LECTURE des moyens de paiement ne doit pas fermer le
      // parcours : l'étudiant doit pouvoir aller jusqu'à la confirmation, où le
      // serveur tranche. On repart donc d'un état « rien de publié » plutôt que
      // de faire remonter l'erreur.
      MoyensPaiement moyens = const MoyensPaiement.aucun();
      if (ctx.universiteId.isNotEmpty) {
        try {
          moyens = await _tach.moyensPaiement(ctx.universiteId);
        } on ApiException catch (e) {
          TachPayService.debugLog('moyens de paiement illisibles : ${e.message}');
        }
      }
      if (!mounted) return;
      setState(() {
        _ctx = ctx;
        // L'étudiant paie d'ordinaire la totalité ; décocher reste possible en
        // un tap.
        _coches = selectionInitiale(ctx.frais);
        _moyens = moyens;
        _chargement = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() { _erreur = e.message; _chargement = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _erreur = 'Erreur de chargement : $e'; _chargement = false; });
    }
  }

  String get _totalSelectionne => formatTotaux(_ctx!.frais
      .where((f) => _coches.contains(f.affectationId))
      .map((f) => (f.reste, f.devise)));

  Future<void> _ouvrirPaiement() async {
    final reference = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => TachPayEcranPaiement(
          service: _tach,
          contexte: _ctx!,
          affectationIds: _coches.toList(),
          total: _totalSelectionne,
          moyens: _moyens,
        ),
      ),
    );
    if (reference != null && mounted) {
      // Paiement réussi → écran de confirmation avec bon téléchargeable.
      // Les affectations réglées sont celles qui viennent d'être payées : on
      // les transmet. Les redemander au serveur ne marche pas — voir
      // `TachPayEcranConfirmation`.
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => TachPayEcranConfirmation(
            service: _tach, reference: reference, affectationIds: _coches.toList()),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        centerTitle: true,
        title: Image.asset('assets/images/logo-tachpay.png', height: 34),
        actions: [
          IconButton(
            icon: const Icon(Icons.receipt_long_rounded),
            tooltip: 'Mes reçus',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MesRecusScreen()),
            ),
          ),
        ],
      ),
      body: _chargement
          ? const Center(child: CircularProgressIndicator())
          : _erreur != null
              ? _VueErreur(message: _erreur!, onReessayer: _charger)
              : _contenu(),
    );
  }

  Widget _contenu() {
    final ctx = _ctx!;
    final estSombre = Theme.of(context).brightness == Brightness.dark;
    // Mode sombre : cartes relevées et textes TRÈS clairs pour une lecture
    // immédiate ; icônes de sélection en blanc pur quand cochées.
    final fondCarte = estSombre ? const Color(0xFF1B2534) : Colors.white;
    final textePrincipal = estSombre ? const Color(0xFFF7F9FC) : const Color(0xFF14213D);
    final texteSecondaire = estSombre ? const Color(0xFFAFC0D6) : Colors.grey.shade600;
    final bordureCarte = estSombre ? const Color(0xFF33415C) : Colors.grey.shade200;
    final fondPage = estSombre ? const Color(0xFF0D1420) : const Color(0xFFF6F8FB);

    return Scaffold(
      backgroundColor: fondPage,
      body: Column(
        children: [
          // Bandeau étudiant
        Container(
          width: double.infinity,
          color: fondCarte,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Row(children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: AppTheme.primary.withValues(alpha: .15),
              child: Text(
                ctx.nomComplet.isNotEmpty ? ctx.nomComplet[0].toUpperCase() : '?',
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    color: estSombre
                        ? const Color(0xFFFFB74D)
                        : const Color(0xFF7FB2F0)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ctx.nomComplet, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: textePrincipal)),
              const SizedBox(height: 2),
              Text('${ctx.matricule}, ${ctx.universiteNom}',
                  style: TextStyle(fontSize: 14, color: texteSecondaire)),
            ])),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('Total dû', style: TextStyle(fontSize: 14, color: texteSecondaire)),
              Text(formatTotaux(ctx.frais.map((f) => (f.reste, f.devise)), separateur: '\n'),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      // Dark : orange clair (lisibilité + repère « à payer ») ;
                      // clair : bleu TachPay conservé.
                      color: estSombre
                          ? const Color(0xFFFFB74D)
                          : const Color(0xFF7FB2F0))),
            ]),
          ]),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Padding(padding: EdgeInsets.only(left: 4, bottom: 8),
                child: Text('Sélectionnez les frais à payer',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: textePrincipal))),
              if (ctx.devisesMultiples)
                Padding(padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Text('Vos frais sont en plusieurs devises : faites un paiement par devise.',
                      style: TextStyle(fontSize: 14, color: texteSecondaire))),
              ...ctx.frais.map((f) => _carteFrais(f, fondCarte, textePrincipal, texteSecondaire, bordureCarte)),

              if (ctx.frais.isEmpty)
                Padding(padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text('Aucun frais réglable en ligne pour le moment.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: texteSecondaire))),

              // Les dettes que le serveur écarte. Elles n'étaient tout
              // simplement pas affichées : neuf frais au tableau de bord, trois
              // ici, et rien sur les six autres — ce qui se lit comme une panne.
              if (ctx.nonPayables.isNotEmpty)
                _blocNonPayables(ctx, fondCarte, textePrincipal, texteSecondaire, bordureCarte),

              if (ctx.dettesAnterieures.isNotEmpty) ...[
                const SizedBox(height: 18),
                DettesAnterieures(dettes: ctx.dettesAnterieures),
              ],
              ],
            ),
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Container(
          color: fondCarte,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(children: [
            Expanded(child: Text('Sélection : $_totalSelectionne',
                style: TextStyle(fontWeight: FontWeight.w700, color: textePrincipal))),
            ElevatedButton(
              onPressed: _coches.isEmpty ? null : _ouvrirPaiement,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.bleuPlein(context),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
              child: const Text('Continuer', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      ),
    );
  }

  /// Les dettes que le serveur refuse de faire régler ici, avec leur motif.
  ///
  /// Elles ne sont pas cochables — le paiement ET le bon de caisse leur sont
  /// également refusés côté serveur. Les taire les rendait introuvables ; les
  /// montrer sans dire pourquoi les ferait passer pour un défaut de l'appli.
  Widget _blocNonPayables(CheckoutContext ctx, Color fondCarte, Color textePrincipal,
      Color texteSecondaire, Color bordureCarte) {
    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fondCarte,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: bordureCarte),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFFB26A00)),
          const SizedBox(width: 8),
          Expanded(child: Text('${ctx.nonPayables.length} frais à régler à la caisse',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: textePrincipal))),
          Text(formatTotaux(ctx.nonPayables.map((f) => (f.reste, f.devise)), separateur: '\n'),
              textAlign: TextAlign.end,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: texteSecondaire)),
        ]),
        const SizedBox(height: 4),
        Text('Ces frais vous sont bien facturés, mais ne peuvent pas être payés '
             'depuis l’application. Présentez-vous à la caisse de votre établissement.',
            style: TextStyle(fontSize: 14, height: 1.4, color: texteSecondaire)),
        const SizedBox(height: 10),
        ...ctx.nonPayables.map((f) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(f.libelle,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textePrincipal))),
              Text(formatMontant(f.reste, f.devise),
                  style: TextStyle(fontSize: 14, color: textePrincipal)),
            ]),
            Padding(padding: const EdgeInsets.only(top: 2),
              child: Text(f.motif,
                  style: TextStyle(fontSize: 14, height: 1.35, color: const Color(0xFFB26A00)))),
          ]),
        )),
      ]),
    );
  }

  Widget _carteFrais(FraisDu f, Color fondCarte, Color textePrincipal,
      Color texteSecondaire, Color bordureCarte) {
    final coche = _coches.contains(f.affectationId);
    final estSombre = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: () => setState(() => _coches = basculerFrais(_ctx!.frais, _coches, f)),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: fondCarte,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
              color: coche
                  ? (estSombre ? const Color(0xFF7FB2F0) : AppTheme.primary)
                  : bordureCarte,
              width: coche ? 2 : 1),
        ),
        child: Row(children: [
          Icon(coche ? Icons.check_circle : Icons.radio_button_unchecked,
              color: coche
                  ? (estSombre ? Colors.white : AppTheme.primary)
                  : (estSombre ? Colors.grey.shade500 : Colors.grey.shade400)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.libelle, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textePrincipal)),
            if ((f.dateEcheance ?? '').isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 3),
                child: Text('Échéance ${f.dateEcheance}',
                    style: TextStyle(fontSize: 14, color: texteSecondaire))),
          ])),
          Text(formatMontant(f.reste, f.devise), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: textePrincipal)),
        ]),
      ),
    );
  }
}

// ═══ ÉCRAN ② — MOYEN DE PAIEMENT ═════════════════════════════

class TachPayEcranPaiement extends StatefulWidget {
  final TachPayService service;
  final CheckoutContext contexte;
  final List<int> affectationIds;

  /// Montant à payer, déjà écrit avec sa devise.
  final String total;
  final MoyensPaiement moyens;

  const TachPayEcranPaiement({
    super.key,
    required this.service,
    required this.contexte,
    required this.affectationIds,
    required this.total,
    required this.moyens,
  });

  /// Ce que l'écran propose de choisir : TOUJOURS les quatre opérateurs.
  ///
  /// TachPay présente les mêmes modes de paiement dans toutes les universités ;
  /// seules les coordonnées et la mise en service diffèrent. Un opérateur que
  /// l'établissement n'a pas encore ouvert reste donc affiché, marqué « pas
  /// encore activé », et c'est la confirmation qui le refuse. Le masquer (ce que
  /// faisait la version du 14/09 au matin) retirait de l'écran le choix du mode
  /// de paiement lui-même tant qu'aucun contrat n'était en service.
  ///
  /// Le numéro d'encaissement publié par l'établissement est repris quand il
  /// existe : c'est lui qu'on recopie pour verser.
  List<OperateurMobile> get operateursProposes => OperateurMobile.connus
      .map((connu) => moyens.operateurs.firstWhere(
            (publie) => publie.code == connu.code,
            orElse: () => connu,
          ))
      .toList();

  /// L'établissement a-t-il mis ce canal en service ?
  ///
  /// Serveur qui ne donne pas la liste (`canauxEnLigne == null`) : on ne sait
  /// pas, et c'est le serveur qui tranchera à la confirmation.
  bool estOuvert(String code) {
    final ouverts = moyens.canauxEnLigne;
    return ouverts == null || ouverts.contains(code);
  }

  @override
  State<TachPayEcranPaiement> createState() => _TachPayEcranPaiementState();
}

class _TachPayEcranPaiementState extends State<TachPayEcranPaiement> {
  late final TextEditingController _tel = TextEditingController(
      // Pré-rempli avec le numéro du compte : l'étudiant ne tape rien s'il
      // paie depuis son propre numéro mobile money.
      text: widget.contexte.telephone ?? '');
  String? _operateurChoisi;
  bool _envoi = false;
  String? _erreur;
  /// Vrai quand rien de ce que l'étudiant peut saisir ne changera la réponse.
  bool _refusDefinitif = false;
  bool _bonEnCours = false;

  /// Émet un bon de caisse pour les frais sélectionnés et l'affiche.
  ///
  /// Ne dépend NI de l'opérateur NI du numéro de téléphone : régler en espèces
  /// au guichet ne passe par aucun opérateur. Le serveur applique le même
  /// périmètre qu'au paiement — un frais qu'il refuse n'obtient pas de bon non
  /// plus, et le motif s'affiche ici.
  Future<void> _obtenirBonDeCaisse() async {
    setState(() { _bonEnCours = true; _erreur = null; });
    try {
      final bons = await widget.service.genererBon(widget.affectationIds);
      if (!mounted) return;
      setState(() => _bonEnCours = false);
      if (bons.isEmpty) {
        setState(() => _erreur = 'Aucun bon n’a pu être émis pour ces frais.');
        return;
      }
      // Les bons qui viennent d'être émis sont TRANSMIS. L'écran de
      // confirmation les redemandait à son ouverture : chaque tap tirait deux
      // bons, et le quota de trois était épuisé au deuxième essai.
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => TachPayEcranConfirmation(
            service: widget.service, reference: null,
            affectationIds: widget.affectationIds, bons: bons),
      ));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _bonEnCours = false;
        _erreur = e.estModePilote
            ? 'L’émission de bons n’est pas encore activée : bientôt disponible.'
            : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _bonEnCours = false; _erreur = 'Erreur inattendue : $e'; });
    }
  }

  Future<void> _confirmer() async {
    final tel = _tel.text.trim();
    if (_operateurChoisi == null) { setState(() => _erreur = 'Choisissez un opérateur'); return; }
    // Le refus se prononce ICI, à la confirmation : l'opérateur reste visible et
    // choisissable tant que l'établissement ne l'a pas mis en service.
    if (!widget.estOuvert(_operateurChoisi!)) {
      final libelle = widget.operateursProposes
          .firstWhere((o) => o.code == _operateurChoisi,
              orElse: () => OperateurMobile(code: _operateurChoisi!, libelle: _operateurChoisi!))
          .libelle;
      setState(() {
        _erreur = '$libelle n’est pas encore activé par votre établissement.';
        _refusDefinitif = true;
      });
      return;
    }
    if (tel.length < 9) { setState(() => _erreur = 'Numéro de téléphone invalide'); return; }

    setState(() { _envoi = true; _erreur = null; });
    try {
      final initie = await widget.service.payerMobile(
          affectationIds: widget.affectationIds,
          telephone: tel,
          operateur: _operateurChoisi!);

      if (!mounted) return;

      if (initie.echoue) {
        setState(() { _envoi = false; _erreur = initie.message; });
        return;
      }

      // Polling du statut : USSD de confirmation côté opérateur peut prendre
      // quelques dizaines de secondes. On interroge toutes les 4 s, 15 fois max.
      PaiementInitie dernier = initie;
      for (var i = 0; i < 15 && dernier.enAttente; i++) {
        await Future.delayed(const Duration(seconds: 4));
        try {
          dernier = await widget.service.statutPaiement(initie.reference);
        } on ApiException {
          continue; // erreur passagère réseau : on retente au prochain tour
        }
      }

      if (!mounted) return;
      if (dernier.succes) {
        Navigator.of(context).pop(initie.reference); // → écran confirmation
      } else if (dernier.echoue) {
        setState(() { _envoi = false; _erreur = 'Paiement refusé : ${dernier.message}'; });
      } else {
        // Toujours PENDING après ~60 s : le paiement vit côté opérateur,
        // on sort avec la référence pour ne pas bloquer l'utilisateur.
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Toujours en attente : vérifiez plus tard (réf. ${initie.reference})'),
          duration: const Duration(seconds: 6)));
        Navigator.of(context).pop(initie.reference);
      }
    } on ApiException catch (e) {
      setState(() {
        _envoi = false;
        // Le message vient du serveur et nomme la cause réelle
        // (« Cet établissement n'a pas encore configuré ses moyens de
        // paiement », « … n'a pas activé l'encaissement en ligne »). Il était
        // jusqu'ici aplati en « Requête invalide » par le contrôleur, ce qui
        // envoyait l'étudiant corriger une saisie correcte.
        _erreur = e.estModePilote
            ? 'Les paiements en ligne ne sont pas encore activés : bientôt disponible.'
            : e.message;
        // Ce refus ne se corrige pas en retapant : il faut passer par la caisse.
        _refusDefinitif = widget.moyens.sansNumeroDEncaissement || e.estModePilote;
      });
    } catch (e) {
      setState(() { _envoi = false; _erreur = 'Erreur inattendue : $e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final estSombre = Theme.of(context).brightness == Brightness.dark;
    final fondCarte = estSombre ? const Color(0xFF1B2534) : Colors.white;
    final textePrincipal = estSombre ? const Color(0xFFF7F9FC) : const Color(0xFF14213D);
    final bordureCarte = estSombre ? const Color(0xFF33415C) : Colors.grey.shade300;
    final fondPage = estSombre ? const Color(0xFF0D1420) : const Color(0xFFF6F8FB);
    return Scaffold(
      backgroundColor: fondPage,
      appBar: AppBar(
        title: const Text('Moyen de paiement'),
        backgroundColor: estSombre ? const Color(0xFF16202E) : Colors.white,
        foregroundColor: estSombre ? Colors.white : Colors.black87,
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.receipt_long_rounded),
            tooltip: 'Mes reçus',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MesRecusScreen()),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Total
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: AppTheme.primary, borderRadius: BorderRadius.circular(4)),
            child: Column(children: [
              const Text('Total à payer', style: TextStyle(color: Colors.white70, fontSize: 14)),
              const SizedBox(height: 4),
              Text(widget.total,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 28)),
            ]),
          ),

          const SizedBox(height: 20),
          Text('OPÉRATEUR MOBILE MONEY',
              style: TextStyle(fontSize: 14, letterSpacing: .5,
                  color: estSombre ? Colors.grey.shade400 : Colors.grey, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),

          if (widget.moyens.paiementEnLigneFerme)
            _avertissementPaiementFerme(estSombre)
          else if (widget.moyens.sansNumeroDEncaissement)
            _avertissementEncaissement(estSombre),
          ...widget.operateursProposes.map(_carteOperateur),

          const SizedBox(height: 20),
          Text('NUMÉRO DE TÉLÉPHONE',
              style: TextStyle(fontSize: 14, letterSpacing: .5,
                  color: estSombre ? Colors.grey.shade400 : Colors.grey, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          TextField(
            controller: _tel,
            keyboardType: TextInputType.phone,
            style: TextStyle(color: textePrincipal),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[+\d ]'))],
            decoration: InputDecoration(
              hintText: '+243 XX XXX XXXX',
              hintStyle: TextStyle(color: estSombre ? Colors.grey.shade500 : Colors.grey.shade400),
              fillColor: fondCarte, filled: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide(color: bordureCarte)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide(color: bordureCarte)),
            ),
          ),
          if ((widget.contexte.telephone ?? '').isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text('Pré-rempli depuis votre profil',
                  style: TextStyle(fontSize: 14,
                      color: estSombre ? Colors.grey.shade500 : Colors.grey.shade500))),

          if (_erreur != null)
            Container(margin: const EdgeInsets.only(top: 16), padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFDECEA), borderRadius: BorderRadius.circular(4)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_erreur!, style: const TextStyle(color: Color(0xFFB71C1C), fontSize: 14)),
                // Un message d'erreur qui ne dit pas quoi faire se lit comme une
                // panne de l'application. Ici la voie de règlement existe, elle
                // passe seulement par le guichet.
                if (_refusDefinitif) const Padding(padding: EdgeInsets.only(top: 8),
                  child: Text(
                      'Rien à corriger de votre côté : ce moyen de paiement s’ouvrira dès sa '
                      'mise en service par votre établissement. En attendant, obtenez un bon '
                      'de caisse ci-dessous et réglez au guichet : votre reçu y sera '
                      'enregistré de la même manière.',
                      style: TextStyle(color: Color(0xFF8C2F26), fontSize: 14, height: 1.4))),
              ])),

          const SizedBox(height: 24),
          SizedBox(height: 52,
            child: ElevatedButton.icon(
              icon: _envoi ? const SizedBox(width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.lock_outline),
              label: Text(_envoi ? 'Traitement…' : 'Confirmer et payer',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              onPressed: _envoi ? null : _confirmer,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.bleuPlein(context), foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
            ),
          ),
          const SizedBox(height: 12),
          // Le bon de caisse s'obtient AVANT de payer : c'est un titre de dépôt
          // d'espèces au guichet. L'application ne l'offrait nulle part — il ne
          // se générait qu'APRÈS un paiement mobile réussi, c'est-à-dire jamais
          // tant que l'établissement n'encaisse pas en ligne. Le portail web,
          // lui, l'a toujours proposé.
          SizedBox(height: 50,
            child: OutlinedButton.icon(
              icon: _bonEnCours
                  ? const SizedBox(width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.receipt_long_rounded),
              label: Text(_bonEnCours ? 'Émission du bon…' : 'Obtenir un bon de caisse',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
              onPressed: (_envoi || _bonEnCours) ? null : _obtenirBonDeCaisse,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.accentLisible(context, AppTheme.primary),
                side: BorderSide(color: AppTheme.accentLisible(context, AppTheme.primary), width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
            ),
          ),
          Padding(padding: const EdgeInsets.only(top: 6),
            child: Text('Un titre à présenter au guichet pour régler en espèces.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14,
                    color: estSombre ? Colors.grey.shade400 : Colors.grey.shade600))),

          const SizedBox(height: 14),
          Center(child: Text('Paiement sécurisé par TachPay',
              style: TextStyle(fontSize: 14,
                  color: estSombre ? Colors.grey.shade400 : Colors.grey))),
        ]),
      ),
    );
  }

  /// Dit, AVANT la saisie, que ce paiement va probablement être refusé — et
  /// pourquoi. C'est la contrepartie du parcours laissé ouvert : on ne bloque
  /// plus l'étudiant, mais on ne lui laisse pas croire que tout est prêt.
  Widget _avertissementEncaissement(bool estSombre) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: estSombre ? const Color(0xFF3A2E12) : const Color(0xFFFFF6E5),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFFE0A100).withValues(alpha: .45)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.info_outline_rounded, size: 19, color: Color(0xFFB26A00)),
        const SizedBox(width: 10),
        Expanded(child: Text(
          'Votre établissement n’a pas encore publié son compte d’encaissement. '
          'Vous pouvez poursuivre : la demande sera vérifiée à la confirmation.',
          style: TextStyle(
              fontSize: 14, height: 1.4,
              color: estSombre ? const Color(0xFFF0D9A8) : const Color(0xFF7A4B00)),
        )),
      ]),
    );
  }

  /// Aucun canal ouvert en ligne par l'établissement : on le dit, et on renvoie
  /// vers le bon de caisse, plutôt que de laisser choisir un opérateur refusé.
  Widget _avertissementPaiementFerme(bool estSombre) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: estSombre ? const Color(0xFF3A2E12) : const Color(0xFFFFF6E5),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFFE0A100).withValues(alpha: .45)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.info_outline_rounded, size: 19, color: Color(0xFFB26A00)),
        const SizedBox(width: 10),
        Expanded(child: Text(
          'Votre établissement n’a pas encore mis en service le paiement mobile money : '
          'les opérateurs s’ouvriront dès l’activation de ses contrats. En attendant, '
          'obtenez un bon de caisse et réglez au guichet.',
          style: TextStyle(
              fontSize: 14, height: 1.4,
              color: estSombre ? const Color(0xFFF0D9A8) : const Color(0xFF7A4B00)),
        )),
      ]),
    );
  }

  Widget _carteOperateur(OperateurMobile o) {
    final choisi = _operateurChoisi == o.code;
    final estSombre = Theme.of(context).brightness == Brightness.dark;
    final fondCarte = estSombre ? const Color(0xFF1B2534) : Colors.white;
    final textePrincipal = estSombre ? const Color(0xFFF7F9FC) : const Color(0xFF14213D);
    final bordureCarte = estSombre ? const Color(0xFF33415C) : Colors.grey.shade300;
    return GestureDetector(
      onTap: () => setState(() => _operateurChoisi = o.code),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        decoration: BoxDecoration(
          color: fondCarte,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
              color: choisi ? (estSombre ? const Color(0xFF7FB2F0) : AppTheme.primary) : bordureCarte,
              width: choisi ? 2 : 1),
        ),
        child: Row(children: [
          Icon(choisi ? Icons.check_circle : Icons.circle_outlined,
              color: choisi
                  ? (estSombre ? Colors.white : AppTheme.primary)
                  : (estSombre ? Colors.grey.shade500 : Colors.grey.shade400),
              size: 22),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(o.libelle,
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: textePrincipal)),
            if (!widget.estOuvert(o.code))
              const Padding(padding: EdgeInsets.only(top: 3),
                child: Text('Pas encore activé par votre établissement',
                    style: TextStyle(fontSize: 14, color: Color(0xFFB26A00))))
            else if (o.aUnNumeroDEncaissement)
              Padding(padding: const EdgeInsets.only(top: 3),
                child: Text('Encaissement : ${o.numero}',
                    style: TextStyle(fontSize: 14,
                        color: estSombre ? Colors.grey.shade400 : Colors.grey.shade600)))
            else
              Padding(padding: const EdgeInsets.only(top: 3),
                child: Text('Compte d’encaissement non encore publié',
                    style: TextStyle(fontSize: 14, color: Color(0xFFB26A00)))),
          ])),
          Icon(Icons.chevron_right, color: estSombre ? Colors.grey.shade400 : Colors.grey),
        ]),
      ),
    );
  }
}

// ═══ ÉCRAN ③ — CONFIRMATION + BON ════════════════════════════

class TachPayEcranConfirmation extends StatefulWidget {
  final TachPayService service;
  final String? reference;

  /// Les affectations réglées, ou à régler pour un bon de caisse.
  final List<int> affectationIds;

  /// Bons déjà émis par l'écran précédent. Fournis, ils sont affichés tels
  /// quels : les redemander au serveur en tirait un second jeu à chaque tap.
  final List<BonDePaiementInfo>? bons;

  const TachPayEcranConfirmation({
    super.key,
    required this.service,
    required this.reference,
    required this.affectationIds,
    this.bons,
  });

  /// Vrai quand l'écran sert un BON DE CAISSE et non l'issue d'un paiement.
  ///
  /// Le bon de caisse est un instrument de dépôt d'ESPÈCES au guichet : il
  /// s'obtient AVANT de payer, pas après. Tant que l'établissement n'encaisse
  /// pas en ligne, c'est la seule façon de régler — et l'application ne
  /// l'offrait nulle part, alors que le portail web, si.
  bool get estBonDeCaisse => reference == null;

  @override
  State<TachPayEcranConfirmation> createState() => _TachPayEcranConfirmationState();
}

class _TachPayEcranConfirmationState extends State<TachPayEcranConfirmation> {
  List<BonDePaiementInfo>? _bons;
  bool _generationBon = false;
  bool _telechargement = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    // Bons déjà émis (bon de caisse) : on les montre, sans rien redemander.
    // Sinon (après un paiement), le bon se génère dès l'arrivée sur cet écran.
    if (widget.bons != null) {
      _bons = widget.bons;
    } else {
      _genererBon();
    }
  }

  Future<void> _genererBon() async {
    setState(() => _generationBon = true);
    try {
      // ⚠ Les IDs viennent de l'écran précédent, PAS d'une relecture du
      // checkout. L'ancienne version rappelait `checkoutContext()` et gardait
      // les frais dont `reste <= 0` — or ce contexte ne liste que les dettes
      // ACTIVES (`findDettesActivesByInscription` : statut EN_ATTENTE ou
      // PARTIEL). Un frais qui vient d'être soldé passe à PAYE et DISPARAÎT de
      // la réponse : le filtre ne trouvait jamais rien, `genererBon([])` ne
      // rendait aucun bon, et l'écran affichait indéfiniment « Le bon sera
      // disponible dès la confirmation du paiement ». Le dernier geste du
      // parcours — repartir avec son reçu — n'a donc jamais fonctionné.
      final bons = await widget.service.genererBon(widget.affectationIds);
      if (!mounted) return;
      setState(() { _bons = bons; _generationBon = false; });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() { _generationBon = false; _message = e.message; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _generationBon = false; _message = '$e'; });
    }
  }


  /// Ouvre le bon en plein écran. Le téléchargement peut échouer (réseau,
  /// session) : sans ce garde, l'appui n'aurait produit aucune réaction
  /// visible, l'erreur restant dans la console.
  Future<void> _voirPdf(BonDePaiementInfo bon) async {
    setState(() => _telechargement = true);
    try {
      final octets = await widget.service.telechargerBonPdf(bon.numero);
      if (!mounted) return;
      await PdfViewerScreen.ouvrir(
        context,
        pdfBytes: Uint8List.fromList(octets),
        titre: widget.estBonDeCaisse ? 'Bon de caisse' : 'Reçu de paiement',
        numeroBon: bon.numero,
        montant: bon.montant,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impossible d’ouvrir le bon : $e')));
    } finally {
      if (mounted) setState(() => _telechargement = false);
    }
  }

  Future<void> _telechargerPdf(BonDePaiementInfo bon) async {
    setState(() => _telechargement = true);
    try {
      final octets = await widget.service.telechargerBonPdf(bon.numero);
      final bytes = Uint8List.fromList(octets);

      // Enregistre dans Téléchargements (Android) / Partage (iOS)
      final resultat = await Fichiers.enregistrerDansTelechargements(
        octets,
        'bon_paiement_${bon.numero}.pdf',
      );

      // Ajoute à l'historique local
      await RecuHistoriqueService.ajouter(RecuHistorique(
        numero: bon.numero,
        montant: bon.montant,
        devise: bon.devise,
        dateGeneration: bon.dateGeneration,
        type: widget.estBonDeCaisse ? 'bon' : 'recu',
        referencePaiement: widget.reference,
        affectationIds: widget.affectationIds,
        dateAjout: DateTime.now(),
      ));

      if (!mounted) return;

      if (resultat != null && resultat != 'partagé') {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Bon enregistré dans Téléchargements'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'Voir',
            onPressed: () => PdfViewerScreen.ouvrir(
              context,
              pdfBytes: bytes,
              titre: widget.estBonDeCaisse ? 'Bon de caisse' : 'Reçu de paiement',
              numeroBon: bon.numero,
              montant: bon.montant,
            ),
          ),
        ));
      } else if (resultat == 'partagé') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Partage ouvert : sauvegardez dans Fichiers'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Échec du téléchargement : $e')));
    } finally {
      if (mounted) setState(() => _telechargement = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final estSombre = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: estSombre ? const Color(0xFF0D1420) : const Color(0xFFF6F8FB),
      appBar: AppBar(
        title: Image.asset('assets/images/logo-tachpay.png', height: 30),
        backgroundColor: estSombre ? const Color(0xFF16202E) : Colors.white,
        elevation: 0.5,
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.receipt_long_rounded),
            tooltip: 'Mes reçus',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MesRecusScreen()),
            ),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: 92, height: 92,
              decoration: BoxDecoration(
                  color: widget.estBonDeCaisse ? const Color(0xFFE6F1FB) : const Color(0xFFDFF0D8),
                  shape: BoxShape.circle),
              child: Icon(
                  widget.estBonDeCaisse ? Icons.receipt_long_rounded : Icons.check_rounded,
                  size: 56,
                  color: widget.estBonDeCaisse ? const Color(0xFF12396A) : const Color(0xFF2E7D32)),
            ),
            const SizedBox(height: 18),
            Text(widget.estBonDeCaisse ? 'Votre bon de caisse' : 'Paiement initié',
                style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
                widget.estBonDeCaisse
                    ? 'Présentez-le au guichet et réglez en espèces.'
                    : 'Référence ${widget.reference}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Colors.grey.shade600)),
            const SizedBox(height: 24),

            Container(width: double.infinity, padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                  color: estSombre ? const Color(0xFF1B2534) : Colors.white,
                  borderRadius: BorderRadius.circular(4)),
              child: Column(children: [
                if (_generationBon) const Padding(padding: EdgeInsets.symmetric(vertical: 10),
                    child: CircularProgressIndicator())
                else if (_bons == null || _bons!.isEmpty)
                  Text(_message ??
                          (widget.estBonDeCaisse
                              ? 'Aucun bon n’a pu être émis pour ces frais.'
                              : 'Le bon sera disponible dès la confirmation du paiement.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 14))
                else
                  ..._bons!.map((bon) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.picture_as_pdf_rounded, color: Color(0xFFB71C1C), size: 30),
                        title: Text('Bon ${bon.numero}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(formatMontant(bon.montant, bon.devise)),
                        trailing: _telechargement
                            ? const SizedBox(width: 20, height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.visibility_rounded,
                                        color: AppTheme.info),
                                    tooltip: 'Voir le bon ${bon.numero} en plein écran',
                                    onPressed: () => _voirPdf(bon),
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.download_rounded,
                                        color: AppTheme.accentLisible(context, AppTheme.primary)),
                                    tooltip: 'Télécharger le bon ${bon.numero}',
                                    onPressed: () => _telechargerPdf(bon),
                                  ),
                                ],
                              ),
                      )),
              ]),
            ),

            const SizedBox(height: 28),
            SizedBox(width: double.infinity, height: 50,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.bleuPlein(context),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
                child: const Text('Terminer', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              )),
          ]),
        ),
      ),
    );
  }
}

// ═══ ERREUR ══════════════════════════════════════════════════

class _VueErreur extends StatelessWidget {
  final String message;
  final VoidCallback onReessayer;
  const _VueErreur({required this.message, required this.onReessayer});

  @override
  Widget build(BuildContext context) {
    return Center(child: Padding(padding: const EdgeInsets.all(28),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.cloud_off_rounded, size: 54, color: Colors.grey),
        const SizedBox(height: 14),
        Text(message, textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppTheme.textPrimaryOf(context))),
        const SizedBox(height: 20),
        ElevatedButton(onPressed: onReessayer,
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.bleuPlein(context),
              foregroundColor: Colors.white),
          child: const Text('Réessayer')),
      ])));
  }
}

// formatMontant importé de core/utils/formatters.dart.

// Référence utilisée indirectement (évite l'avertissement d'import inutilisé).
// ignore: unused_element
final _refAppConstants = AppConstants.appName;
