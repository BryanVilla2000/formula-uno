import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import '../logic/simulation_controller.dart';
import 'car_viewer.dart';
import 'format.dart';

class SimulationPage extends StatelessWidget {
  const SimulationPage({
    super.key,
    required this.controller,
    required this.modelAvailable,
  });

  final SimulationController controller;
  final bool modelAvailable;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String>(
              initialValue: c.driverId,
              decoration: const InputDecoration(labelText: 'Piloto'),
              items: [
                for (final d in drivers)
                  DropdownMenuItem(
                      value: d.id, child: Text('${d.name} · ${d.team}')),
              ],
              onChanged: c.running ? null : (v) => c.selectDriver(v!),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: c.trackId,
              decoration: const InputDecoration(labelText: 'Circuito'),
              items: [
                for (final t in tracks)
                  DropdownMenuItem(value: t.id, child: Text(t.name)),
              ],
              onChanged: c.running ? null : (v) => c.selectTrack(v!),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 240,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CarViewer(modelAvailable: modelAvailable),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                formatLap(c.displayedMs),
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: c.running ? null : c.startLap,
              icon: c.running
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.flag),
              label: const Text('Iniciar / Registrar vuelta'),
            ),
            const SizedBox(height: 12),
            if (c.lastLapMs != null && !c.running)
              Text(
                'Vuelta guardada en el teléfono: ${formatLap(c.lastLapMs!)} '
                '(pendiente de sincronizar).',
                textAlign: TextAlign.center,
              ),
            if (c.error != null)
              Text(
                c.error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        );
      },
    );
  }
}
