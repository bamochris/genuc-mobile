import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../data/services/appel_api.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../navigation/portail_shell.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/portail_widgets.dart';

/// Réinscription : l'étudiant n'a aucune demande à remplir. L'établissement
/// fait le passage de classe, le paiement du frais d'inscription confirme.
class ReinscriptionScreen extends StatefulWidget {
  const ReinscriptionScreen({super.key});

  @override
  State<ReinscriptionScreen> createState() => _ReinscriptionScreenState();
}

class _ReinscriptionScreenState extends State<ReinscriptionScreen> {
  Fiche _etat = const Fiche({});
  bool _chargement = true;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    final id = context.read<AuthProvider>().user?.inscriptionId ?? '';
    setState(() {
      _chargement = true;
      _erreur = null;
    });
    try {
      final etat =
          await context.read<EtudiantAcademiqueService>().reinscription(id);
      if (!mounted) return;
      setState(() {
        _etat = etat;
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

  (String, String) get _textes {
    final classe = classeTexte(_etat.texte('promotion'), _etat.texte('filiere'));
    final annee = _etat.texte('annee');
    final passage = 'Vous passez en $classe, année $annee';
    return switch (_etat.texte('etat')) {
      'REINSCRIT' => (
          'Vous êtes réinscrit en $classe',
          'Année académique $annee. Votre frais d\'inscription est réglé, '
              'vous n\'avez plus rien à faire.',
        ),
      'A_PAYER' => (
          passage,
          'Payez votre frais d\'inscription : votre réinscription sera '
              'confirmée dès que la somme sera entièrement réglée. Aucun '
              'document ne vous est demandé.',
        ),
      'FRAIS_A_FIXER' => (
          passage,
          'Votre établissement n\'a pas encore fixé le frais d\'inscription '
              'de cette année. Revenez dès qu\'il sera publié.',
        ),
      _ => (
          'Votre réinscription n\'est pas encore ouverte',
          'Vous êtes en $classe, année $annee. Elle s\'ouvrira après la '
              'publication de vos résultats, quand l\'établissement aura fait '
              'le passage de classe.',
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (titre, texte) = _textes;
    final aPayer = _etat.texte('etat') == 'A_PAYER';

    return PagePortail(
      titre: 'Réinscription',
      onRafraichir: _charger,
      boutonPrincipal: aPayer && !_chargement
          ? ElevatedButton(
              onPressed: () => PortailScope.naviguer(context, '/etudiant/frais'),
              child: const Text('Payer mon frais d\'inscription'),
            )
          : null,
      corps: EtatRequete(
        chargement: _chargement,
        erreur: _erreur,
        vide: false,
        onReessayer: _charger,
        enfant: ListView(
          padding: Responsive.margePage(context),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            CartePortail(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titre, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(texte),
                  if (aPayer)
                    for (final f in _etat.liste('frais'))
                      LigneListe(
                        titre: f.texte('libelle', defaut: 'Frais d\'inscription'),
                        detail: 'Reste sur '
                            '${formatMontant(f.decimal('montant'), f.texteOuNul('devise'))}',
                        droite: formatMontant(
                            f.decimal('reste'), f.texteOuNul('devise')),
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
