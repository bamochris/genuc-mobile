import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genuc_mobile/core/di/dependencies.dart';
import 'package:genuc_mobile/core/theme/app_theme.dart';
import 'package:genuc_mobile/core/utils/dio_client.dart';
import 'package:genuc_mobile/core/utils/presence_contexte.dart';
import 'package:genuc_mobile/data/services/api_service.dart';
import 'package:genuc_mobile/data/services/commun_service.dart';
import 'package:genuc_mobile/data/services/etudiant_academique_service.dart';
import 'package:genuc_mobile/data/services/etudiant_service.dart';
import 'package:genuc_mobile/data/services/professeur_pedagogie_service.dart';
import 'package:genuc_mobile/data/services/professeur_service.dart';
import 'package:genuc_mobile/domain/entities/user.dart';
import 'package:genuc_mobile/presentation/navigation/portail_shell.dart';
import 'package:genuc_mobile/presentation/providers/auth_provider.dart';
import 'package:genuc_mobile/presentation/providers/devise_provider.dart';
import 'package:genuc_mobile/presentation/providers/notification_provider.dart';
import 'package:genuc_mobile/presentation/providers/professeur_provider.dart';
import 'package:genuc_mobile/presentation/providers/student_provider.dart';
import 'package:genuc_mobile/presentation/providers/theme_provider.dart';
import 'package:provider/provider.dart';

/// Parcours réel du portail : on monte `PortailShell` avec le graphe de
/// dépendances de l'application, puis on clique comme le ferait un
/// utilisateur — tiroir, pastilles de module, barre basse, retour.
///
/// Le réseau est coupé net (adaptateur qui refuse tout) : les écrans affichent
/// donc leur état d'erreur, ce qui est exactement l'intérêt ici. Ce qui est
/// vérifié, c'est que **chaque geste de navigation amène le bon écran** — le
/// défaut d'origine étant un menu qui répondait « écran à venir ».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // Le stockage sécurisé n'a pas d'implémentation native sous test : sans ce
    // bouchon, le pot à cookies lève une MissingPluginException à chaque appel.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => call.method == 'readAll' ? <String, String>{} : null,
    );
    DioClient.reset();
  });

  tearDown(DioClient.reset);

  /// Monte le portail pour [role], sur un écran de téléphone.
  Future<void> monterPortail(WidgetTester tester, String role) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final dependencies = Dependencies.creer();
    // `CacheService` arme un `Timer.periodic` DANS SON CONSTRUCTEUR, pour
    // purger ses entrées expirées toutes les cinq minutes. Rien ne l'arrêtait
    // ici : le minuteur survivait à l'arbre de widgets, et `testWidgets`
    // échouait en fin de test sur « A Timer is still pending even after the
    // widget tree was disposed ». Les douze cas de ce fichier tombaient là,
    // APRÈS s'être déroulés entièrement — l'échec ne disait donc rien de la
    // navigation qu'ils vérifient.
    //
    // On l'arrête tout de suite, et non dans un `addTearDown` : l'invariant
    // est vérifié à la fin du CORPS du test, avant que les tear-downs ne
    // s'exécutent. Une purge toutes les cinq minutes n'a de toute façon aucun
    // effet dans un test qui dure trois cents millisecondes, et le cache reste
    // parfaitement fonctionnel une fois vidé : il rate, donc il recharge.
    dependencies.cacheService.dispose();
    // Coupe le réseau : réponses immédiates et déterministes, aucun délai
    // d'attente à traverser dans le test.
    dependencies.dioClient.dio.httpClientAdapter = _AdaptateurHorsLigne();

    final utilisateur = User(
      id: '1',
      nomComplet: 'Utilisateur Test',
      email: 'test@genuc.test',
      role: role,
      universiteId: '1',
      inscriptionId: '1',
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(
            create: (_) => AuthProvider(dependencies.authRepository),
          ),
          ChangeNotifierProvider<StudentProvider>(
            create: (_) => StudentProvider(dependencies.studentRepository),
          ),
          ChangeNotifierProvider<NotificationProvider>(
            create: (_) =>
                NotificationProvider(dependencies.notificationRepository),
          ),
          ChangeNotifierProvider<ProfesseurProvider>(
            create: (_) =>
                ProfesseurProvider(dependencies.professeurRepository),
          ),
          ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
          // Même câblage que `main.dart` : la devise de l'établissement suit
          // la session. Sans ce fournisseur, tout écran qui affiche un
          // montant lève `ProviderNotFoundException`.
          ChangeNotifierProxyProvider<AuthProvider, DeviseProvider>(
            create: (_) => DeviseProvider(dependencies.communService),
            update: (_, auth, devise) =>
                (devise ?? DeviseProvider(dependencies.communService))
                  ..suivreSession(auth.user?.universiteId),
          ),
          Provider<PresenceContexteService>(
            create: (_) => dependencies.presenceContexte,
          ),
          Provider<EtudiantService>(
            create: (_) => dependencies.etudiantService,
          ),
          Provider<EtudiantAcademiqueService>(
            create: (_) => dependencies.etudiantAcademiqueService,
          ),
          Provider<ProfesseurService>(
            create: (_) => dependencies.professeurService,
          ),
          Provider<ProfesseurPedagogieService>(
            create: (_) => dependencies.professeurPedagogieService,
          ),
          Provider<CommunService>(create: (_) => dependencies.communService),
          Provider<ApiService>(create: (_) => dependencies.apiService),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: PortailShell(user: utilisateur),
        ),
      ),
    );

    // `pump` répétés plutôt que `pumpAndSettle` : les écrans rafraîchissent en
    // boucle (minuteurs de Smart Présence), et `pumpAndSettle` n'y trouverait
    // jamais d'état stable.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Ouvre le tiroir depuis la barre de titre.
  Future<void> ouvrirTiroir(WidgetTester tester) async {
    await tester.tap(find.text('Plus'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> taperEtAttendre(WidgetTester tester, Finder cible) async {
    await tester.tap(cible);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder entreeTiroir(String libelle) => find.descendant(
        of: find.byType(Drawer),
        matching: find.text(libelle),
      );

  Finder titreDePage(String titre) => find.descendant(
        of: find.byType(AppBar),
        matching: find.text(titre),
      );

  group('Portail étudiant', () {
    testWidgets('s\'ouvre sur l\'accueil, menu par « Plus »', (tester) async {
      await monterPortail(tester, 'ETUDIANT');

      for (final onglet in ['Accueil', 'Cours', 'Présence', 'Finance', 'Plus']) {
        expect(find.text(onglet), findsWidgets);
      }
      // Rien à remonter : ni flèche de retour, ni second accès au menu.
      expect(find.byType(BackButton), findsNothing);
      expect(find.byTooltip('Open navigation menu'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('le menu mène à une destination, la flèche en revient',
        (tester) async {
      await monterPortail(tester, 'ETUDIANT');
      await ouvrirTiroir(tester);
      expect(find.text('Études'), findsOneWidget);
      expect(find.text('Vie universitaire'), findsNothing);

      await taperEtAttendre(tester, entreeTiroir('Mon horaire'));
      expect(titreDePage('Mon horaire'), findsOneWidget);
      expect(find.byType(TabBar), findsOneWidget);
      expect(tester.takeException(), isNull);

      await taperEtAttendre(tester, find.byType(BackButton));
      expect(titreDePage('Accueil'), findsOneWidget);
    });

    testWidgets('la barre basse ouvre sa destination', (tester) async {
      await monterPortail(tester, 'ETUDIANT');
      await taperEtAttendre(tester, find.text('Finance'));
      expect(titreDePage('Mes paiements'), findsOneWidget);
    });

    testWidgets('le retour système recule dans l\'historique du portail',
        (tester) async {
      await monterPortail(tester, 'ETUDIANT');
      await ouvrirTiroir(tester);

      await taperEtAttendre(tester, entreeTiroir('Mon horaire'));
      expect(titreDePage('Mon horaire'), findsOneWidget);

      // Le portail intercepte le retour : on revient à l'accueil au
      // lieu de quitter l'application.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(titreDePage('Accueil'), findsOneWidget);
    });
  });

  group('Portail enseignant', () {
    testWidgets('s\'ouvre sur son accueil et atteint un travail dirigé',
        (tester) async {
      await monterPortail(tester, 'PROFESSEUR');
      expect(titreDePage('Accueil'), findsOneWidget);

      await ouvrirTiroir(tester);
      final sujets = entreeTiroir('Sujets de fin de cycle');
      await tester.scrollUntilVisible(
        sujets,
        200,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Direction des travaux'), findsOneWidget);
      await taperEtAttendre(tester, sujets);
      expect(titreDePage('Sujets de fin de cycle'), findsOneWidget);
    });
  });
}

/// Adaptateur qui refuse toute requête, sans délai.
///
/// Le portail doit rester navigable serveur injoignable : c'est précisément la
/// situation où l'utilisateur a besoin de pouvoir changer d'écran.
class _AdaptateurHorsLigne implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString('{"erreur":"hors ligne"}', 503);
  }
}
