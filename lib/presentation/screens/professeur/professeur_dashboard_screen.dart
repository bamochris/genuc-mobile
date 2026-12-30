import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/errors/api_exception.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/calendrier_academique.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/responsive.dart';
import '../../../data/models/professeur/professeur_models.dart';
import '../../../data/services/appel_api.dart';
import '../../../data/services/commun_service.dart';
import '../../../domain/entities/user.dart';
import '../../config/destinations.dart';
import '../../navigation/portail_shell.dart';
import '../../providers/professeur_provider.dart';
import '../../widgets/portail_widgets.dart';

/// Accueil du professeur : ses séances du jour, ses chiffres, ce qu'il doit
/// traiter.
class ProfesseurDashboardScreen extends StatefulWidget {
  final User user;

  const ProfesseurDashboardScreen({super.key, required this.user});

  @override
  State<ProfesseurDashboardScreen> createState() =>
      _ProfesseurDashboardScreenState();
}

class _ProfesseurDashboardScreenState extends State<ProfesseurDashboardScreen> {
  Fiche _calendrier = const Fiche({});

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _charger());
  }

  Future<void> _charger() async {
    final professeurId = widget.user.id ?? '';
    if (professeurId.isEmpty) return;
    final commun = context.read<CommunService>();
    await context.read<ProfesseurProvider>().loadDashboard(professeurId);
    try {
      final calendrier = await commun.calendrier();
      if (mounted) setState(() => _calendrier = calendrier);
    } on ApiException {
      // Sans calendrier, l'accueil affiche les séances sans annoncer de congé.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ProfesseurProvider>();

    return PagePortail(
      titre: 'Accueil',
      onRafraichir: _charger,
      corps: EtatRequete(
        chargement: p.isLoading,
        erreur: p.error,
        vide: false,
        onReessayer: _charger,
        enfant: ListView(
          padding: Responsive.margePage(context),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            Text(
              widget.user.nomComplet ?? 'Professeur',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              formatDateObjet(DateTime.now()),
              style: TextStyle(
                fontSize: 15,
                color: AppTheme.textSecondaryOf(context),
              ),
            ),
            const SizedBox(height: 12),
            _seances(context, p.scheduleToday),
            const SizedBox(height: 12),
            RangeeKpi(
              tuiles: [
                TuileKpi(
                  libelle: 'Cours',
                  valeur: '${p.stats?.totalCours ?? '–'}',
                  onTap: () =>
                      PortailScope.naviguer(context, '/professeur/mes-cours'),
                ),
                TuileKpi(
                  libelle: 'Étudiants',
                  valeur: '${p.stats?.totalEtudiants ?? '–'}',
                  onTap: () => PortailScope.naviguer(
                      context, '/professeur/mes-etudiants'),
                ),
                TuileKpi(
                  libelle: 'Copies à corriger',
                  valeur: '${p.stats?.notesACorriger ?? '–'}',
                  onTap: () => PortailScope.naviguer(
                      context, '/professeur/mes-cours/travaux'),
                ),
                TuileKpi(
                  libelle: 'Taux de présence',
                  // Aucune présence relevée n'est pas « 0 % de présents ».
                  valeur: (p.presences?.total ?? 0) == 0
                      ? '–'
                      : '${p.stats?.tauxPresence ?? 0} %',
                  onTap: () => PortailScope.naviguer(
                      context, '/professeur/presences/statistiques'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _aTraiter(context, p.alertes),
          ],
        ),
      ),
    );
  }

  Widget _seances(BuildContext context, List<SeanceProfesseur> seances) {
    final suspension = suspensionDuJour(_calendrier, DateTime.now());
    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EnteteSection(titre: 'Séances d\'aujourd\'hui'),
          if (seances.isEmpty)
            Text(suspension == null
                ? 'Aucune séance prévue aujourd\'hui.'
                : 'Pas de cours aujourd\'hui : $suspension.')
          else ...[
            for (final s in seances)
              LigneListe(
                heure: s.heureDebut,
                titre: s.titre,
                detail: [
                  s.promotionLibelle ?? '',
                  s.vacationNom ?? '',
                  s.salle.isEmpty ? 'salle à définir' : s.salle,
                ].where((t) => t.isNotEmpty).join(', '),
                droite: s.estEnCours || s.estTermine ? s.libelleStatut : null,
              ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => PortailScope.naviguer(
                    context, '/professeur/presences/smart'),
                child: const Text('Ouvrir la présence'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _aTraiter(BuildContext context, List<AlerteProfesseur> alertes) {
    return CartePortail(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EnteteSection(titre: 'À traiter'),
          if (alertes.isEmpty) const Text('Rien à traiter pour le moment.'),
          for (final a in alertes)
            LigneListe(
              titre: a.titre,
              detail: [a.message, a.date].where((t) => t.isNotEmpty).join('\n'),
              droite: a.estUrgente ? 'Urgent' : null,
              couleurDroite: AppTheme.statutOrange,
              onTap: MenuPortail.destination(a.lien) != null
                  ? () => PortailScope.naviguer(context, a.lien)
                  : null,
            ),
        ],
      ),
    );
  }
}
