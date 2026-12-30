import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/responsive.dart';
import '../../navigation/portail_shell.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/portail_widgets.dart';

/// Accueil des rôles sans portail mobile dédié (caissier, doyen, ministère…).
///
/// Le portail web leur donne des pages complètes ; le mobile n'en transpose
/// aucune. Plutôt qu'un écran vide, ce repli expose ce qui est commun à tout
/// compte — les cours suivis, les notes, les notifications, le profil — et dit
/// franchement que le reste passe par le portail web. C'est ce que faisait
/// déjà l'ancien `HomeScreen`, conservé ici sous la nouvelle navigation.
class AccueilGeneriqueScreen extends StatelessWidget {
  const AccueilGeneriqueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.read<AuthProvider>().user;

    return PagePortail(
      titre: 'Accueil',
      corps: ListView(
        padding: Responsive.margePage(context),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Text(
            user?.nomComplet ?? 'Utilisateur',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            user?.email ?? '',
            style: TextStyle(color: AppTheme.textSecondaryOf(context)),
          ),
          const SizedBox(height: 12),
          CartePortail(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const EnteteSection(titre: 'Accès rapides'),
                for (final (libelle, chemin) in const [
                  ('Notifications', '/notifications'),
                  ('Mon profil', '/etudiant/profil'),
                ])
                  LigneListe(
                    titre: libelle,
                    onTap: () => PortailScope.naviguer(context, chemin),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          CartePortail(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_rounded,
                  size: 18,
                  color: AppTheme.iconAccent(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Les fonctions propres à votre rôle ne sont pas encore '
                    'portées sur mobile : elles restent accessibles depuis le '
                    'portail web.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSecondaryOf(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
