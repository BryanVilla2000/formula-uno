/// Copia local del catálogo. Los identificadores deben coincidir con
/// backend/migrations/0002_catalog.sql: la app los necesita sin conexión.
library;

class Driver {
  const Driver(this.id, this.name, this.team);
  final String id;
  final String name;
  final String team;
}

class Track {
  const Track(this.id, this.name);
  final String id;
  final String name;
}

const tracks = <Track>[
  Track('trk-costa', 'Circuito de la Costa'),
  Track('trk-sierra', 'Autódromo Sierra Alta'),
  Track('trk-bahia', 'Bahía Esmeralda Street'),
];

const drivers = <Driver>[
  Driver('drv-01', 'Lucía Montero', 'Halcón Racing'),
  Driver('drv-02', 'Tomás Arriaga', 'Halcón Racing'),
  Driver('drv-03', 'Nadia Kestrel', 'Volta Motorsport'),
  Driver('drv-04', 'Bruno Ferraz', 'Volta Motorsport'),
  Driver('drv-05', 'Elena Sorokina', 'Andes GP'),
  Driver('drv-06', 'Mateo Quispe', 'Andes GP'),
  Driver('drv-07', 'Iris Van Dalen', 'Nébula F1 Team'),
  Driver('drv-08', 'Kenji Arakawa', 'Nébula F1 Team'),
  Driver('drv-09', 'Sofía Llorente', 'Tritón Engineering'),
  Driver('drv-10', 'Oliver Brandt', 'Tritón Engineering'),
  Driver('drv-11', 'Amara Okafor', 'Cóndor Corse'),
  Driver('drv-12', 'Diego Salvatierra', 'Cóndor Corse'),
];

String driverName(String id) =>
    drivers.where((d) => d.id == id).map((d) => d.name).firstOrNull ?? id;
