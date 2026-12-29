import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les deux sons de GENUC, chacun avec son interrupteur, propres à l'appareil.
///
/// Sur Android le son appartient au canal, pas à la notification. Le serveur
/// vise le canal du son ; quand l'utilisateur coupe le son, le canal est
/// supprimé et Android se rabat sur le canal silencieux déclaré dans le
/// manifeste. La notification arrive donc toujours, même application fermée.
enum SonGenuc {
  notification('genuc_notification', 'Notifications'),
  message('genuc_message', 'Messages');

  const SonGenuc(this.canal, this.libelle);

  /// Aussi le nom du fichier dans `res/raw` et le canal visé par le serveur.
  final String canal;
  final String libelle;
}

class SonsNotifications {
  static const canalSilencieux = AndroidNotificationChannel(
    'genuc_silencieux',
    'Sans son',
    importance: Importance.high,
    playSound: false,
  );

  static final Map<SonGenuc, ValueNotifier<bool>> actifs = {
    for (final s in SonGenuc.values) s: ValueNotifier(true),
  };

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      FlutterLocalNotificationsPlugin().resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  static AndroidNotificationChannel _canal(SonGenuc s) =>
      AndroidNotificationChannel(
        s.canal,
        s.libelle,
        importance: Importance.high,
        sound: RawResourceAndroidNotificationSound(s.canal),
      );

  static Future<void> initialiser() async {
    final prefs = await SharedPreferences.getInstance();
    await _android?.createNotificationChannel(canalSilencieux);
    for (final s in SonGenuc.values) {
      actifs[s]!.value = prefs.getBool('son_${s.name}') ?? true;
      await _appliquer(s);
    }
  }

  static Future<void> regler(SonGenuc s, bool actif) async {
    actifs[s]!.value = actif;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('son_${s.name}', actif);
    await _appliquer(s);
  }

  static Future<void> _appliquer(SonGenuc s) async => actifs[s]!.value
      ? await _android?.createNotificationChannel(_canal(s))
      : await _android?.deleteNotificationChannel(s.canal);

  /// Le canal d'une notification reçue application ouverte.
  static AndroidNotificationChannel canalPour(String? canalServeur) {
    final s = canalServeur == SonGenuc.message.canal
        ? SonGenuc.message
        : SonGenuc.notification;
    return actifs[s]!.value ? _canal(s) : canalSilencieux;
  }
}
