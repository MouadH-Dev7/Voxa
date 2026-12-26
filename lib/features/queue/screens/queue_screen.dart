import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../providers/player_provider.dart';

class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final queue = player.queue;
    final currentIndex = queue.indexWhere((t) => t.id == player.current?.id);

    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(
        title: const Text('قائمة الانتظار'),
        actions: [
          if (queue.length > 1)
            IconButton(
              onPressed: player.clearQueue,
              tooltip: tr(context, 'مسح القائمة'),
              icon: Icon(
                Icons.playlist_remove_rounded,
                color: context.colors.error,
              ),
            ),
        ],
      ),
      body: queue.isEmpty
          ? Center(
              child: Text(
                'قائمة الانتظار فارغة',
                style: TextStyle(color: context.colors.onSurfaceVariant),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (player.current != null) ...[
                  Text(
                    'يتم تشغيله الآن',
                    style: TextStyle(
                      color: context.colors.primary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.colors.secondaryContainer.withValues(
                        alpha: 0.35,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: context.colors.primary.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.graphic_eq, color: context.colors.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                player.current!.titleOrUnknown,
                                autoDirection: true,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.colors.primary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                player.current!.artistOrUnknown,
                                autoDirection: true,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.colors.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          player.formatDuration(player.current!.duration),
                          style: TextStyle(
                            color: context.colors.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'التالي في القائمة',
                        style: TextStyle(
                          color: context.colors.onSurface,
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      '${queue.length} صوت',
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: queue.length,
                  onReorderItem: (oldIndex, newIndex) =>
                      player.moveQueue(oldIndex, newIndex),
                  itemBuilder: (context, i) {
                    final t = queue[i];
                    final isCurrent = i == currentIndex;
                    return Padding(
                      key: ValueKey('q-${t.id}-$i'),
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Material(
                        color: context.colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: ReorderableDragStartListener(
                            index: i,
                            child: Icon(
                              isCurrent ? Icons.equalizer : Icons.drag_handle,
                              color: isCurrent
                                  ? context.colors.primary
                                  : context.colors.outline,
                            ),
                          ),
                          title: Text(
                            t.titleOrUnknown,
                            autoDirection: true,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isCurrent
                                  ? context.colors.primary
                                  : context.colors.onSurface,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            t.artistOrUnknown,
                            autoDirection: true,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.colors.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                          trailing: IconButton(
                            icon: Icon(
                              Icons.close,
                              color: context.colors.onSurfaceVariant,
                            ),
                            onPressed: () => player.removeFromQueue(i),
                          ),
                          onTap: () async {
                            await player.handler.skipToQueueItem(i);
                          },
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
    );
  }
}
