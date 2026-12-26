import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/services/import_failure.dart';
import '../../../core/services/import_logger.dart';
import '../../../core/services/media_source.dart';
import '../../../providers/import_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/player_provider.dart';
import '../../video/models/video_item.dart';
import '../../video/utils/video_player_navigation.dart';
import '../widgets/format_selector_sheet.dart';

class ImportCenterScreen extends StatefulWidget {
  /// Whether this screen is the currently visible tab in the home shell.
  final bool active;

  const ImportCenterScreen({super.key, this.active = true});

  @override
  State<ImportCenterScreen> createState() => _ImportCenterScreenState();
}

class _ImportCenterScreenState extends State<ImportCenterScreen>
    with WidgetsBindingObserver {
  late final ImportProvider _provider;
  late final TextEditingController _urlController;
  late int _lastDraftNonce;
  late int _lastFormatPickerNonce;
  String? _inputError;
  final Set<String> _adding = {};
  final Set<String> _added = {};
  final Map<String, GlobalKey> _jobKeys = {};
  bool _mobileDataDialogOpen = false;
  bool _formatSheetOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _provider = context.read<ImportProvider>();
    _urlController = TextEditingController(text: _provider.draftUrl);
    _lastDraftNonce = _provider.draftNonce;
    _lastFormatPickerNonce = _provider.formatPickerNonce;
    _provider.addListener(_syncFromProvider);
    final highlight = _provider.highlightedJobId;
    if (highlight != null) _focusJob(highlight);
    _maybeAutoOpenFormatPicker();
    _scheduleHistoryValidation();
  }

  @override
  void didUpdateWidget(covariant ImportCenterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _scheduleHistoryValidation();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.active && mounted) {
      // Do not wait for a post-frame callback: resuming may not schedule a
      // frame until after the user already sees the stale history list.
      _provider.pruneMissingHistory();
    }
  }

  void _scheduleHistoryValidation() {
    if (!widget.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      _provider.pruneMissingHistory();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _provider.removeListener(_syncFromProvider);
    _urlController.dispose();
    super.dispose();
  }

  void _syncFromProvider() {
    if (_provider.draftNonce != _lastDraftNonce) {
      _lastDraftNonce = _provider.draftNonce;
      final url = _provider.draftUrl;
      if (_urlController.text != url) {
        _urlController.text = url;
        _urlController.selection = TextSelection.collapsed(
          offset: _urlController.text.length,
        );
      }
      if (mounted) {
        setState(() => _inputError = null);
      }
    }
    _maybeAutoOpenFormatPicker();
  }

  void _maybeAutoOpenFormatPicker() {
    if (_provider.formatPickerNonce == _lastFormatPickerNonce) return;
    _lastFormatPickerNonce = _provider.formatPickerNonce;
    final preview = _provider.activePreview;
    if (preview == null || !preview.isDownloadable || _formatSheetOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active || _formatSheetOpen) return;
      // Only the visible route may present the picker. The HomeShell keeps an
      // ImportCenterScreen tab mounted, so without this check both it and the
      // pushed share route would stack two identical sheets on top of each
      // other and closing one would leave the other visible.
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
      _chooseFormat(preview);
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = (data?.text ?? '').trim();
    if (text.isEmpty) {
      setState(() => _inputError = 'الحافظة فارغة.');
      return;
    }
    _urlController.text = text;
    _urlController.selection = TextSelection.collapsed(offset: text.length);
    setState(() => _inputError = null);
  }

  Future<void> _inspect() async {
    FocusScope.of(context).unfocus();
    setState(() => _inputError = null);
    final clock = Stopwatch()..start();
    final result = await _provider.inspectInput(_urlController.text);
    ImportLogger.logInfo(
      stage: 'resolving',
      operation: 'diagnostic_preview_ready',
      message: 'elapsedMs=${clock.elapsedMilliseconds}',
    );
    if (!mounted) return;
    if (result.failure != null &&
        result.failure!.code == ImportErrorCode.invalidUrl) {
      setState(() => _inputError = result.failure!.userMessage);
    }
  }

  Future<void> _chooseFormat(ResolvedMediaSource source) async {
    if (_formatSheetOpen) return;
    _formatSheetOpen = true;
    final pickerClock = Stopwatch()..start();
    ImportLogger.logInfo(
      stage: 'resolving',
      operation: 'diagnostic_format_picker_open',
      sourceType: source.type.wireName,
      message:
          'audioFormats=${source.audioFormats.length} videoFormats=${source.videoFormats.length}',
    );
    MediaFormatOption? chosen;
    try {
      chosen = await FormatSelectorSheet.show(
        context,
        source: source,
        initialSelection: _provider.selectedPreviewFormat,
      );
    } finally {
      _formatSheetOpen = false;
    }
    if (chosen == null || !mounted) return;
    ImportLogger.logInfo(
      stage: 'resolving',
      operation: 'diagnostic_format_selected',
      sourceType: source.type.wireName,
      message:
          'pickerOpenMs=${pickerClock.elapsedMilliseconds} kind=${chosen.mediaKind.name} quality=${chosen.qualityLabel ?? "unknown"}',
    );
    _provider.selectPreviewFormat(chosen);
    _provider.clearPreview();
    _startDownload(source, chosen);
  }

  void _startDownload(
    ResolvedMediaSource source,
    MediaFormatOption? format, {
    bool forceRedownload = false,
  }) {
    final chosen = format ?? source.defaultFormat;
    if (chosen == null) return;
    final result = _provider.startDownload(
      source,
      chosen,
      forceRedownload: forceRedownload,
    );
    if (result.status == ImportStartStatus.started) {
      FocusScope.of(context).unfocus();
      _provider.clearPreview();
      _urlController.clear();
      final jobId = result.job?.id;
      if (jobId != null) _focusJob(jobId);
      return;
    }
    final message = result.message;
    if (message != null) {
      final isAlreadyDone =
          result.status == ImportStartStatus.alreadyDownloaded;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: Duration(seconds: 2),
            persist: false,
            behavior: SnackBarBehavior.floating,
            content: Text(message),
            action: isAlreadyDone
                ? SnackBarAction(
                    label: tr(context, 'تنزيل مجددًا'),
                    onPressed: () =>
                        _startDownload(source, chosen, forceRedownload: true),
                  )
                : (result.job == null
                      ? null
                      : SnackBarAction(
                          label: tr(context, 'عرض'),
                          onPressed: () => _focusJob(result.job!.id),
                        )),
          ),
        );
    }
    if (result.job != null) _focusJob(result.job!.id);
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: Duration(seconds: 2),
          persist: false,
          behavior: SnackBarBehavior.floating,
          content: Text(msg),
        ),
      );
  }

  void _focusJob(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final jobContext = _jobKeys[id]?.currentContext;
      if (jobContext != null) {
        Scrollable.ensureVisible(
          jobContext,
          duration: const Duration(milliseconds: 300),
          alignment: 0.2,
        );
      }
    });
  }

  void _maybeShowMobileDataDialog() {
    if (!_provider.mobileDataPromptActive || _mobileDataDialogOpen) return;
    _mobileDataDialogOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _mobileDataDialogOpen = false;
        return;
      }
      final allow = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: context.colors.surfaceContainerHigh,
          title: const Text('بيانات الجوّال'),
          content: const Text('أنت على بيانات الجوّال. هل تريد المتابعة؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
      _mobileDataDialogOpen = false;
      _provider.resolveMobileDataPrompt(allow ?? false);
    });
  }

  T? _maybeRead<T>() {
    try {
      return Provider.of<T>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  String? _formatLabelOf(ImportJob job) {
    final selected = job.selectedFormat;
    if (selected == null) return null;
    final parts = [
      selected.label,
      selected.qualityLabel ?? '',
    ].where((s) => s.trim().isNotEmpty).toList(growable: false);
    return parts.isEmpty ? null : parts.join(' • ');
  }

  Future<void> _addToLibrary(ImportJob job) async {
    final path = job.filePath;
    final library = _maybeRead<LibraryProvider>();
    if (path == null || library == null || _adding.contains(job.id)) return;
    setState(() => _adding.add(job.id));
    final added = await library.addImportedTrack(
      filePath: path,
      title: job.displayTitle,
      artist: job.artist,
      durationMs: job.durationMs,
      mediaStoreUri: job.mediaStoreUri,
      videoId: job.videoId,
      formatLabel: _formatLabelOf(job),
      fileSizeBytes: job.totalBytes,
    );
    if (!mounted) return;
    setState(() {
      _adding.remove(job.id);
      _added.add(job.id);
    });
    _showSnack(
      added
          ? 'أُضيف الصوت إلى المكتبة المحلية.'
          : 'الصوت موجود في المكتبة بالفعل.',
    );
  }

  Future<void> _playCompleted(ImportJob job) async {
    // The file may have been deleted from the device after the history list
    // was drawn. Drop the stale entry instead of opening a failing player.
    final stillExists = await _provider.verifyCompletedJobExists(job.id);
    if (!mounted) return;
    if (!stillExists) {
      setState(() => _added.remove(job.id));
      _showSnack('الملف لم يعد موجودًا على الجهاز، وأُزيل من السجل.');
      return;
    }
    final path = job.filePath;
    if (path == null) return;
    if (_isVideoJob(job)) {
      final storeUri = job.mediaStoreUri?.trim();
      final uri = (storeUri != null && storeUri.isNotEmpty) ? storeUri : path;
      final video = VideoItem(
        id: job.id,
        uri: uri,
        displayName: job.displayTitle,
        title: job.displayTitle,
        fileName: _fileName(path),
        path: uri.startsWith('content://') ? null : path,
        mimeType: job.mimeType,
        durationMs: job.durationMs,
        sizeBytes: job.totalBytes,
        dateAdded: job.completedAt?.millisecondsSinceEpoch,
        folderName: job.isShared ? 'Voxa' : null,
      );
      openVideoPlayer(context, video);
      return;
    }
    final library = _maybeRead<LibraryProvider>();
    final player = _maybeRead<PlayerProvider>();
    if (library == null || player == null) {
      _showSnack('تم حفظ الملف في: $path');
      return;
    }
    var track = library.trackForLocation(path);
    if (track == null) {
      await library.addImportedTrack(
        filePath: path,
        title: job.displayTitle,
        artist: job.artist,
        durationMs: job.durationMs,
        mediaStoreUri: job.mediaStoreUri,
        videoId: job.videoId,
        formatLabel: _formatLabelOf(job),
        fileSizeBytes: job.totalBytes,
      );
      track = library.trackForLocation(path);
    }
    if (track == null) {
      _showSnack('تعذر فتح الملف الصوتي للتشغيل.');
      return;
    }
    await player.playTrack(track, contextList: [track]);
    if (mounted) {
      _showSnack('جارٍ تشغيل «${track.titleOrUnknown}».');
    }
  }

  Future<void> _retryIndex(ImportJob job) async {
    final ok = await _provider.retryIndex(job.id);
    if (!mounted) return;
    _showSnack(
      ok
          ? 'أُضيف الصوت إلى المكتبة المحلية.'
          : 'تعذرت إضافة الملف إلى المكتبة. الملف المحفوظ ما زال متاحًا.',
    );
  }

  /// Removes only the history entry; the saved media file stays on the device.
  void _removeHistory(ImportJob job) {
    _provider.removeFromHistory(job.id);
    setState(() => _added.remove(job.id));
    _showSnack('أُزيل العنصر من السجل. الملف المحفوظ ما زال متاحًا.');
  }

  /// Deletes the saved media file and its history entry after confirmation.
  Future<void> _deleteMediaFile(ImportJob job) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: context.colors.surfaceContainerHigh,
        title: const Text('حذف الملف الصوتي'),
        content: Text(
          'سيتم حذف «${job.displayTitle}» من الجهاز نهائيًا. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.errorContainer,
              foregroundColor: context.colors.onErrorContainer,
            ),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final library = _maybeRead<LibraryProvider>();
    final locations = <String>{
      if (job.filePath != null) job.filePath!,
      if (job.mediaStoreUri != null) job.mediaStoreUri!,
    };
    await _provider.deleteJob(job.id);
    if (library != null) {
      for (final location in locations) {
        await library.removeImportedFile(location);
      }
    }
    if (mounted) {
      setState(() => _added.remove(job.id));
      _showSnack('حُذف الملف الصوتي وعنصره من السجل.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<ImportProvider>();
    // Subscribe only to low-frequency structural state. Download-progress
    // ticks mutate active jobs in place and notify every ~200 ms; they must
    // only rebuild the active-jobs section (a dedicated Consumer below), not
    // the header, URL input, preview, error card, or history list.
    context.select<ImportProvider, Object>(
      (p) => (
        p.mobileDataPromptActive,
        p.isInspecting,
        p.previewFailure,
        p.activePreview,
        p.highlightedJobId,
        p.historyRevision,
        p.activeJobs.length,
      ),
    );
    final activeCount = provider.activeJobs.length;
    _maybeShowMobileDataDialog();

    return Scaffold(
      backgroundColor: context.colors.surface,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            _ImportHeader(activeCount: activeCount),
            const SizedBox(height: 16),
            _ImportInputCard(
              controller: _urlController,
              inspecting: provider.isInspecting,
              errorText: _inputError == null ? null : tr(context, _inputError!),
              onPaste: _paste,
              onClear: () {
                _urlController.clear();
                _provider.clearPreview();
                setState(() => _inputError = null);
              },
              onInspect: _inspect,
            ),

            if (provider.previewFailure != null && _inputError == null) ...[
              const SizedBox(height: 16),
              _InspectionErrorCard(
                failure: provider.previewFailure!,
                onRetry: provider.previewFailure!.isRetryable ? _inspect : null,
              ),
            ],
            if (provider.activePreview != null) ...[
              const SizedBox(height: 16),
              _SourcePreviewCard(
                source: provider.activePreview!,
                existingJob: provider.findMatchingJob(provider.activePreview!),
                onChooseFormat: () => _chooseFormat(provider.activePreview!),
              ),
            ],
            const SizedBox(height: 24),
            // Rebuilds on every progress tick so progress bars stay live,
            // but isolated from the rest of the screen.
            Consumer<ImportProvider>(
              builder: (context, live, _) {
                final active = live.activeJobs;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SectionTitle(
                      title: 'التنزيلات الجارية',
                      count: active.length,
                    ),
                    const SizedBox(height: 10),
                    if (active.isEmpty)
                      const _ImportEmptyState(
                        icon: Icons.download_done_rounded,
                        title: 'لا توجد عمليات تنزيل جارية',
                        description:
                            'عاين رابط وسائط ثم اختر جودة التنزيل للبدء.',
                      )
                    else
                      ...active.map(
                        (job) => Padding(
                          key: _jobKeys.putIfAbsent(job.id, GlobalKey.new),
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _ActiveJobCard(
                            job: job,
                            highlighted: live.highlightedJobId == job.id,
                            onCancel: () => live.cancel(job.id),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            // Only rebuild the history list when durable job state changes,
            // not on every download-progress notification.
            Selector<ImportProvider, int>(
              selector: (_, p) => p.historyRevision,
              builder: (context, revision, child) {
                final provider = context.read<ImportProvider>();
                final history = provider.history;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SectionTitle(title: 'السجل', count: history.length),
                    const SizedBox(height: 10),
                    if (history.isEmpty)
                      const _ImportEmptyState(
                        icon: Icons.inbox_rounded,
                        title: 'لا توجد عمليات استيراد',
                        description: 'ابدأ بإضافة رابط وسائط أو مشاركة ملف لاستيراده إلى Voxa.',
                      )
                    else
                      ...history.map(
                        (job) => Padding(
                          key: _jobKeys.putIfAbsent(job.id, GlobalKey.new),
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _HistoryJobCard(
                            job: job,
                            highlighted: provider.highlightedJobId == job.id,
                            added: _added.contains(job.id),
                            adding: _adding.contains(job.id),
                            onPlay: () => _playCompleted(job),
                            onAdd: () => _addToLibrary(job),
                            onRetryIndex: () => _retryIndex(job),
                            onRetry: () => provider.retry(job.id),
                            onRemoveFromHistory: () => _removeHistory(job),
                            onDeleteFile: () => _deleteMediaFile(job),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportHeader extends StatelessWidget {
  final int activeCount;

  const _ImportHeader({required this.activeCount});

  @override
  Widget build(BuildContext context) {
    final busy = activeCount > 0;
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canPop) ...[
          BackButton(color: context.colors.onSurface),
          const SizedBox(width: 2),
        ],
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: context.colors.primaryContainer.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            Icons.download_for_offline_rounded,
            color: context.colors.primary,
            size: 28,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'مركز الاستيراد',
                style: TextStyle(
                  color: context.colors.onSurface,
                  fontSize: 22,
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'أدر ملفاتك وعمليات التنزيل من مكان واحد',
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: busy
                          ? context.colors.primary
                          : context.colors.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      busy ? 'جارٍ تنزيل $activeCount' : 'لا توجد تنزيلات نشطة',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ImportInputCard extends StatelessWidget {
  final TextEditingController controller;
  final bool inspecting;
  final String? errorText;
  final VoidCallback onPaste;
  final VoidCallback onClear;
  final VoidCallback onInspect;

  const _ImportInputCard({
    required this.controller,
    required this.inspecting,
    required this.errorText,
    required this.onPaste,
    required this.onClear,
    required this.onInspect,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: context.colors.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.link_rounded,
                color: context.colors.onSurfaceVariant,
                size: 18,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'رابط الوسائط',
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              final appDirection = Directionality.of(context);
              return TextField(
                controller: controller,
                // URLs stay LTR for correct cursor/copy behavior, while the
                // field alignment and hint follow the app language.
                textDirection: TextDirection.ltr,
                textAlign: appDirection == TextDirection.rtl
                    ? TextAlign.right
                    : TextAlign.left,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => onInspect(),
                style: TextStyle(color: context.colors.onSurface, fontSize: 14),
                decoration: InputDecoration(
                  hintText: tr(context, 'ألصق رابط الوسائط هنا...'),
                  hintTextDirection: appDirection,
                  hintStyle: TextStyle(color: context.colors.outline),
                  prefixIcon: Icon(
                    Icons.link_rounded,
                    color: context.colors.onSurfaceVariant,
                  ),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: onPaste,
                        tooltip: tr(context, 'لصق'),
                        icon: Icon(
                          Icons.content_paste_rounded,
                          color: context.colors.primary,
                          size: 20,
                        ),
                      ),
                      if (value.text.isNotEmpty)
                        IconButton(
                          onPressed: onClear,
                          tooltip: tr(context, 'مسح'),
                          icon: Icon(
                            Icons.close_rounded,
                            color: context.colors.onSurfaceVariant,
                            size: 20,
                          ),
                        ),
                    ],
                  ),
                  filled: true,
                  fillColor: context.colors.surfaceContainerLow,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: context.colors.outlineVariant,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: context.colors.primary),
                  ),
                ),
              );
            },
          ),
          if (errorText != null) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: context.colors.error,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    errorText!,
                    style: TextStyle(
                      color: context.colors.error,
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: inspecting ? null : onInspect,
              icon: inspecting
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.colors.onPrimary,
                      ),
                    )
                  : const Icon(Icons.search_rounded, size: 20),
              label: Text(inspecting ? 'جارٍ فحص المصدر...' : 'معاينة الوسائط'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectionErrorCard extends StatelessWidget {
  final ImportFailure failure;
  final VoidCallback? onRetry;

  const _InspectionErrorCard({required this.failure, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final isNetwork = failure.code == ImportErrorCode.networkUnavailable;
    final isUnsupported = failure.code == ImportErrorCode.unsupportedSource;
    final title = isNetwork
        ? 'تعذر الاتصال'
        : (isUnsupported ? 'المصدر غير مدعوم' : null);
    final description = isNetwork
        ? 'تحقق من اتصال الإنترنت ثم حاول مجددًا.'
        : (isUnsupported
              ? 'لا يمكن لـ Voxa تنزيل الوسائط من هذا المصدر حاليًا.'
              : failure.userMessage);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.errorContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.error.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: context.colors.error,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null) ...[
                      Text(
                        title,
                        style: TextStyle(
                          color: context.colors.onSurface,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      description,
                      style: TextStyle(
                        color: title == null
                            ? context.colors.onSurface
                            : context.colors.onSurfaceVariant,
                        fontSize: 13,
                        fontWeight: title == null
                            ? FontWeight.w500
                            : FontWeight.w400,
                        height: 1.4,
                      ),
                    ),
                    if (title != null &&
                        failure.userMessage != description) ...[
                      const SizedBox(height: 4),
                      Text(
                        failure.userMessage,
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (kDebugMode) ...[
            const SizedBox(height: 6),
            Text(
              '${failure.code.wireName} • ${failure.stage}',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontSize: 12,
                fontFamily: 'IBMPlexMono',
              ),
            ),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('إعادة المحاولة'),
              style: OutlinedButton.styleFrom(
                foregroundColor: context.colors.onSurface,
                side: BorderSide(color: context.colors.outlineVariant),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Builds a concise Arabic summary of available audio/video option counts
/// for the preview card, e.g. `2 صيغ صوتية • 1 فيديو`. Pass [translate] to
/// localize each count independently for the active language.
String formatPreviewCountsSummary(
  ResolvedMediaSource source, {
  String Function(String)? translate,
}) {
  final t = translate ?? (s) => s;
  final audioCount = source.audioFormats.where((f) => f.isSupported).length;
  final videoCount = source.videoFormats.where((f) => f.isSupported).length;
  final parts = <String>[];
  if (audioCount > 0) {
    final label = audioCount == 1
        ? '1 صيغة صوتية'
        : (audioCount == 2 ? '2 صيغتان صوتيتان' : '$audioCount صيغ صوتية');
    parts.add(t(audioCount == 2 ? '2 صيغ صوتية' : label));
  }
  if (videoCount > 0) {
    parts.add(t('$videoCount فيديو'));
  }
  return parts.join(' • ');
}

class _SourcePreviewCard extends StatelessWidget {
  final ResolvedMediaSource source;
  final ImportJob? existingJob;
  final VoidCallback onChooseFormat;

  const _SourcePreviewCard({
    required this.source,
    required this.existingJob,
    required this.onChooseFormat,
  });

  @override
  Widget build(BuildContext context) {
    final hasFormats = source.supportedFormats.isNotEmpty;
    final canDownload = source.isDownloadable && hasFormats;
    final statusColor = canDownload
        ? context.colors.success
        : context.colors.tertiary;
    final statusText = canDownload ? 'متاح للتنزيل' : 'غير متاح للتنزيل';
    final countsSummary = formatPreviewCountsSummary(
      source,
      translate: (value) => tr(context, value),
    );
    final matchJob = existingJob;

    final metaParts = <String>[
      if ((source.author ?? '').trim().isNotEmpty) source.author!.trim(),
      if (source.duration != null) _formatDuration(source.duration!),
      if (source.contentLength != null && source.contentLength! > 0)
        _formatBytes(context, source.contentLength!),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: canDownload
              ? context.colors.primary.withValues(alpha: 0.4)
              : context.colors.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ThumbnailBox(
                thumbnailUrl: source.thumbnailUrl,
                type: source.type,
                width: 96,
                height: 72,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _StatusChip(
                          label: source.sourceDisplayName,
                          color: context.colors.primary,
                        ),
                        _StatusChip(label: statusText, color: statusColor),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      source.title,
                      autoDirection: true,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                    if (metaParts.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        metaParts.join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      source.type.displayLabel,
                      style: TextStyle(
                        color: context.colors.outline,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (source.metadataWarning != null) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: context.colors.tertiary,
                  size: 15,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    source.metadataWarning!,
                    style: TextStyle(
                      color: context.colors.onSurfaceVariant,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (!canDownload) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: context.colors.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'المصدر غير مدعوم',
                    style: TextStyle(
                      color: context.colors.onSurface,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'لا يمكن لـ Voxa تنزيل الوسائط من هذا المصدر حاليًا.',
                    style: TextStyle(
                      color: context.colors.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  if ((source.availabilityReason ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      source.availabilityReason!,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ] else ...[
            if (countsSummary.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: context.colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  countsSummary,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
            if (matchJob != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    matchJob.isActive
                        ? Icons.downloading_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 15,
                    color: matchJob.isActive
                        ? context.colors.primary
                        : context.colors.tertiary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    matchJob.isActive
                        ? 'هذا العنصر قيد التنزيل بالفعل'
                        : 'سبق تنزيل هذا العنصر',
                    style: TextStyle(
                      color: matchJob.isActive
                          ? context.colors.primary
                          : context.colors.tertiary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onChooseFormat,
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('اختيار جودة التنزيل'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThumbnailBox extends StatelessWidget {
  final String? thumbnailUrl;
  final MediaSourceType type;
  final double width;
  final double height;

  const _ThumbnailBox({
    required this.thumbnailUrl,
    required this.type,
    this.width = 88,
    this.height = 66,
  });

  @override
  Widget build(BuildContext context) {
    final fallbackIcon = switch (type) {
      MediaSourceType.youtubeLink => Icons.smart_display_rounded,
      MediaSourceType.localMediaFile => Icons.folder_open_rounded,
      _ => Icons.audiotrack_rounded,
    };

    Widget fallback() => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        fallbackIcon,
        color: context.colors.primary,
        size: width < 64 ? 22 : 30,
      ),
    );

    if (thumbnailUrl == null || thumbnailUrl!.isEmpty) {
      return fallback();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        thumbnailUrl!,
        width: width,
        height: height,
        fit: BoxFit.cover,
        // Decode at the display width (physical pixels) instead of the
        // original video thumbnail resolution; rows can show many of these.
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
            .round()
            .clamp(64, 480),
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    // Quiet meta: a small status dot carries the color, the label stays text.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.colors.onSurfaceVariant,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final int count;
  const _SectionTitle({required this.title, required this.count});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Text(
          '$count',
          style: TextStyle(
            color: context.colors.onSurfaceVariant,
            fontSize: 13,
            fontFamily: 'IBMPlexMono',
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _ImportEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _ImportEmptyState({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: context.colors.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: context.colors.primaryContainer.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: context.colors.primary, size: 24),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            description,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.colors.onSurfaceVariant,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveJobCard extends StatelessWidget {
  final ImportJob job;
  final bool highlighted;
  final VoidCallback onCancel;
  const _ActiveJobCard({
    required this.job,
    required this.highlighted,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    // Never show 100% while the job is still active; completion is only shown
    // once the provider actually reports `completed`.
    final progress = job.progress?.clamp(0.0, 0.99).toDouble();
    final supportsProgress =
        job.status == ImportStatus.downloading ||
        job.status == ImportStatus.muxing ||
        job.status == ImportStatus.saving;
    final indeterminate = !supportsProgress || progress == null;
    final percent = progress == null
        ? null
        : '${(progress * 100).toStringAsFixed(0)}%';
    final telemetry = _telemetryLine(context, job, percent);
    final accent = switch (job.status) {
      ImportStatus.muxing || ImportStatus.converting => context.colors.tertiary,
      ImportStatus.saving || ImportStatus.indexing => context.colors.success,
      _ => context.colors.primary,
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlighted
              ? context.colors.primary
              : accent.withValues(alpha: 0.45),
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ThumbnailBox(
                thumbnailUrl: job.thumbnailUrl,
                type: job.sourceType,
                width: 56,
                height: 42,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.displayTitle,
                      autoDirection: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _activeFormatLine(context, job),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.primary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onCancel,
                tooltip: tr(context, 'إلغاء'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, color: context.colors.error),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: indeterminate ? null : progress,
              minHeight: 5,
              backgroundColor: context.colors.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation(context.colors.primary),
            ),
          ),
          if (telemetry.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              telemetry,
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontSize: 12,
                fontFamily: 'IBMPlexMono',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryJobCard extends StatelessWidget {
  final ImportJob job;
  final bool highlighted;
  final bool added;
  final bool adding;
  final VoidCallback onPlay;
  final VoidCallback onAdd;
  final VoidCallback onRetryIndex;
  final VoidCallback onRetry;
  final VoidCallback onRemoveFromHistory;
  final VoidCallback onDeleteFile;

  const _HistoryJobCard({
    required this.job,
    required this.highlighted,
    required this.added,
    required this.adding,
    required this.onPlay,
    required this.onAdd,
    required this.onRetryIndex,
    required this.onRetry,
    required this.onRemoveFromHistory,
    required this.onDeleteFile,
  });

  @override
  Widget build(BuildContext context) {
    final isCompleted = job.status == ImportStatus.completed;
    final statusColor = switch (job.status) {
      ImportStatus.completed => context.colors.success,
      ImportStatus.failed => context.colors.error,
      _ => context.colors.outline,
    };
    final statusText = _statusLabel(job.status);
    final subtitleParts = <String>[
      if ((job.artist ?? '').trim().isNotEmpty) job.artist!.trim(),
      if ((job.selectedFormat?.label ?? '').isNotEmpty)
        tr(context, job.selectedFormat!.label),
      if (job.totalBytes != null && job.totalBytes! > 0)
        _formatBytes(context, job.totalBytes!),
      if (job.completedAt != null) _formatDate(job.completedAt!),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlighted
              ? context.colors.primary
              : context.colors.outlineVariant.withValues(alpha: 0.5),
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ThumbnailBox(
                thumbnailUrl: job.thumbnailUrl,
                type: job.sourceType,
                width: 52,
                height: 52,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.displayTitle,
                      autoDirection: true,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (subtitleParts.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitleParts.join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (isCompleted)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 16,
                            color: context.colors.success,
                          ),
                        _StatusChip(label: statusText, color: statusColor),
                        if ((job.selectedFormat?.label ?? '').isNotEmpty)
                          _StatusChip(
                            label: tr(context, job.selectedFormat!.label),
                            color: context.colors.primary,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (job.status == ImportStatus.failed &&
              (job.error ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              job.error!,
              style: TextStyle(
                color: context.colors.error,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
          if (job.status == ImportStatus.completed &&
              job.libraryIndexingFailed) ...[
            const SizedBox(height: 8),
            Text(
              job.libraryIndexingWarning ?? ImportJob.indexingWarningMessage,
              style: TextStyle(
                color: context.colors.tertiary,
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          if (job.status == ImportStatus.completed && job.filePath != null) ...[
            const SizedBox(height: 6),
            Text(
              (job.extension ?? '').isEmpty
                  ? job.filePath!
                  : '${job.extension!.toUpperCase()} • ${_fileName(job.filePath!)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: context.colors.outline,
                fontSize: 12,
                fontFamily: 'IBMPlexMono',
              ),
            ),
            const SizedBox(height: 3),
            Text(
              job.isShared ? 'الموقع: Music/Voxa' : 'الموقع: مجلد Voxa الخاص',
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (job.isCompleted && job.filePath != null)
                      FilledButton.icon(
                        onPressed: onPlay,
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('تشغيل'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                      ),
                    if (job.isCompleted && job.filePath != null)
                      OutlinedButton.icon(
                        onPressed: added || adding ? null : onAdd,
                        icon: Icon(
                          added
                              ? Icons.check_circle_outline_rounded
                              : Icons.library_add_rounded,
                          size: 18,
                        ),
                        label: Text(
                          adding
                              ? 'جارٍ الإضافة...'
                              : (added ? 'في المكتبة' : 'المكتبة'),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: context.colors.primary,
                          disabledForegroundColor: context.colors.success,
                          side: BorderSide(
                            color: context.colors.outlineVariant,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    if (job.isCompleted && job.libraryIndexingFailed)
                      OutlinedButton.icon(
                        onPressed: onRetryIndex,
                        icon: const Icon(Icons.library_add_rounded, size: 18),
                        label: const Text('إعادة إضافة للمكتبة'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: context.colors.tertiary,
                          side: BorderSide(
                            color: context.colors.outlineVariant,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    if (job.canRetry)
                      OutlinedButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('إعادة المحاولة'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: context.colors.primary,
                          side: BorderSide(
                            color: context.colors.outlineVariant,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onRemoveFromHistory,
                tooltip: tr(context, 'إزالة من السجل'),
                icon: Icon(
                  Icons.playlist_remove_rounded,
                  color: context.colors.onSurfaceVariant,
                ),
              ),
              if (job.filePath != null)
                IconButton(
                  onPressed: onDeleteFile,
                  tooltip: tr(context, 'حذف الملف الصوتي'),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: context.colors.error,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

String _activeFormatLine(BuildContext context, ImportJob job) {
  final fmt = job.selectedFormat;
  final progress = job.progress;
  final statusText = job.status == ImportStatus.saving && progress != null
      ? tr(
          context,
          'جار الحفظ في مجلد Voxa... ${(progress * 100).clamp(0, 100).toStringAsFixed(0)}%',
        )
      : tr(context, _statusLabel(job.status));
  if (fmt == null) return statusText;
  final label = tr(context, fmt.label);
  final qualityRaw = (fmt.qualityLabel ?? '').trim();
  final quality = qualityRaw.isEmpty ? '' : tr(context, qualityRaw);
  final formatTag = quality.isNotEmpty && !label.contains(quality)
      ? '$label • $quality'
      : label;
  return '$statusText • $formatTag';
}

String _statusLabel(ImportStatus status) => switch (status) {
  ImportStatus.received => 'جارٍ التحضير',
  ImportStatus.validating => 'جارٍ التحقق من الرابط...',
  ImportStatus.resolving => 'جارٍ تحليل المصدر...',
  ImportStatus.previewReady => 'جاهز للتنزيل',
  ImportStatus.awaitingFormat => 'جاهز للتنزيل',
  ImportStatus.downloading => 'جارٍ التنزيل...',
  ImportStatus.muxing => 'جارٍ دمج الصوت والفيديو...',
  ImportStatus.converting => 'جارٍ معالجة الصيغة...',
  ImportStatus.saving => 'جارٍ حفظ الملف...',
  ImportStatus.indexing => 'جارٍ إضافته إلى المكتبة...',
  ImportStatus.completed => 'اكتمل التنزيل',
  ImportStatus.failed => 'فشل التنزيل',
  ImportStatus.cancelled => 'تم الإلغاء',
};

/// Whether this job's saved file is a video that should open in the video
/// player rather than the audio player.
bool _isVideoJob(ImportJob job) {
  final format = job.selectedFormat;
  if (format != null) return format.mediaKind != MediaTrackKind.audio;
  final ext = (job.extension ?? '').trim().toLowerCase();
  const videoContainers = {'mp4', 'mov', 'mkv', 'm4v', 'avi', 'webm'};
  return videoContainers.contains(ext);
}

String _telemetryLine(BuildContext context, ImportJob job, String? percent) {
  final parts = <String>[];
  if (job.bytesReceived > 0) {
    if (job.totalBytes != null && job.totalBytes! > 0) {
      parts.add(
        '${_formatBytes(context, job.bytesReceived)} / ${_formatBytes(context, job.totalBytes!)}',
      );
    } else {
      parts.add(_formatBytes(context, job.bytesReceived));
    }
  }
  if (percent != null) parts.add(percent);
  if (job.bytesPerSecond != null && job.bytesPerSecond! > 0) {
    parts.add(_formatSpeed(context, job.bytesPerSecond!));
  }
  if (job.estimatedRemaining != null &&
      job.estimatedRemaining! > Duration.zero) {
    parts.add(
      tr(context, 'متبقي ~${_formatDuration(job.estimatedRemaining!)}'),
    );
  }
  return parts.join(' • ');
}

String _formatBytes(BuildContext context, int bytes) {
  if (bytes < 1024) return tr(context, '$bytes بايت');
  final kb = bytes / 1024;
  if (kb < 1024) return tr(context, '${kb.toStringAsFixed(1)} ك.ب');
  final mb = kb / 1024;
  return tr(context, '${mb.toStringAsFixed(1)} م.ب');
}

String _formatSpeed(BuildContext context, double bps) {
  if (bps < 1024) return tr(context, '${bps.toStringAsFixed(0)} ب/ث');
  final kbps = bps / 1024;
  if (kbps < 1024) return tr(context, '${kbps.toStringAsFixed(1)} ك.ب/ث');
  final mbps = kbps / 1024;
  return tr(context, '${mbps.toStringAsFixed(2)} م.ب/ث');
}

String _formatDuration(Duration d) {
  final hours = d.inHours;
  final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mins:$secs' : '$mins:$secs';
}

String _formatDate(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}/${two(date.month)}/${two(date.day)} ${two(date.hour)}:${two(date.minute)}';
}

String _fileName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}
