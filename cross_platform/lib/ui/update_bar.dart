import 'package:material_ui/material_ui.dart';

import '../core/updater.dart';

/// "Güncelleme var" above the page; nothing when Kumanda is up to date.
class UpdateBar extends StatelessWidget {
  const UpdateBar({super.key, required this.updater});
  final Updater updater;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final offer = updater.offer;
      if (offer == null) return const SizedBox.shrink();
      final theme = Theme.of(context);
      final detail =
          updater.error ??
          (updater.busy
              ? updater.percent == null
                    ? 'İndiriliyor; bitince Kumanda kapanıp yeniden açılır.'
                    : 'İndiriliyor… %${updater.percent}'
              : offer.notes.isEmpty
              ? 'Kumanda kapanıp yeniden açılır.'
              : offer.notes);
      return Container(
        key: const ValueKey('updateBar'),
        color: theme.colorScheme.surface,
        padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
        child: Row(
          children: [
            Icon(
              Icons.system_update_alt,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Güncelleme var · ${offer.version}',
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: updater.error == null
                          ? theme.colorScheme.onSurfaceVariant
                          : theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: updater.busy ? null : updater.install,
              child: const Text('Güncelle'),
            ),
          ],
        ),
      );
    },
  );
}
