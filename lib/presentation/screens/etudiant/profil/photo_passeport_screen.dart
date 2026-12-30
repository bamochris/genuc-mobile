import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/services/etudiant_academique_service.dart';
import '../../../widgets/portail_widgets.dart';

/// Dépôt de la photo passeport, celle de la carte d'étudiant.
///
/// Le serveur la contrôle à l'envoi (visage, fond, lunettes…) : les exemples
/// ci-dessous sont les motifs de refus de ce contrôle.
class PhotoPasseportScreen extends StatefulWidget {
  const PhotoPasseportScreen({super.key});

  @override
  State<PhotoPasseportScreen> createState() => _PhotoPasseportScreenState();
}

class _PhotoPasseportScreenState extends State<PhotoPasseportScreen> {
  static const _exemples = [
    ('Accepté : fond clair et uni, visage de face et dégagé', [
      ('homme-blanc', 'Fond blanc'),
      ('femme-bleu', 'Fond bleu clair'),
      ('homme-gris', 'Fond gris clair'),
      ('femme-creme', 'Cheveux longs dégagés'),
    ]),
    ('Refusé à cause de l\'arrière-plan', [
      ('fond-sombre', 'Fond sombre'),
      ('mur-briques', 'Mur de briques'),
      ('grillage', 'Objets derrière vous'),
      ('dehors', 'Dehors'),
    ]),
    ('Refusé à cause du visage', [
      ('lunettes', 'Lunettes'),
      ('lunettes-soleil', 'Lunettes de soleil'),
      ('cheveux', 'Cheveux sur le visage'),
      ('masque', 'Masque'),
      ('visage-cache', 'Visage caché'),
      ('chapeau', 'Chapeau'),
      ('tete-penchee', 'Tête penchée'),
      ('trop-loin', 'Trop loin'),
      ('plusieurs', 'Plusieurs personnes'),
      ('floue', 'Photo floue'),
    ]),
  ];

  Uint8List? _image;
  XFile? _choisie;
  bool _envoi = false;
  String? _message;
  bool _succes = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _chargerActuelle());
  }

  Future<void> _chargerActuelle() async {
    try {
      final octets =
          await context.read<EtudiantAcademiqueService>().photoPasseport();
      if (!mounted || octets == null || _choisie != null) return;
      setState(() => _image = Uint8List.fromList(octets));
    } on ApiException {
      // L'aperçu manque, le dépôt reste possible.
    }
  }

  Future<void> _choisir(ImageSource source) async {
    try {
      // Réduite sur le téléphone : le serveur refuse au-delà de 5 Mo.
      final photo = await ImagePicker().pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 1600,
        maxHeight: 2000,
        imageQuality: 90,
      );
      if (photo == null) return;
      final octets = await photo.readAsBytes();
      if (!mounted) return;
      setState(() {
        _choisie = photo;
        _image = octets;
        _message = null;
      });
    } catch (_) {
      _dire('La photo n\'a pas pu être lue. Vérifiez que GENUC a accès à la '
          'caméra et à vos photos dans les réglages du téléphone.');
    }
  }

  Future<void> _enregistrer() async {
    final photo = _choisie!;
    setState(() {
      _envoi = true;
      _message = null;
    });
    try {
      await context
          .read<EtudiantAcademiqueService>()
          .deposerPhotoPasseport(photo.path, photo.name);
      if (mounted) _choisie = null;
      _dire('Photo enregistrée.', succes: true);
    } on ApiException catch (e) {
      _dire(e.message);
    } finally {
      if (mounted) setState(() => _envoi = false);
    }
  }

  void _dire(String message, {bool succes = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _succes = succes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final discret =
        TextStyle(fontSize: 14, color: AppTheme.textSecondaryOf(context));

    return PagePortail(
      titre: 'Photo passeport',
      boutonPrincipal: _choisie == null
          ? null
          : ElevatedButton(
              onPressed: _envoi ? null : _enregistrer,
              child: Text(_envoi
                  ? 'Contrôle et enregistrement…'
                  : 'Enregistrer la photo'),
            ),
      corps: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_message != null)
            BandeauMessage(
              message: _message!,
              succes: _succes,
              onFermer: () => setState(() => _message = null),
            ),
          const Text(
            'C\'est la photo de votre carte d\'étudiant. Prenez-la de face, '
            'seul, sans lunettes, le visage bien dégagé, devant un mur blanc ou '
            'clair, avec un bon éclairage. Elle est contrôlée à l\'envoi.',
            style: TextStyle(fontSize: 15, height: 1.4),
          ),
          const SizedBox(height: 16),
          Center(
            child: Container(
              width: 140,
              height: 180,
              decoration: BoxDecoration(
                border: Border.all(color: AppTheme.borderOf(context)),
                borderRadius: BorderRadius.circular(4),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: _image == null
                  ? Text('Aucune photo', style: discret)
                  : Image.memory(
                      _image!,
                      width: 140,
                      height: 180,
                      fit: BoxFit.cover,
                      semanticLabel: 'Votre photo passeport',
                      errorBuilder: (_, _, _) =>
                          Text('Photo illisible', style: discret),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _envoi ? null : () => _choisir(ImageSource.camera),
                  child: const Text('Prendre'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed:
                      _envoi ? null : () => _choisir(ImageSource.gallery),
                  child: const Text('Choisir'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const EnteteSection(titre: 'Quelle photo sera acceptée ?'),
          for (final (titre, photos) in _exemples) ...[
            const SizedBox(height: 8),
            Text(titre,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final (fichier, legende) in photos)
                  SizedBox(
                    width: 96,
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.asset(
                            'assets/images/photo-passeport/$fichier.jpg',
                            width: 96,
                            height: 123,
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(legende,
                            textAlign: TextAlign.center,
                            style: discret.copyWith(fontSize: 13)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Photos d\'illustration, recadrées : StockSnap (CC0) ; '
            'TriggerHappyDave, Richard\'s Photography San Antonio et cuongvnd '
            'sur Flickr (CC BY 2.0).',
            style: discret.copyWith(fontSize: 13),
          ),
        ],
      ),
    );
  }
}
