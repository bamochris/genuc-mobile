import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/activation_deux_facteurs.dart';
import 'mot_de_passe_oublie_screen.dart';
import 'premiere_connexion_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifiantController = TextEditingController();
  final _passwordController = TextEditingController();
  final _mfaController = TextEditingController();

  bool _obscurePassword = true;
  int _carouselIndex = 0;
  Timer? _carouselTimer;

  static const _carouselImages = [
    'assets/images/university/HECEME.png',
    'assets/images/university/dash.jpg',
    'assets/images/university/upn-rectorat.jpg',
    'assets/images/university/upn.jpg',
    'assets/images/university/unikinv.jpg',
    'assets/images/university/hecarbre.jpg',
    'assets/images/university/heccour.jpg',
    'assets/images/university/UNILUpaysage.jpg',
  ];

  @override
  void initState() {
    super.initState();
    _carouselTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted) {
        setState(() {
          _carouselIndex = (_carouselIndex + 1) % _carouselImages.length;
        });
      }
    });
  }

  @override
  void dispose() {
    _carouselTimer?.cancel();
    _identifiantController.dispose();
    _passwordController.dispose();
    _mfaController.dispose();
    super.dispose();
  }

  Future<void> _ouvrirPremiereConnexion() async {
    final matricule = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PremiereConnexionScreen()),
    );
    if (matricule != null && mounted) {
      _identifiantController.text = matricule;
      _passwordController.clear();
    }
  }

  Future<void> _submitLogin() async {
    if (!_formKey.currentState!.validate()) return;

    final authProvider = context.read<AuthProvider>();
    await authProvider.login(
      identifiant: _identifiantController.text.trim(),
      password: _passwordController.text,
    );

    if (!mounted) return;

    // Succès : `_RacineAuthentifiee` bascule seule sur le portail.
    // Second facteur requis : le formulaire de code s'affiche.
    // Échec : on remonte le message renvoyé par le backend.
    final error = authProvider.error;
    if (error != null && !authProvider.mfaRequired) {
      _afficherErreur(error);
    }
  }

  Future<void> _submitMfa() async {
    final code = _mfaController.text.trim();
    if (code.isEmpty) return;

    final authProvider = context.read<AuthProvider>();
    final ok = await authProvider.verifyMfa(code);

    if (!mounted || ok || authProvider.enrolementRequis) return;
    _afficherErreur(authProvider.error ?? 'Code invalide');
  }

  void _afficherErreur(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: AppTheme.error,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isWideScreen = MediaQuery.of(context).size.width > 900;
    return Scaffold(
      body: isWideScreen
          ? Row(
              children: [
                Expanded(flex: 5, child: _bandeMarque()),
                Expanded(flex: 4, child: _formulaire()),
              ],
            )
          : Column(
              children: [
                Expanded(flex: 2, child: _bandeMarque()),
                Expanded(flex: 4, child: _formulaire()),
              ],
            ),
    );
  }

  Widget _bandeMarque() {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: AppTheme.primary),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 900),
          child: Image.asset(
            _carouselImages[_carouselIndex],
            key: ValueKey(_carouselIndex),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
        // Voile marine uni : la photo reste devinée, le texte reste lisible.
        const ColoredBox(color: Color(0xD90B1F4A)),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Image.asset(
                    'assets/images/logo-genuc.png',
                    height: 72,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'GENUC',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const Text(
                    'Gestion Numérique des Universités du Congo',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _formulaire() {
    final auth = context.watch<AuthProvider>();
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: auth.enrolementRequis
                ? _buildEnrolement(auth)
                : auth.mfaRequired
                    ? _buildMfaForm()
                    : _buildCredentialsForm(),
          ),
        ),
      ),
    );
  }

  Widget _buildEnrolement(AuthProvider auth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Votre compte exige la vérification en deux étapes',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        ActivationDeuxFacteurs(
          demarrer: auth.demarrerEnrolement2fa,
          confirmer: auth.confirmerEnrolement2fa,
          onTermine: _retourConnexion,
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: _retourConnexion,
          child: const Text('Retour à la connexion'),
        ),
      ],
    );
  }

  void _retourConnexion() {
    _mfaController.clear();
    context.read<AuthProvider>().annulerMfa();
  }

  Widget _buildCredentialsForm() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _identifiantController,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Email ou matricule',
              prefixIcon: Icon(Icons.person_rounded),
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Veuillez saisir votre email ou matricule';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submitLogin(),
            decoration: InputDecoration(
              labelText: 'Mot de passe',
              prefixIcon: const Icon(Icons.lock_rounded),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                ),
                tooltip: _obscurePassword
                    ? 'Afficher le mot de passe'
                    : 'Masquer le mot de passe',
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Veuillez saisir votre mot de passe';
              }
              // Aucune longueur exigée à la connexion : un étudiant peut avoir
              // un mot de passe de 6 caractères (serveur, 21/12/2026).
              return null;
            },
          ),
          const SizedBox(height: 20),
          _BoutonPrincipal(label: 'Se connecter', onPressed: _submitLogin),
          const SizedBox(height: 8),
          // Dossier repris des registres : compte créé fermé, sans lien
          // d'activation. Même entrée que « Première connexion » du web.
          TextButton(
            onPressed: _ouvrirPremiereConnexion,
            child: const Text('Première connexion ? Activer mon compte'),
          ),
          // Même entrée que « Mot de passe oublié » du web : un lien part à
          // l'adresse du compte, rien ne change avant son ouverture.
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const MotDePasseOublieScreen()),
            ),
            child: const Text('Mot de passe oublié ?'),
          ),
        ],
      ),
    );
  }

  Widget _buildMfaForm() {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Vérification en deux étapes',
          textAlign: TextAlign.center,
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          'Entrez le code à 6 chiffres de votre application d\'authentification, '
          'ou votre code de secours.',
          textAlign: TextAlign.center,
          style: textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _mfaController,
          keyboardType: TextInputType.visiblePassword,
          autocorrect: false,
          textAlign: TextAlign.center,
          autofocus: true,
          maxLength: 25,
          onSubmitted: (_) => _submitMfa(),
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
          decoration: const InputDecoration(
            labelText: 'Code de vérification',
            prefixIcon: Icon(Icons.security_rounded),
            counterText: '',
          ),
        ),
        const SizedBox(height: 20),
        _BoutonPrincipal(label: 'Vérifier', onPressed: _submitMfa),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _retourConnexion,
          child: const Text('Retour à la connexion'),
        ),
      ],
    );
  }
}

class _BoutonPrincipal extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _BoutonPrincipal({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final isLoading = context.select<AuthProvider, bool>((p) => p.isLoading);

    return ElevatedButton(
      onPressed: isLoading ? null : onPressed,
      child: Text(isLoading ? 'Vérification…' : label),
    );
  }
}
