import 'package:flutter/material.dart' hide Text;

import 'package:provider/provider.dart';
import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/services/library_path_utils.dart';
import '../../../providers/library_provider.dart';

class FolderManagementScreen extends StatefulWidget {
  const FolderManagementScreen({super.key});

  @override
  State<FolderManagementScreen> createState() => _FolderManagementScreenState();
}

class _FolderManagementScreenState extends State<FolderManagementScreen> {
  bool _busy = false;

  Future<void> _pickFolder({required bool excluded}) async {
    if (_busy) return;
    final library = context.read<LibraryProvider>();
    setState(() => _busy = true);
    try {
      final result = await library.pickAndAddFolder(excluded: excluded);
      if (!mounted) return;
      if (result != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            persist: false,
            content: Text(tr(context, 'تم تحديث قواعد المجلدات.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final included = library.includedFolders.toList()..sort();
    final excluded = library.excludedFolders.toList()..sort();
    final busy = _busy || library.loading;
    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(
        title: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: const Text('إدارة مجلدات الفحص'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (busy)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: context.colors.primary,
                backgroundColor: context.colors.surfaceContainerHigh,
              ),
            ),
          _SectionLabel('المجلدات المضمّنة'),
          _Description(
            'عند اختيار مجلدات، يقتصر فحص المكتبة عليها مع إبقاء الملفات المستوردة.',
          ),
          const SizedBox(height: 10),
          _FolderRulesCard(
            folders: included,
            emptyText: 'لم يتم تحديد مجلدات؛ يتم فحص جميع المجلدات.',
            emptyIcon: Icons.folder_open_rounded,
            icon: Icons.folder_rounded,
            onRemove: busy ? null : library.removeIncludedFolder,
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy ? null : () => _pickFolder(excluded: false),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('إضافة مجلد للفحص'),
            ),
          ),
          if (included.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: busy ? null : library.clearIncludedFolders,
                icon: const Icon(Icons.layers_clear_outlined),
                label: const Text('إزالة الكل'),
              ),
            ),
          ],
          const SizedBox(height: 22),
          _SectionLabel('المجلدات المستبعدة'),
          _Description('تُستبعد هذه المجلدات وكل ما بداخلها من المكتبة.'),
          const SizedBox(height: 10),
          _FolderRulesCard(
            folders: excluded,
            emptyText: 'لا توجد مجلدات مستبعدة.',
            emptyIcon: Icons.folder_delete_outlined,
            icon: Icons.folder_off_rounded,
            onRemove: busy ? null : library.removeExcludedFolder,
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => _pickFolder(excluded: true),
              icon: const Icon(Icons.folder_delete_outlined),
              label: const Text('إضافة مجلد للاستبعاد'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 6, start: 4),
      child: Text(
        text,
        style: TextStyle(
          color: context.colors.onSurface,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _Description extends StatelessWidget {
  final String text;
  const _Description(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, end: 4),
      child: Text(
        text,
        style: TextStyle(
          color: context.colors.onSurfaceVariant,
          fontSize: 13,
          height: 1.5,
        ),
      ),
    );
  }
}

class _FolderRulesCard extends StatelessWidget {
  final List<String> folders;
  final String emptyText;
  final IconData emptyIcon;
  final IconData icon;
  final Future<void> Function(String folder)? onRemove;

  const _FolderRulesCard({
    required this.folders,
    required this.emptyText,
    required this.emptyIcon,
    required this.icon,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: folders.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    emptyIcon,
                    color: context.colors.onSurfaceVariant,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      emptyText,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < folders.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, color: context.colors.outlineVariant),
                  ListTile(
                    key: ValueKey<String>('rule-folder-$i-${folders[i]}'),
                    leading: Icon(icon, color: context.colors.primary),
                    title: Text(
                      folderNameFromPath(folders[i]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      folders[i],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: tr(context, 'إزالة المجلد'),
                      onPressed: onRemove == null
                          ? null
                          : () => onRemove!(folders[i]),
                      icon: Icon(
                        Icons.close_rounded,
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
