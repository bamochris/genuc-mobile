import '../../services/appel_api.dart';

/// Un cours donné au Jour et au Soir, c'est deux classes : tout écran qui
/// travaille sur des étudiants choisit « classe et cours », jamais le cours seul.
class ClasseCours {
  final Fiche cours;
  final String? vacationId;
  final String nom;

  const ClasseCours(this.cours, {this.vacationId, this.nom = ''});

  String get coursId => cours.id;

  String get cle => '$coursId-${vacationId ?? ''}';

  String get libelle => [
    nom,
    [
      cours.texte('code'),
      cours.texte('titre', alias: const ['nom']),
    ].where((v) => v.isNotEmpty).join(' – '),
  ].where((v) => v.isNotEmpty).join(' : ');

  /// Paramètres qui bornent le serveur à cette classe.
  Map<String, dynamic> get parametres =>
      vacationId == null ? const {} : {'vacationId': vacationId};

  /// Une entrée par classe ; un cours sans classe connue en garde une seule.
  static Map<String, ClasseCours> parCle(List<Fiche> cours) => {
    for (final c in cours)
      for (final classe in _classesDe(c)) classe.cle: classe,
  };

  static List<ClasseCours> _classesDe(Fiche cours) {
    final classes = cours.liste('classes');
    if (classes.isEmpty) return [ClasseCours(cours)];
    return [
      for (final k in classes)
        ClasseCours(
          cours,
          vacationId: k.texteOuNul('vacationId'),
          nom: k.texte('nom'),
        ),
    ];
  }
}

/// Pondération du cours en pourcentage, et les calculs indicatifs de la fiche
/// de cotes. Mêmes règles que le serveur (`Note.calculerNoteFinale`) : une
/// composante non saisie sort de la moyenne au lieu d'y compter pour zéro.
class Ponderation {
  final int tp;
  final int interrogation;
  final int examen;

  final double seuilReussite;

  const Ponderation({
    this.tp = 30,
    this.interrogation = 20,
    this.examen = 50,
    this.seuilReussite = 10,
  });

  factory Ponderation.depuis(Fiche f) => Ponderation(
    tp: f.entier('ponderationTP', defaut: 30),
    interrogation: f.entier('ponderationInterro', defaut: 20),
    examen: f.entier('ponderationExamen', defaut: 50),
    seuilReussite: f.decimalOuNul('seuilReussite') ?? 10,
  );

  String get libelle =>
      'Pondération : TP $tp %, interrogations $interrogation %, examen $examen %.';

  /// « Moyenne annuelle » : TP et interrogations, à leur poids respectif.
  double? moyenneAnnuelle(double? coteTp, double? coteInterrogation) =>
      _moyenne([(coteTp, tp), (coteInterrogation, interrogation)]);

  /// Sans examen, pas de cote finale.
  double? finale(
    double? coteTp,
    double? coteInterrogation,
    double? coteExamen,
  ) {
    if (coteExamen == null) return null;
    return _moyenne([
          (coteTp, tp),
          (coteInterrogation, interrogation),
          (coteExamen, examen),
        ]) ??
        0;
  }

  /// Seconde session : seule la cote d'examen change, et le résultat ne descend
  /// pas sous celui de la première session.
  double? secondeSession(Fiche note, double? coteExamen) {
    final seconde = finale(
      note.decimalOuNul('noteTP'),
      note.decimalOuNul('noteInterrogation'),
      coteExamen,
    );
    final premiere = note.decimalOuNul('noteFinale');
    if (seconde == null || premiere == null) return seconde;
    return seconde > premiere ? seconde : premiere;
  }

  static double? _moyenne(List<(double?, int)> cotes) {
    var total = 0.0;
    var poids = 0;
    for (final (cote, p) in cotes) {
      if (cote == null || p <= 0) continue;
      total += cote * p;
      poids += p;
    }
    return poids == 0 ? null : (total / poids * 100).round() / 100;
  }
}

/// `GET /presences/historique` rend une ligne par étudiant : les écrans, eux,
/// parlent de séances. Une séance = une classe, un cours, un jour.
List<Fiche> seancesDepuisPresences(List<Fiche> presences) {
  final seances = <String, Map<String, dynamic>>{};
  for (final p in presences) {
    final classe = p.texte('classe');
    final date = p.texte('dateCours');
    final seance = seances.putIfAbsent(
      '${p.texte('coursId')}|$classe|$date',
      () => {
        'coursTitre': [
          classe,
          p.texte('coursTitre'),
        ].where((v) => v.isNotEmpty).join(' : '),
        'date': date,
        'total': 0,
        'presents': 0,
      },
    );
    seance['total'] = (seance['total'] as int) + 1;
    if (p.booleen('present')) {
      seance['presents'] = (seance['presents'] as int) + 1;
    }
  }
  return seances.values.map(Fiche.new).toList();
}
