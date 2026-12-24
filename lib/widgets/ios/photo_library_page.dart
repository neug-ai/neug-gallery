import 'dart:async';

import 'package:aves/app_flavor.dart';
import 'package:aves/l10n/l10n.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/explore/photo_labels.dart';
import 'package:aves/model/face/face_index.dart';
import 'package:aves/services/explore/local_photo_tag_service.dart';
import 'package:aves/services/ios_photos.dart';
import 'package:aves/services/location/photon_location_service.dart';
import 'package:aves/widgets/face/caption_search_page.dart';
import 'package:aves/widgets/face/explore_page.dart';
import 'package:aves/widgets/face/gallery_media.dart';
import 'package:aves/widgets/face/people_page.dart';
import 'package:aves/widgets/ios/photo_details.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class IosAvesApp extends StatefulWidget {
  const new({super.key});

  @override
  State<IosAvesApp> createState() => _IosAvesAppState();
}

class _IosAvesAppState extends State<IosAvesApp> with WidgetsBindingObserver {
  final _library = IosLibrary();
  final _navigator = GlobalKey<NavigatorState>();
  final _selected = <String>{};
  int _page = 0;
  int _request = 0;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _library.setPhoton(null);
    _library.eventBus.destroy();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _toggleBackupMap(BuildContext context) async {
    if (_library.usePhoton) {
      setState(() => _library.setPhoton(null));
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已关闭备用地点查询')));
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('允许使用备用地点查询？'),
        content: const Text('查看照片详情或按地点搜索时，如果 Apple 没有返回地名，应用会把相关照片的坐标发送给 Photon 查询地址。此设置仅在本次运行期间有效，可再次点地图图标关闭。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('允许')),
        ],
      ),
    );
    if (mounted && accepted == true) setState(() => _library.setPhoton(PhotonLocationService(userAgent: 'NeuG Gallery')));
  }

  Future<void> _refresh() async {
    final request = ++_request;
    try {
      final photos = await IosLibrary.list();
      if (!mounted || request != _request) return;
      final visible = {for (final photo in photos) photo.uri};
      if (_library.visibleEntries.any((entry) => !visible.contains(entry.uri))) _closeRestrictedViews();
      _selected.retainAll(visible);
      _library.replace(photos);
      setState(() {
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      _closeRestrictedViews();
      _library.replace([]);
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _closeRestrictedViews() {
    faceIndex.hideAlbums();
    LocalPhotoTagService.instance.stop();
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _selected.clear();
    _page = 0;
  }

  void _openPhoto(BuildContext context, List<AvesEntry> photos, AvesEntry photo) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PhotoDetails(photos: photos, initial: photo, refresh: _refresh),
      ),
    );
  }

  void _select(AvesEntry photo) => setState(() {
    if (!_selected.remove(photo.uri)) _selected.add(photo.uri);
  });

  Future<void> _bulk(BuildContext context, String action) async {
    final photos = _library.visibleEntries.where((item) => _selected.contains(item.uri)).toList();
    if (photos.isNotEmpty && await performPhotoAction(context, action, photos) && mounted) {
      setState(_selected.clear);
      await _refresh();
    }
  }

  Widget _grid(BuildContext context) {
    final photos = _library.sortedEntriesByDate;
    final selecting = _selected.isNotEmpty;
    final error = _error;
    return Scaffold(
      appBar: AppBar(
        leading: selecting
            ? IconButton(onPressed: () => setState(_selected.clear), icon: const Icon(Icons.close))
            : IconButton(
                tooltip: '关于 NeuG Gallery',
                icon: const Icon(Icons.info_outline),
                onPressed: () => showAboutDialog(
                  context: context,
                  applicationName: 'NeuG Gallery',
                  applicationLegalese: '基于 Aves 开发，独立维护。\nAves © 2020 Thibault Deckers\nBSD 3-Clause · github.com/deckerst/aves',
                ),
              ),
        title: Text(selecting ? '已选 ${_selected.length} 项' : 'NeuG Gallery'),
        actions: selecting
            ? [
                IconButton(tooltip: '调整时间', icon: const Icon(Icons.calendar_today), onPressed: () => _bulk(context, 'date')),
                PopupMenuButton<String>(
                  tooltip: '调整地点',
                  icon: const Icon(Icons.location_on_outlined),
                  onSelected: (action) => _bulk(context, action),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'location', child: Text('在地图上选点')),
                    PopupMenuItem(value: 'copyLocation', child: Text('从其他照片复制地点')),
                  ],
                ),
                IconButton(tooltip: '删除', icon: const Icon(Icons.delete_outline), onPressed: () => _bulk(context, 'delete')),
              ]
            : [
                IconButton(
                  tooltip: _library.usePhoton ? '关闭备用地点查询' : '启用备用地点查询',
                  icon: Icon(_library.usePhoton ? Icons.map : Icons.map_outlined),
                  onPressed: () => _toggleBackupMap(context),
                ),
                IconButton(tooltip: '刷新系统相册', icon: const Icon(Icons.refresh), onPressed: _refresh),
                IconButton(
                  key: const ValueKey('ios-caption-search'),
                  tooltip: '搜索照片描述',
                  icon: const Icon(Icons.search),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => CaptionSearchPage(
                        search: (text) => const PhotoLabelsStore().searchCaptions(text, IosLibrary.list),
                        thumbnail: (_, photo) => PhotoKitImage(photo: photo),
                        openPhoto: _openPhoto,
                      ),
                    ),
                  ),
                ),
              ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Center(child: Text(error is PlatformException && error.code == 'permission' ? '请在 iOS 设置中允许 NeuG Gallery 访问照片，然后返回相册。' : '读取系统相册失败，请刷新重试。'))
          : photos.isEmpty
          ? const Center(child: Text('系统相册中还没有可供 NeuG Gallery 访问的照片。'))
          : RefreshIndicator(
              onRefresh: _refresh,
              child: GridView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(4),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 4, crossAxisSpacing: 4),
                itemCount: photos.length,
                itemBuilder: (context, index) {
                  final photo = photos[index];
                  return Semantics(
                    label: photo.sourceTitle ?? '照片',
                    button: true,
                    child: InkWell(
                      onLongPress: () => _select(photo),
                      onTap: () => selecting ? _select(photo) : _openPhoto(context, photos, photo),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PhotoKitImage(photo: photo),
                          if (photo.durationMillis != null || (photo.catalogMetadata?.isMotionPhoto ?? false))
                            const Align(
                              alignment: Alignment.bottomLeft,
                              child: Icon(Icons.play_circle, color: Colors.white),
                            ),
                          if (_selected.contains(photo.uri))
                            const ColoredBox(
                              color: Colors.black38,
                              child: Icon(Icons.check_circle, color: Colors.white),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider<AppFlavor>.value(value: AppFlavor.china),
      Provider<IosLibrary>.value(value: _library),
      Provider<PhotoKitViewer>.value(value: PhotoKitViewer(_openPhoto)),
    ],
    child: MaterialApp(
      navigatorKey: _navigator,
      title: 'NeuG Gallery',
      localizationsDelegates: const [
        ...AppLocalizations.localizationsDelegates,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: switch (_page) {
            1 => const PeoplePage(),
            2 => const ExplorePage(),
            _ => _grid(context),
          },
          bottomNavigationBar: _error != null || _loading || _selected.isNotEmpty
              ? null
              : NavigationBar(
                  selectedIndex: _page,
                  onDestinationSelected: (page) => setState(() => _page = page),
                  destinations: const [
                    NavigationDestination(icon: Icon(Icons.photo_library_outlined), label: '照片'),
                    NavigationDestination(icon: Icon(Icons.people_outline), label: '图集'),
                    NavigationDestination(icon: Icon(Icons.explore_outlined), label: '探索'),
                  ],
                ),
        ),
      ),
    ),
  );
}
