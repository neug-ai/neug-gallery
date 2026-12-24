import 'package:aves/model/entry/entry.dart';
import 'package:aves/services/ios_photos.dart';
import 'package:aves/widgets/face/gallery_media.dart';
import 'package:aves/widgets/viewer/details/photo_labels_card.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Future<bool> performPhotoAction(BuildContext context, String action, List<AvesEntry> photos) async {
  final entry = photos.first;
  final args = <String, Object>{
    'uri': entry.uri,
    'uris': [for (final photo in photos) photo.uri],
  };
  try {
    var method = action;
    if (action == 'date') {
      final initial = entry.bestDate ?? DateTime.now();
      final date = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime(1), lastDate: DateTime(9999));
      if (date == null || !context.mounted) return false;
      final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
      if (time == null) return false;
      args['date'] = DateTime(date.year, date.month, date.day, time.hour, time.minute).millisecondsSinceEpoch;
      method = 'edit';
    } else if (action == 'copyLocation') {
      final others = context.gallery.sortedEntriesByDate.where((photo) => photo.hasGps && !photos.contains(photo)).toList();
      if (others.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('没有其他带地点的照片')));
        return false;
      }
      final source = await showModalBottomSheet<AvesEntry>(
        context: context,
        useSafeArea: true,
        builder: (context) => GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 4, mainAxisSpacing: 4),
          itemCount: others.length,
          itemBuilder: (context, i) => InkWell(
            onTap: () => Navigator.pop(context, others[i]),
            child: PhotoKitImage(photo: others[i]),
          ),
        ),
      );
      if (source == null) return false;
      args['latitude'] = source.catalogMetadata!.latitude!;
      args['longitude'] = source.catalogMetadata!.longitude!;
      method = 'edit';
    } else if (action == 'location') {
      final point = await iosPhotos.invokeMapMethod<String, double>('pickLocation', args);
      if (point == null) return false;
      args.addAll(point);
      method = 'edit';
    } else if (action == 'removeLocation') {
      args['removeLocation'] = true;
      method = 'edit';
    }
    if (!context.mounted) return false;
    final prompt = switch (action) {
      'delete' => '从系统相册删除选中的 ${photos.length} 项？可以在系统“照片”的“最近删除”中恢复。',
      'copy' => '将画面另存为 JPEG，移除原文件的定位、相机等信息。原图不变，画面中的个人信息仍会保留。',
      'location' || 'copyLocation' => '将 ${photos.length} 项的位置设为 ${(args['latitude'] as double).toStringAsFixed(5)}, ${(args['longitude'] as double).toStringAsFixed(5)}？',
      'removeLocation' => '清除系统相册中这张照片的拍摄地点？',
      'date' => '修改系统相册中 ${photos.length} 项的拍摄时间？',
      _ => null,
    };
    if (prompt != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(prompt),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认')),
          ],
        ),
      );
      if (confirmed != true) return false;
    }
    final result = await iosPhotos.invokeMethod<Object?>(method, args);
    if (result is String && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('原始文件信息'),
          content: SingleChildScrollView(child: SelectableText(result)),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭'))],
        ),
      );
    }
    return result == true;
  } on PlatformException catch (error) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message ?? '无法完成操作')));
    return false;
  }
}

class PhotoDetails extends StatefulWidget {
  final List<AvesEntry> photos;
  final AvesEntry initial;
  final Future<void> Function() refresh;
  const new({super.key, required this.photos, required this.initial, required this.refresh});

  @override
  State<PhotoDetails> createState() => _PhotoDetailsState();
}

class _PhotoDetailsState extends State<PhotoDetails> {
  late AvesEntry photo = widget.initial;
  late final PageController _pages = PageController(initialPage: widget.photos.indexOf(photo));
  bool _busy = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _act(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final modified = await performPhotoAction(context, action, [photo]);
      if (!mounted || !modified) return;
      final navigator = Navigator.of(context);
      navigator.popUntil((route) => route.isFirst);
      await widget.refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final video = photo.mimeType.startsWith('video/');
    final live = photo.catalogMetadata?.isMotionPhoto ?? false;
    final metadata = photo.catalogMetadata;
    final date = photo.bestDate;
    return Scaffold(
      appBar: AppBar(
        title: Text(photo.sourceTitle ?? '照片'),
        actions: [
          IconButton(tooltip: '分享', icon: const Icon(Icons.ios_share), onPressed: () => _act('share')),
          IconButton(tooltip: '删除', icon: const Icon(Icons.delete_outline), onPressed: () => _act('delete')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: PageView.builder(
              controller: _pages,
              onPageChanged: (index) => setState(() => photo = widget.photos[index]),
              itemCount: widget.photos.length,
              itemBuilder: (context, index) => InteractiveViewer(
                child: PhotoKitImage(photo: widget.photos[index], pixels: 1600, fit: BoxFit.contain),
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (video || live) FilledButton.icon(icon: const Icon(Icons.play_arrow), label: Text(video ? '播放视频' : '播放实况照片'), onPressed: () => _act('play')),
          ListTile(
            leading: const Icon(Icons.calendar_today),
            title: Text(date == null ? '添加拍摄时间' : date.toString().split('.').first),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _act('date'),
          ),
          ListTile(
            leading: const Icon(Icons.location_on_outlined),
            title: Text(photo.hasGps ? '${metadata!.latitude!.toStringAsFixed(5)}, ${metadata.longitude!.toStringAsFixed(5)}' : '添加拍摄地点'),
            subtitle: photo.hasGps ? _Address(key: ValueKey(photo.uri), photo: photo) : null,
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _act('location'),
          ),
          TextButton(onPressed: () => _act('copyLocation'), child: const Text('从其他照片复制地点')),
          if (photo.hasGps) TextButton(onPressed: () => _act('removeLocation'), child: const Text('移除地点')),
          if (!video) PhotoLabelsCard(key: ValueKey(photo.uri), entry: photo),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text('${photo.width} × ${photo.height} · ${photo.mimeType}'),
            subtitle: video ? null : const Text('查看原始文件信息'),
            onTap: video ? null : () => _act('metadata'),
          ),
          if (!video) TextButton(onPressed: () => _act('copy'), child: const Text('创建隐私副本')),
        ],
      ),
    );
  }
}

class _Address extends StatefulWidget {
  final AvesEntry photo;
  const new({required super.key, required this.photo});
  @override
  State<_Address> createState() => _AddressState();
}

class _AddressState extends State<_Address> {
  late final _address = context.read<IosLibrary>().resolve(widget.photo);
  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _address,
    builder: (context, snapshot) => Text(widget.photo.addressDetails?.addressLine ?? (snapshot.connectionState == ConnectionState.done ? '未获取到地名' : '正在查询地名…')),
  );
}
