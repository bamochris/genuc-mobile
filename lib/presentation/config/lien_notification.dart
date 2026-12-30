import 'destinations.dart';

/// Écran du portail où mène une notification, ou `null` s'il n'y en a pas.
///
/// Le serveur écrit des chemins du site web (`/messagerie`,
/// `/etudiant/demandes-academiques/12`). Un chemin plus précis que les écrans
/// du mobile mène à son écran parent ; une adresse externe n'est pas suivie.
String? destinationNotification(String? lien, String? role) {
  final prefixe = switch (role?.toUpperCase()) {
    'ETUDIANT' => '/etudiant',
    'PROFESSEUR' => '/professeur',
    _ => null,
  };
  final chemin = (lien ?? '').trim().split(RegExp('[?#]')).first;
  if (prefixe == null || !chemin.startsWith(RegExp('/(?!/)'))) return null;

  final etudiant = prefixe == '/etudiant';
  if (chemin == '/messagerie') return '$prefixe/messagerie';
  if (chemin == '/mon-compte') {
    return etudiant ? '/etudiant/profil' : '/professeur/parametres';
  }
  if (etudiant && (chemin == '/evenements' || chemin == '/actualites')) {
    return '/etudiant/vie-universitaire';
  }
  if (etudiant && chemin.startsWith('/transfert/')) {
    return '/etudiant/transfert';
  }

  var candidat = chemin;
  while (candidat.startsWith('$prefixe/')) {
    if (MenuPortail.destination(candidat) != null) return candidat;
    candidat = candidat.substring(0, candidat.lastIndexOf('/'));
  }
  return null;
}
