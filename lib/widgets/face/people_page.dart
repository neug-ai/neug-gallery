import 'dart:async';
import 'dart:io';

import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/face/face_index.dart';
import 'package:aves/widgets/face/gallery_media.dart';
import 'package:aves/model/source/events.dart';
import 'package:aves/services/explore/local_photo_tag_service.dart';
import 'package:aves/widgets/common/basic/draggable_scrollbar/notifications.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/navigation/nav_bar/nav_bar.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class PeoplePage extends StatefulWidget {
  static const routeName = '/people';

  const new({super.key});

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  Object? _error;
  final _subscriptions = <StreamSubscription>[];

  @override
  void initState() {
    super.initState();
    final events = context.gallery.eventBus;
    _subscriptions.addAll([
      events.on<EntryAddedEvent>().listen((_) => _refresh()),
      events.on<EntryRemovedEvent>().listen((_) => _refresh()),
      events.on<EntryMovedEvent>().listen((_) => _refresh()),
      events.on<EntryRefreshedEvent>().listen((_) => _refresh()),
      events.on<FilterVisibilityChangedEvent>().listen((_) => _refresh()),
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    try {
      await faceIndex.refresh(context.gallery);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _scan() async {
    if (faceIndex.scanning) {
      faceIndex.stop();
      return;
    }
    try {
      setState(() => _error = null);
      await faceIndex.scan(context.gallery);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _startTagging() async {
    final tagger = LocalPhotoTagService.instance;
    if (tagger.running) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('在本机给照片打标签？'),
        content: const Text('首次需要下载约 330 MB 的 LFM2.5-VL 模型到应用私有目录。随后只在本机分析可见照片的缩略图，标签和简短描述保存在 NeuG；照片不会上传。可随时停止，已完成的结果会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('开始')),
        ],
      ),
    );
    if (confirmed == true && mounted) unawaited(tagger.scan(context.gallery));
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.faceClear),
        content: Text(context.l10n.faceClearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancelTooltip),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.clearTooltip),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await faceIndex.clear();
      } catch (error) {
        if (mounted) setState(() => _error = error);
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: faceIndex,
    builder: (context, _) {
      final albums = faceIndex.albums.where((album) => album.photos.length > 1 || context.usesPhotoKit).toList();
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      return AvesScaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text(
            context.l10n.modernGalleryLibrary,
          ),
          actions: [
            IconButton(
              tooltip: faceIndex.scanning ? context.l10n.faceScanStop : context.l10n.faceScan,
              onPressed: _scan,
              icon: Icon(
                faceIndex.scanning ? LucideIcons.circleStop : LucideIcons.scanFace,
              ),
            ),
            IconButton(
              tooltip: '端侧打标签',
              onPressed: _startTagging,
              icon: const Icon(LucideIcons.tags),
            ),
            IconButton(
              tooltip: context.l10n.faceClear,
              onPressed: _clear,
              icon: const Icon(LucideIcons.trash2),
            ),
          ],
        ),
        body: Column(
          children: [
            ValueListenableBuilder<String?>(
              valueListenable: LocalPhotoTagService.instance.progress,
              builder: (context, status, _) {
                if (status == null) return const SizedBox.shrink();
                final tagger = LocalPhotoTagService.instance;
                return Semantics(
                  liveRegion: true,
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: colors.surfaceContainerHigh, borderRadius: BorderRadius.circular(20)),
                    child: Row(
                      children: [
                        Icon(LucideIcons.tags, color: colors.primary),
                        const SizedBox(width: 12),
                        Expanded(child: Text(status, style: theme.textTheme.bodyMedium)),
                        if (tagger.running) TextButton(onPressed: tagger.stop, child: const Text('停止')) else IconButton(onPressed: () => tagger.progress.value = null, icon: const Icon(LucideIcons.x), tooltip: '关闭提示'),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (faceIndex.scanning)
              LinearProgressIndicator(
                value: faceIndex.total == 0 ? null : faceIndex.done / faceIndex.total,
              ),
            if (faceIndex.scanning || faceIndex.done > 0)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  context.l10n.faceScanProgress(
                    faceIndex.done,
                    faceIndex.total,
                  ),
                ),
              ),
            if (faceIndex.errors > 0)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(context.l10n.faceScanErrors(faceIndex.errors)),
              ),
            if (!faceIndex.scanning && albums.any((album) => album.coverPath == null))
              Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: _scan,
                  icon: const Icon(LucideIcons.scanFace),
                  label: Text(context.l10n.faceScan),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('$_error'),
              ),
            Expanded(
              child: albums.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(LucideIcons.usersRound, size: 56),
                            const SizedBox(height: 16),
                            Text(
                              faceIndex.albums.isEmpty ? context.l10n.faceScanEmpty : context.l10n.faceScanSingleFacesHidden,
                              textAlign: TextAlign.center,
                            ),
                            if (faceIndex.albums.isEmpty) ...[
                              const SizedBox(height: 16),
                              FilledButton(
                                onPressed: faceIndex.scanning ? null : _scan,
                                child: Text(context.l10n.faceScan),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) => GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, AppBottomNavBar.chinaHeight + 20),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: constraints.maxWidth >= 800 ? 5 : 3,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: .74,
                        ),
                        itemCount: albums.length,
                        itemBuilder: (context, index) => _PersonCard(album: albums[index]),
                      ),
                    ),
            ),
          ],
        ),
        bottomNavigationBar: context.usesPhotoKit
            ? null
            : const AppBottomNavBar(
                events: Stream<DraggableScrollbarEvent>.empty(),
              ),
        extendBody: true,
      );
    },
  );
}

class _PersonCard extends StatelessWidget {
  final PersonAlbum album;

  const new({required this.album});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [BoxShadow(color: colors.shadow.withValues(alpha: .10), blurRadius: 16, offset: const Offset(0, 5))],
      ),
      child: Material(
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(24),
        color: colors.surfaceContainerHigh,
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonPhotosPage(personId: album.id))),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (album.coverPath == null)
                Icon(LucideIcons.userRound, size: 50, color: colors.onSurfaceVariant)
              else
                Image.file(
                  File(album.coverPath!),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Icon(LucideIcons.userRound, size: 50, color: colors.onSurfaceVariant),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(12, 28, 12, 12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Colors.black.withValues(alpha: .72), Colors.transparent],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        album.name ?? context.l10n.faceUnnamed,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.facePhotoCount(album.photos.length),
                        style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: .82)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PersonPhotosPage extends StatelessWidget {
  final int personId;

  const new({super.key, required this.personId});

  Future<void> _rename(BuildContext context, PersonAlbum album) async {
    var currentName = album.name ?? '';
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.faceRename),
        content: TextFormField(
          initialValue: currentName,
          onChanged: (value) => currentName = value,
          autofocus: true,
          maxLength: 60,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.cancelTooltip),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, currentName),
            child: Text(context.l10n.saveTooltip),
          ),
        ],
      ),
    );
    if (name != null) {
      try {
        await faceIndex.rename(personId, name);
        if (context.mounted && faceIndex.albums.every((item) => item.id != personId)) Navigator.pop(context);
      } catch (error) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _merge(BuildContext context, PersonAlbum album) async {
    final sourceUris = album.photos.map((photo) => photo.uri).toSet();
    final candidates = faceIndex.albums.where((item) => item.id != personId).toList();
    if (candidates.isEmpty) return;
    final target = await showDialog<PersonAlbum>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.faceMerge),
        content: SizedBox(
          width: 360,
          height: 360,
          child: ListView.builder(
            itemCount: candidates.length,
            itemBuilder: (_, index) {
              final candidate = candidates[index];
              final conflict = candidate.photos.any((photo) => sourceUris.contains(photo.uri));
              return ListTile(
                leading: candidate.coverPath == null
                    ? const Icon(LucideIcons.userRound)
                    : SizedBox(
                        width: 48,
                        height: 48,
                        child: Image.file(File(candidate.coverPath!), fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(LucideIcons.userRound)),
                      ),
                title: Text(candidate.name ?? context.l10n.faceUnnamed),
                subtitle: Text(conflict ? context.l10n.faceMergeConflict : context.l10n.facePhotoCount(candidate.photos.length)),
                onTap: conflict ? null : () => Navigator.pop(dialogContext, candidate),
              );
            },
          ),
        ),
      ),
    );
    if (target == null || !context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.faceMerge),
        content: Text('${album.name ?? context.l10n.faceUnnamed} → ${target.name ?? context.l10n.faceUnnamed}\n${context.l10n.faceMergeConfirm}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.l10n.cancelTooltip)),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(context.l10n.faceMerge)),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await faceIndex.merge(personId, target.id);
      if (context.mounted) Navigator.pop(context);
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: faceIndex,
    builder: (context, _) {
      final album = faceIndex.albums.where((item) => item.id == personId).firstOrNull;
      final photos = album?.photos ?? const <AvesEntry>[];
      return AvesScaffold(
        appBar: AppBar(
          title: Text(
            album?.name ?? context.l10n.faceUnnamed,
          ),
          actions: [
            if (album != null)
              IconButton(
                onPressed: () => _rename(context, album),
                tooltip: context.l10n.faceRename,
                icon: const Icon(LucideIcons.pencil),
              ),
            if (album != null && faceIndex.albums.length > 1)
              IconButton(
                onPressed: faceIndex.scanning ? null : () => _merge(context, album),
                tooltip: context.l10n.faceMerge,
                icon: const Icon(LucideIcons.merge),
              ),
          ],
        ),
        body: GridView.builder(
          padding: const EdgeInsets.all(2),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          itemCount: photos.length,
          itemBuilder: (context, index) {
            final entry = photos[index];
            return InkWell(
              onTap: () => openGalleryPhoto(context, photos, entry),
              child: LayoutBuilder(
                builder: (context, constraints) => galleryThumbnail(context, entry, constraints.maxWidth),
              ),
            );
          },
        ),
      );
    },
  );
}
