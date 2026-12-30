import '../../data/services/appel_api.dart';
import 'formatters.dart';

/// Lecture du calendrier académique (`GET /api/calendrier/mien`), avec la même
/// règle que `CalendrierService.jour` côté serveur. Les dates restent au format
/// AAAA-MM-JJ : elles se comparent dans l'ordre du texte.

const Map<String, String> typesEvenement = {
  'RENTREE_ACADEMIQUE': 'Rentrée académique',
  'VACANCES': 'Vacances',
  'BLOCUS': 'Blocus',
  'EXAMENS_SESSION_1': 'Examens, première session',
  'EXAMENS_SESSION_2': 'Examens, seconde session',
  'JOUR_FERIE': 'Jour férié',
  'FETE_ETABLISSEMENT': 'Fête de l\'établissement',
  'INSCRIPTIONS': 'Inscriptions',
  'DELIBERATIONS': 'Délibérations',
  'REUNION': 'Réunion',
  'AUTRE': 'Autre',
};

String isoJour(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String periodeEvenement(Fiche e) {
  final debut = e.texte('dateDebut');
  final fin = e.texte('dateFin', defaut: debut);
  return debut == fin
      ? formatDate(debut)
      : 'du ${formatDate(debut)} au ${formatDate(fin)}';
}

/// Pourquoi il n'y a pas cours ce jour-là, ou `null` s'il y a cours.
String? suspensionDuJour(Fiche calendrier, DateTime jour) {
  final iso = isoJour(jour);
  for (final e in calendrier.liste('evenements')) {
    if (e.booleen('suspendCours') &&
        e.texte('dateDebut').compareTo(iso) <= 0 &&
        iso.compareTo(e.texte('dateFin')) <= 0) {
      return e.texte('titre', defaut: 'Suspension des cours');
    }
  }
  final annee = calendrier.sousFiche('annee');
  final debut = annee.texteOuNul('dateDebut');
  final fin = annee.texteOuNul('dateFin');
  if (debut != null && iso.compareTo(debut) < 0) {
    return 'Rentrée le ${formatDate(debut)}';
  }
  if (fin != null && iso.compareTo(fin) > 0) return 'Année académique terminée';
  return null;
}

/// Vrai si ce créneau de la semaine type a lieu ce jour-là.
bool creneauALieu(Fiche calendrier, String semestre, DateTime jour) {
  if (suspensionDuJour(calendrier, jour) != null) return false;
  final second = calendrier.sousFiche('annee').texteOuNul('debutSemestre2');
  if (second == null || semestre.isEmpty || semestre == 'ANNUEL') return true;
  return semestre == (isoJour(jour).compareTo(second) < 0 ? 'S1' : 'S2');
}
