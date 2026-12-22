-- Catálogo ficticio. Los identificadores deben coincidir con
-- mobile/lib/data/catalog.dart, que es la copia local de la app.
INSERT INTO tracks (id, name, country) VALUES
    ('trk-costa',  'Circuito de la Costa',   'Valdemar'),
    ('trk-sierra', 'Autódromo Sierra Alta',   'Montenegra'),
    ('trk-bahia',  'Bahía Esmeralda Street', 'Isla Coral');

INSERT INTO drivers (id, name, team) VALUES
    ('drv-01', 'Lucía Montero',    'Halcón Racing'),
    ('drv-02', 'Tomás Arriaga',    'Halcón Racing'),
    ('drv-03', 'Nadia Kestrel',    'Volta Motorsport'),
    ('drv-04', 'Bruno Ferraz',     'Volta Motorsport'),
    ('drv-05', 'Elena Sorokina',   'Andes GP'),
    ('drv-06', 'Mateo Quispe',     'Andes GP'),
    ('drv-07', 'Iris Van Dalen',   'Nébula F1 Team'),
    ('drv-08', 'Kenji Arakawa',    'Nébula F1 Team'),
    ('drv-09', 'Sofía Llorente',   'Tritón Engineering'),
    ('drv-10', 'Oliver Brandt',    'Tritón Engineering'),
    ('drv-11', 'Amara Okafor',     'Cóndor Corse'),
    ('drv-12', 'Diego Salvatierra','Cóndor Corse');
