import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fichiers.dart';
import '../../../../data/models/etudiant/cours.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../../data/services/fichiers_prives.dart';
import '../../../providers/student_provider.dart';
import '../../../widgets/etat_widgets.dart';
import '../../../widgets/portail_widgets.dart';

/// Lecture d'une leçon en ligne : texte, vidéo, document, puis leçon suivante.
class LeconScreen extends StatefulWidget {
  final int leconId;
  final Future<void> Function(Lecon) onMarquerComplete;

  const LeconScreen({
    super.key,
    required this.leconId,
    required this.onMarquerComplete,
  });

  @override
  State<LeconScreen> createState() => _LeconScreenState();
}

class _LeconScreenState extends State<LeconScreen> {
  late int _leconId = widget.leconId;
  bool _enCours = false;

  Future<void> _faire(Future<void> Function() action) async {
    setState(() => _enCours = true);
    try {
      await action();
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  Future<void> _ouvrir(String adresse, String titre) => _faire(() => context
      .read<EtudiantAcademiqueService>()
      .ouvrirRessource(adresse, nomPropose: titre));

  @override
  Widget build(BuildContext context) {
    // Relu du fournisseur : la leçon marquée terminée se met à jour ici aussi.
    final lecons =
        context.watch<StudentProvider>().coursDetail?.lecons ?? const <Lecon>[];
    final i = lecons.indexWhere((l) => l.id == _leconId);
    if (i < 0) {
      return const PagePortail(
        titre: 'Leçon',
        corps: EtatVide(
          icon: Icons.menu_book_rounded,
          titre: 'Leçon indisponible',
        ),
      );
    }
    final lecon = lecons[i];
    final html = (lecon.contenuHtml ?? '').trim();
    final video = [lecon.videoExterneUrl, lecon.videoUrl]
        .whereType<String>()
        .where((u) => u.trim().isNotEmpty)
        .firstOrNull;
    final document = (lecon.documentUrl ?? '').trim();
    final discret =
        TextStyle(fontSize: 14, color: AppTheme.textSecondaryOf(context));

    return PagePortail(
      titre: 'Leçon ${i + 1} sur ${lecons.length}',
      boutonPrincipal: lecon.ouverte && !lecon.estComplete && !lecon.estVide
          ? ElevatedButton(
              onPressed: _enCours
                  ? null
                  : () => _faire(() => widget.onMarquerComplete(lecon)),
              child: const Text('J\'ai terminé cette leçon'),
            )
          : null,
      corps: ListView(
        key: ValueKey(lecon.id),
        padding: const EdgeInsets.all(16),
        children: [
          Text(lecon.titre, style: Theme.of(context).textTheme.titleLarge),
          if (lecon.dureeAffichee.isNotEmpty || lecon.estComplete)
            Text(
              [lecon.dureeAffichee, if (lecon.estComplete) 'Terminée']
                  .where((t) => t.isNotEmpty)
                  .join(', '),
              style: discret,
            ),
          const SizedBox(height: 12),
          if (!lecon.ouverte)
            const Avertissement(
              texte: 'Votre enseignant n\'a pas encore ouvert cette leçon. Vous '
                  'pouvez la lire en avance ; elle ne compte pas dans votre '
                  'progression.',
            ),
          if ((lecon.description ?? '').isNotEmpty) ...[
            Text(lecon.description!, style: const TextStyle(fontSize: 15)),
            const SizedBox(height: 12),
          ],
          if (html.isNotEmpty) ...[
            HtmlWidget(
              html,
              textStyle: TextStyle(
                fontSize: 16,
                height: 1.5,
                color: AppTheme.textPrimaryOf(context),
              ),
              onTapUrl: (url) async =>
                  url.startsWith(RegExp('https?://')) &&
                  await Fichiers.ouvrirLien(url),
            ),
            const SizedBox(height: 16),
          ],
          if (video != null) ...[
            OutlinedButton(
              onPressed: _enCours ? null : () => _ouvrir(video, lecon.titre),
              child: const Text('Regarder la vidéo'),
            ),
            const SizedBox(height: 10),
          ],
          if (document.isNotEmpty) ...[
            OutlinedButton(
              onPressed: _enCours ? null : () => _ouvrir(document, lecon.titre),
              child: const Text('Ouvrir le document'),
            ),
            const SizedBox(height: 10),
          ],
          if (lecon.type == 'QUIZ')
            Text(
              'Les quiz en ligne ne sont pas encore ouverts sur cette '
              'plateforme. Rapprochez-vous de votre enseignant.',
              style: discret,
            )
          else if (lecon.estVide)
            Text(
              'Votre enseignant n\'a pas encore déposé le contenu de cette leçon.',
              style: discret,
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: i == 0
                      ? null
                      : () => setState(() => _leconId = lecons[i - 1].id),
                  child: const Text('Précédente'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: i == lecons.length - 1
                      ? null
                      : () => setState(() => _leconId = lecons[i + 1].id),
                  child: const Text('Suivante'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
