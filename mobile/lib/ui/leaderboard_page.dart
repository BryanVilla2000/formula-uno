import 'package:material_ui/material_ui.dart';

import '../data/catalog.dart';
import '../logic/leaderboard_controller.dart';
import 'format.dart';

class LeaderboardPage extends StatelessWidget {
  const LeaderboardPage({super.key, required this.controller});

  final LeaderboardController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final theme = Theme.of(context);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: DropdownButtonFormField<String>(
                initialValue: c.trackId,
                decoration: const InputDecoration(labelText: 'Circuito'),
                items: [
                  for (final t in tracks)
                    DropdownMenuItem(value: t.id, child: Text(t.name)),
                ],
                onChanged: (v) => c.selectTrack(v!),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Última sincronización: '
                      '${c.lastSyncAt == null ? 'nunca' : formatDateTime(c.lastSyncAt!)}\n'
                      'Vueltas pendientes: ${c.pendingCount}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: c.syncing ? null : c.sync,
                    icon: c.syncing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync),
                    label: const Text('Sincronizar'),
                  ),
                ],
              ),
            ),
            if (c.message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(c.message!, style: theme.textTheme.bodyMedium),
              ),
            const Divider(height: 24),
            Expanded(
              child: c.rows.isEmpty
                  ? const Center(child: Text('Aún no hay vueltas en este circuito.'))
                  : ListView(
                      children: [
                        for (final r in c.rows)
                          ListTile(
                            leading: CircleAvatar(child: Text('${r.position}')),
                            title: Text(driverName(r.driverId)),
                            subtitle: Text(r.provisional
                                ? '${formatLap(r.bestLapMs)} · provisional (sin sincronizar)'
                                : formatLap(r.bestLapMs)),
                            trailing: Text(
                              '${r.points} pts',
                              style: r.provisional
                                  ? TextStyle(color: theme.colorScheme.outline)
                                  : null,
                            ),
                          ),
                        for (final lap in c.rejectedLaps)
                          ListTile(
                            leading: Icon(Icons.block,
                                color: theme.colorScheme.error),
                            title: Text(
                                '${driverName(lap.driverId)} · ${formatLap(lap.lapMs)}'),
                            subtitle: Text(
                                'Rechazada por el servidor: ${lap.rejectReason}'),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}
