import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/errors/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../providers/auth_provider.dart';
import '../../../widgets/activation_deux_facteurs.dart';
import '../../../widgets/genuc_scaffold.dart';
import '../../../widgets/portail_widgets.dart';

/// Écran des paramètres de sécurité
class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _showCurrentPassword = false;
  bool _showNewPassword = false;
  bool _showConfirmPassword = false;
  bool _isLoading = false;
  String? _errorMessage;
  String? _successMessage;

  /// `true`/`false` une fois le statut chargé, `null` tant qu'il est inconnu.
  bool? _twoFactorEnabled;

  /// Le rôle impose la 2FA : le serveur refuserait de la désactiver.
  bool _obligatoire = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _chargerStatut2fa());
  }

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _chargerStatut2fa() async {
    try {
      final statut = await context.read<AuthProvider>().statut2fa();
      if (mounted) {
        setState(() {
          _twoFactorEnabled = statut.active;
          _obligatoire = statut.obligatoire;
        });
      }
    } catch (_) {
      // Statut indisponible (hors ligne, session expirée…) : la tuile reste
      // visible et un appui relancera le chargement.
      if (mounted) setState(() => _twoFactorEnabled = null);
    }
  }

  String get _sousTitre2fa {
    switch (_twoFactorEnabled) {
      case null:
        return 'État indisponible : appuyez pour réessayer';
      case true:
        return 'Activée : un code est exigé à chaque connexion';
      case false:
        return 'Désactivée : appuyez pour l\'activer';
    }
  }

  void _onTap2fa() {
    final actif = _twoFactorEnabled;
    if (actif == null) {
      _chargerStatut2fa();
    } else if (actif) {
      if (!_obligatoire) _ouvrirDesactivation2fa();
    } else {
      _ouvrirActivation2fa();
    }
  }

  Future<void> _ouvrirActivation2fa() async {
    final activee = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Activer la 2FA'),
        content: ActivationDeuxFacteurs(
          demarrer: context.read<AuthProvider>().demarrerActivation2fa,
          confirmer: (code) async {
            final auth = context.read<AuthProvider>();
            final secours = await auth.confirmerActivation2fa(code);
            // Active dès maintenant, même si le dialogue est fermé sans
            // confirmer la lecture du code de secours.
            if (mounted) setState(() => _twoFactorEnabled = true);
            return secours;
          },
          onTermine: () => Navigator.of(ctx).pop(true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
    if (activee == true && mounted) {
      setState(() => _twoFactorEnabled = true);
      _showSuccessSnackBar('2FA activée : un code sera exigé à chaque connexion');
    }
  }

  Future<void> _ouvrirDesactivation2fa() async {
    final auth = context.read<AuthProvider>();
    final fait = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogueCode(
        titre: 'Désactiver la 2FA',
        action: 'Désactiver',
        executer: (code) async {
          await auth.desactiver2fa(code);
          return null;
        },
      ),
    );
    if (fait == true && mounted) {
      setState(() => _twoFactorEnabled = false);
      _showSuccessSnackBar('2FA désactivée');
    }
  }

  Future<void> _renouvelerCodeSecours() async {
    final auth = context.read<AuthProvider>();
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogueCode(
        titre: 'Nouveau code de secours',
        action: 'Obtenir un nouveau code',
        executer: auth.renouvelerCodeSecours,
      ),
    );
  }

  Future<void> _changerMotDePasse() async {
    if (_currentPasswordController.text.isEmpty ||
        _newPasswordController.text.isEmpty ||
        _confirmPasswordController.text.isEmpty) {
      setState(() {
        _errorMessage = 'Veuillez remplir tous les champs';
      });
      return;
    }

    if (_newPasswordController.text != _confirmPasswordController.text) {
      setState(() {
        _errorMessage = 'Les nouveaux mots de passe ne correspondent pas';
      });
      return;
    }

    final minimum = _estEtudiant(context) ? 6 : 8;
    if (_newPasswordController.text.length < minimum) {
      setState(() {
        _errorMessage = 'Le mot de passe doit contenir au moins $minimum caractères';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _successMessage = null;
    });

    try {
      // POST /api/auth/changer-mot-de-passe : le backend applique la
      // politique (étudiant : 6 caractères ; autres comptes : 8 caractères,
      // majuscule, minuscule, caractère spécial) et révoque les autres sessions.
      await context.read<AuthProvider>().changerMotDePasse(
            ancien: _currentPasswordController.text,
            nouveau: _newPasswordController.text,
          );

      if (mounted) {
        setState(() {
          _successMessage =
              'Mot de passe modifié. Vos autres sessions ont été déconnectées.';
          _isLoading = false;
        });

        _currentPasswordController.clear();
        _newPasswordController.clear();
        _confirmPasswordController.clear();

        _showSuccessSnackBar(_successMessage!);
      }
    } on ApiException catch (e) {
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
      _showErrorSnackBar(e.message);
    } catch (e) {
      setState(() {
        _errorMessage = 'Erreur lors du changement de mot de passe : ${e.runtimeType}';
        _isLoading = false;
      });
      _showErrorSnackBar(_errorMessage!);
    }
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.accent, // confirmation : bleu, jamais vert
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GenucScaffold(
      appBar: AppBar(
        title: const Text('Paramètres de sécurité'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_errorMessage != null)
            BandeauMessage(message: _errorMessage!, succes: false),
          if (_successMessage != null)
            BandeauMessage(message: _successMessage!),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'Changer le mot de passe',
            icon: Icons.lock_rounded,
            children: [
              _ChampMotDePasse(
                controller: _currentPasswordController,
                label: 'Mot de passe actuel',
                showPassword: _showCurrentPassword,
                onToggle: () {
                  setState(() {
                    _showCurrentPassword = !_showCurrentPassword;
                  });
                },
              ),
              const SizedBox(height: 16),
              _ChampMotDePasse(
                controller: _newPasswordController,
                label: 'Nouveau mot de passe',
                showPassword: _showNewPassword,
                onToggle: () {
                  setState(() {
                    _showNewPassword = !_showNewPassword;
                  });
                },
              ),
              const SizedBox(height: 16),
              _ChampMotDePasse(
                controller: _confirmPasswordController,
                label: 'Confirmer le nouveau mot de passe',
                showPassword: _showConfirmPassword,
                onToggle: () {
                  setState(() {
                    _showConfirmPassword = !_showConfirmPassword;
                  });
                },
              ),
              const SizedBox(height: 24),
              _CriteriaMotDePasse(
                password: _newPasswordController.text,
                etudiant: _estEtudiant(context),
              ),
              const SizedBox(height: 24),
              _BoutonAction(
                label: 'Changer le mot de passe',
                isLoading: _isLoading,
                onPressed: _changerMotDePasse,
              ),
            ],
          ),
          const SizedBox(height: 24),
          _SectionCard(
            title: 'Authentification à deux facteurs',
            icon: Icons.security_rounded,
            children: [
              _TwoFactorTile(
                title: '2FA par application',
                subtitle: _sousTitre2fa,
                isActive: _twoFactorEnabled == true,
                onTap: _onTap2fa,
              ),
              if (_twoFactorEnabled == true)
                TextButton(
                  onPressed: _renouvelerCodeSecours,
                  child: const Text('Obtenir un nouveau code de secours'),
                ),
              const SizedBox(height: 12),
              Text(
                'Un code à 6 chiffres généré par une application '
                'd\'authentification (Google Authenticator, Authy…) sera '
                'exigé à chaque connexion.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppTheme.textSecondaryOf(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Demande le code de l'application avant un geste sur la 2FA. Le code de
/// secours rendu par [executer], s'il y en a un, s'affiche avant de fermer.
class _DialogueCode extends StatefulWidget {
  final String titre;
  final String action;
  final Future<String?> Function(String code) executer;

  const _DialogueCode({
    required this.titre,
    required this.action,
    required this.executer,
  });

  @override
  State<_DialogueCode> createState() => _DialogueCodeState();
}

class _DialogueCodeState extends State<_DialogueCode> {
  final _code = TextEditingController();
  String? _erreur;
  String? _codeSecours;
  bool _enCours = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    try {
      final secours = await widget.executer(code);
      if (!mounted) return;
      if (secours == null) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _codeSecours = secours);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final secours = _codeSecours;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.titre),
      content: secours != null
          ? CodeDeSecours(code: secours)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_erreur != null)
                  BandeauMessage(message: _erreur!, succes: false),
                const Text('Saisissez le code actuel de votre application '
                    'd\'authentification.'),
                const SizedBox(height: 16),
                TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration:
                      const InputDecoration(labelText: 'Code à 6 chiffres'),
                ),
              ],
            ),
      actions: secours != null
          ? [
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('J\'ai noté mon code'),
              ),
            ]
          : [
              TextButton(
                onPressed:
                    _enCours ? null : () => Navigator.of(context).pop(false),
                child: const Text('Annuler'),
              ),
              TextButton(
                onPressed: _enCours ? null : _valider,
                child: Text(widget.action),
              ),
            ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: AppTheme.borderOf(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon,
                  color: AppTheme.accentGraphique(context, AppTheme.primary)),
              const SizedBox(width: 12),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }
}

class _ChampMotDePasse extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool showPassword;
  final VoidCallback onToggle;

  const _ChampMotDePasse({
    required this.controller,
    required this.label,
    required this.showPassword,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: !showPassword,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: IconButton(
          icon: Icon(showPassword
              ? Icons.visibility_off_rounded
              : Icons.visibility_rounded),
          tooltip: showPassword
              ? 'Masquer le mot de passe'
              : 'Afficher le mot de passe',
          onPressed: onToggle,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
        ),
        filled: true,
        fillColor: Theme.of(context).brightness == Brightness.dark
            ? Colors.grey[800]
            : Colors.grey[100],
      ),
    );
  }
}

/// Étudiant : 6 caractères, sans autre exigence (règle du serveur depuis le
/// 21/12/2026). L'écran sert aussi au professeur, qui garde la règle complète.
bool _estEtudiant(BuildContext context) {
  final role = context.read<AuthProvider>().user?.role?.toUpperCase();
  return role == 'ETUDIANT' || role == 'STUDENT';
}

class _CriteriaMotDePasse extends StatelessWidget {
  final String password;
  final bool etudiant;

  const _CriteriaMotDePasse({required this.password, this.etudiant = false});

  @override
  Widget build(BuildContext context) {
    if (etudiant) {
      return _CritereItem(
        label: 'Au moins 6 caractères',
        isValid: password.length >= 6,
      );
    }
    final hasMinLength = password.length >= 8;
    final hasUppercase = password.contains(RegExp(r'[A-Z]'));
    final hasLowercase = password.contains(RegExp(r'[a-z]'));
    final hasSpecialChars = password.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Critères du mot de passe:',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        _CritereItem(
          label: 'Au moins 8 caractères',
          isValid: hasMinLength,
        ),
        _CritereItem(
          label: 'Une lettre majuscule',
          isValid: hasUppercase,
        ),
        _CritereItem(
          label: 'Une lettre minuscule',
          isValid: hasLowercase,
        ),
        _CritereItem(
          label: 'Un caractère spécial',
          isValid: hasSpecialChars,
        ),
      ],
    );
  }
}

class _CritereItem extends StatelessWidget {
  final String label;
  final bool isValid;

  const _CritereItem({
    required this.label,
    required this.isValid,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            isValid ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
            size: 16,
            color: isValid ? AppTheme.success : AppTheme.textSecondaryOf(context),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: isValid ? AppTheme.success : AppTheme.textSecondaryOf(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoutonAction extends StatelessWidget {
  final String label;
  final bool isLoading;
  final VoidCallback onPressed;

  const _BoutonAction({
    required this.label,
    required this.isLoading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          // Fond laissé au thème : cf. les deux boutons « Réessayer ».
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        child: isLoading
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
      ),
    );
  }
}

class _TwoFactorTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isActive;
  final VoidCallback onTap;

  const _TwoFactorTile({
    required this.title,
    required this.subtitle,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isActive
              ? AppTheme.success.withValues(alpha: 0.1)
              : AppTheme.borderOf(context).withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: isActive ? AppTheme.success : AppTheme.borderOf(context),
          ),
        ),
        child: Row(
          children: [
            Icon(
              isActive ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              color: isActive ? AppTheme.success : AppTheme.textSecondaryOf(context),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppTheme.textSecondaryOf(context),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 16,
              color: AppTheme.textSecondaryOf(context),
            ),
          ],
        ),
      ),
    );
  }
}
