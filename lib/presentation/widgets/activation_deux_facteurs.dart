import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/errors/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/entities/two_factor_setup.dart';
import 'portail_widgets.dart';

/// Activation de la vérification en deux étapes : QR code, premier code, puis
/// code de secours. Sert au compte connecté et à l'activation exigée avant la
/// première connexion.
class ActivationDeuxFacteurs extends StatefulWidget {
  final Future<TwoFactorSetup> Function() demarrer;

  /// Rend le code de secours, affiché une seule fois.
  final Future<String> Function(String code) confirmer;
  final VoidCallback onTermine;

  const ActivationDeuxFacteurs({
    super.key,
    required this.demarrer,
    required this.confirmer,
    required this.onTermine,
  });

  @override
  State<ActivationDeuxFacteurs> createState() => _ActivationDeuxFacteursState();
}

class _ActivationDeuxFacteursState extends State<ActivationDeuxFacteurs> {
  final _code = TextEditingController();
  TwoFactorSetup? _setup;
  String? _codeSecours;
  String? _erreur;
  bool _enCours = false;

  @override
  void initState() {
    super.initState();
    _demarrer();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _executer(Future<void> Function() geste) async {
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    try {
      await geste();
    } on ApiException catch (e) {
      _erreur = e.message;
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  Future<void> _demarrer() =>
      _executer(() async => _setup = await widget.demarrer());

  Future<void> _confirmer() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    await _executer(() async => _codeSecours = await widget.confirmer(code));
  }

  @override
  Widget build(BuildContext context) {
    final setup = _setup;
    final codeSecours = _codeSecours;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_erreur != null) BandeauMessage(message: _erreur!, succes: false),
        if (codeSecours != null) ...[
          CodeDeSecours(code: codeSecours),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: widget.onTermine,
            child: const Text('J\'ai noté mon code'),
          ),
        ] else if (setup == null)
          _enCours
              ? const Center(child: CircularProgressIndicator())
              : ElevatedButton(
                  onPressed: _demarrer,
                  child: const Text('Réessayer'),
                )
        else ...[
          const Text(
            'Scannez ce QR code dans votre application d\'authentification '
            '(Google Authenticator, Authy…), puis saisissez le code à '
            '6 chiffres.',
          ),
          const SizedBox(height: 16),
          Center(child: _QrCode(dataUri: setup.qrCodeImage)),
          const SizedBox(height: 12),
          SelectableText(
            'Clé à saisir à la main : ${setup.secret}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'Code à 6 chiffres'),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: _enCours ? null : _confirmer,
            child: Text(_enCours ? 'Vérification…' : 'Activer'),
          ),
        ],
      ],
    );
  }
}

/// Le code de secours, à recopier : il ne sera plus affiché.
class CodeDeSecours extends StatelessWidget {
  final String code;

  const CodeDeSecours({super.key, required this.code});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Avertissement(
          texte: 'Notez ce code de secours et gardez-le en lieu sûr : il ne '
              'sera plus affiché. Il remplace le code à 6 chiffres si vous '
              'perdez votre téléphone, et ne sert qu\'une fois.',
        ),
        SelectableText(
          code,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimaryOf(context),
          ),
        ),
      ],
    );
  }
}

class _QrCode extends StatelessWidget {
  final String? dataUri;

  const _QrCode({required this.dataUri});

  @override
  Widget build(BuildContext context) {
    const prefixe = 'data:image/png;base64,';
    final uri = dataUri;
    if (uri == null || !uri.startsWith(prefixe)) {
      return const Text('QR code indisponible : saisissez la clé ci-dessous.');
    }
    return Image.memory(
      base64Decode(uri.substring(prefixe.length)),
      width: 180,
      height: 180,
      gaplessPlayback: true,
    );
  }
}
