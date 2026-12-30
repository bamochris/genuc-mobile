import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/models/etudiant/paiement.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/student_provider.dart';
import '../../../widgets/formulaire_dynamique.dart';
import '../../../widgets/portail_widgets.dart';

(String, Color) statutRemboursement(String code) => switch (code) {
      'EN_ATTENTE' => ('En attente', AppTheme.statutOrange),
      'VERIFIE' => ('Vérifié', AppTheme.statutBleu),
      'MOTIF_VALIDE' => ('Motif validé', AppTheme.statutBleu),
      'AUTORISE' => ('Autorisé', AppTheme.statutBleu),
      'EXECUTE' => ('Remboursé', AppTheme.statutVert),
      'REJETE' => ('Rejeté', AppTheme.statutRouge),
      _ => (code.replaceAll('_', ' '), AppTheme.statutNavy),
    };

/// Seul un paiement validé, versé en espèces, et qu'aucune demande en cours ne
/// vise déjà peut être remboursé.
List<Paiement> paiementsRemboursables(
  List<Paiement> paiements,
  List<Fiche> demandes,
) {
  final vises = {
    for (final d in demandes)
      if (!const {'EXECUTE', 'REJETE'}.contains(d.texte('statut')))
        d.texte('paiementId'),
  };
  return paiements
      .where((p) =>
          p.estValide && p.modePaiement == 'ESPECES' && !vises.contains('${p.id}'))
      .toList();
}

class RemboursementScreen extends StatefulWidget {
  const RemboursementScreen({super.key});

  @override
  State<RemboursementScreen> createState() => _RemboursementScreenState();
}

class _RemboursementScreenState extends State<RemboursementScreen> {
  List<Fiche> _demandes = const [];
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

  Future<void> _charger() async {
    final service = context.read<EtudiantAcademiqueService>();
    final paiements = context.read<StudentProvider>();
    final user = context.read<AuthProvider>().user;
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      await paiements.loadSituationFinanciere();
      final reponse =
          await service.remboursements(await service.etudiantIdDe(user));
      if (!mounted) return;
      setState(() {
        _demandes = reponse.liste('demandes');
        _erreur = paiements.error;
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

  Future<void> _demander(List<Paiement> eligibles) async {
    final valeurs = await DialogueFormulaire.ouvrir(
      context,
      titre: 'Demander un remboursement',
      libelleValidation: 'Envoyer la demande',
      champs: [
        ChampFormulaire(
          cle: 'paiementId',
          libelle: 'Paiement concerné',
          type: TypeChamp.liste,
          obligatoire: true,
          options: {
            for (final p in eligibles)
              '${p.id}': '${formatMontant(p.montant, p.devise)}, '
                  '${formatDate(p.datePaiement)}, ${p.reference}',
          },
        ),
        const ChampFormulaire(
          cle: 'motif',
          libelle: 'Motif',
          type: TypeChamp.multiligne,
          obligatoire: true,
          indice: 'Expliquez pourquoi vous demandez ce remboursement.',
        ),
      ],
    );
    if (valeurs == null || !mounted) return;
    final motif = valeurs['motif'].toString().trim();
    if (motif.length < 10) {
      setState(() {
        _message = 'Le motif doit contenir au moins 10 caractères.';
        _messageSucces = false;
      });
      return;
    }

    setState(() => _envoi = true);
    try {
      await context.read<StudentProvider>().demanderRemboursement(
            paiementId: int.parse(valeurs['paiementId'].toString()),
            motif: motif,
          );
      if (!mounted) return;
      setState(() {
        _message = 'Demande envoyée.';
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

  @override
  Widget build(BuildContext context) {
    final eligibles = paiementsRemboursables(
      context.watch<StudentProvider>().historiquePaiements,
      _demandes,
    );

    return PagePortail(
      titre: 'Mes remboursements',
      onRafraichir: _charger,
      boutonPrincipal: _chargement || _erreur != null || eligibles.isEmpty
          ? null
          : ElevatedButton(
              onPressed: _envoi ? null : () => _demander(eligibles),
              child: Text(_envoi ? 'Envoi…' : 'Demander un remboursement'),
            ),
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
            CartePortail(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const EnteteSection(titre: 'Comment ça se passe'),
                  const Text(
                    'Seul un paiement versé en espèces peut être remboursé. La '
                    'caisse vérifie le paiement, le département valide le '
                    'motif, puis l\'administration autorise le remboursement.',
                  ),
                  if (eligibles.isEmpty) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Vous n\'avez aucun paiement remboursable pour le moment.',
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            CartePortail(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const EnteteSection(titre: 'Mes demandes'),
                  if (_demandes.isEmpty)
                    const Text('Vous n\'avez fait aucune demande.'),
                  for (final d in _demandes)
                    LigneListe(
                      titre: formatMontant(
                          d.decimal('montant'), d.texteOuNul('devise')),
                      detail: [
                        'Demandé le ${formatDate(d.texteOuNul('dateDemande'))}',
                        d.texte('paiementReference'),
                        d.texte('motif'),
                      ].where((t) => t.isNotEmpty).join('\n'),
                      droite: statutRemboursement(d.texte('statut')).$1,
                      couleurDroite: statutRemboursement(d.texte('statut')).$2,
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
