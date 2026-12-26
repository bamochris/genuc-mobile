import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Case d'une cote sur 20. Vide = manque de cote ; un zéro s'encode.
class ChampCote extends StatefulWidget {
  final String libelle;
  final double? valeur;
  final bool actif;
  final ValueChanged<double?> onChange;

  const ChampCote({
    super.key,
    required this.libelle,
    required this.valeur,
    required this.onChange,
    this.actif = true,
  });

  @override
  State<ChampCote> createState() => _ChampCoteState();
}

class _ChampCoteState extends State<ChampCote> {
  late final TextEditingController _controleur = TextEditingController(
    text: widget.valeur?.toString() ?? '',
  );
  bool _invalide = false;

  @override
  void dispose() {
    _controleur.dispose();
    super.dispose();
  }

  void _lire(String texte) {
    final valeur = double.tryParse(texte.trim().replaceAll(',', '.'));
    final vide = texte.trim().isEmpty;
    // Une cote hors 0–20 n'est pas transmise : le serveur refuserait tout le
    // lot. La case le dit, sinon l'ancienne valeur resterait sans qu'on le sache.
    final invalide = !vide && (valeur == null || valeur < 0 || valeur > 20);
    if (invalide != _invalide) setState(() => _invalide = invalide);
    if (!invalide) widget.onChange(valeur);
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controleur,
      enabled: widget.actif,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      decoration: InputDecoration(
        labelText: '${widget.libelle} /20',
        errorText: _invalide ? 'De 0 à 20' : null,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
      ),
      onChanged: _lire,
    );
  }
}
