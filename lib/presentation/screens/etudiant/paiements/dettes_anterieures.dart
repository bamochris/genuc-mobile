import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/etudiant/paiement.dart';
import '../../../widgets/portail_widgets.dart';

/// Dettes des années passées, dans « Mes paiements » et dans TachPay.
class DettesAnterieures extends StatelessWidget {
  final List<DetteAnterieure> dettes;

  const DettesAnterieures({super.key, required this.dettes});

  @override
  Widget build(BuildContext context) {
    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EnteteSection(titre: 'Dettes des années passées'),
          Text(
            'Elles ne sont pas comptées dans le reste à payer de cette année et '
            'peuvent retenir vos résultats. Elles ne se paient pas en ligne : '
            'présentez-vous à la caisse de votre établissement.',
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: AppTheme.textSecondaryOf(context),
            ),
          ),
          const SizedBox(height: 8),
          for (final d in dettes)
            LigneDetail(
              libelle: [d.libelle, d.promotion, d.anneeAcademique]
                  .where((t) => t.isNotEmpty)
                  .join(', '),
              valeur: formatMontant(d.reste, d.devise),
            ),
          LigneDetail(
            libelle: 'Total',
            valeur: formatTotaux(dettes.map((d) => (d.reste, d.devise)),
                separateur: '\n'),
          ),
        ],
      ),
    );
  }
}
