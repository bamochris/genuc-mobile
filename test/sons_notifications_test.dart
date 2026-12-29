import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genuc_mobile/core/utils/sons_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('chaque son a son interrupteur ; coupé, la notification reste, sans son',
      () async {
    SharedPreferences.setMockInitialValues({});
    // Les canaux tels qu'Android les connaît.
    final canaux = <String>{};
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dexterous.com/flutter/local_notifications'),
            (appel) async {
      if (appel.method == 'createNotificationChannel') {
        canaux.add((appel.arguments as Map)['id'] as String);
      } else if (appel.method == 'deleteNotificationChannel') {
        canaux.remove(appel.arguments);
      }
      return null;
    });
    await SonsNotifications.initialiser();
    expect(SonsNotifications.canalPour('genuc_message').id, 'genuc_message');
    expect(SonsNotifications.canalPour(null).id, 'genuc_notification');

    await SonsNotifications.regler(SonGenuc.message, false);
    expect(SonsNotifications.canalPour('genuc_message').playSound, isFalse);
    expect(SonsNotifications.canalPour(null).playSound, isTrue);
    // Application fermée : sans ce canal, Android prend le canal silencieux.
    expect(canaux, {'genuc_silencieux', 'genuc_notification'});

    // Le choix survit au redémarrage de l'application.
    SonsNotifications.actifs[SonGenuc.message]!.value = true;
    await SonsNotifications.initialiser();
    expect(SonsNotifications.actifs[SonGenuc.message]!.value, isFalse);
  });
}
