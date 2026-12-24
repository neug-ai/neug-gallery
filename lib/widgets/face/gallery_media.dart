import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/model/source/gallery_photos.dart';
import 'package:aves/services/ios_photos.dart';
import 'package:aves/widgets/common/thumbnail/image.dart';
import 'package:aves/widgets/viewer/entry_viewer_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class PhotoKitViewer {
  final void Function(BuildContext, List<AvesEntry>, AvesEntry) open;
  const new(this.open);
}

extension GalleryContext on BuildContext {
  GalleryPhotos get gallery => read<IosLibrary?>() ?? read<CollectionSource>();
  bool get usesPhotoKit => read<IosLibrary?>() != null;
}

void openGalleryPhoto(BuildContext context, List<AvesEntry> photos, AvesEntry initialEntry) {
  if (context.usesPhotoKit) {
    context.read<PhotoKitViewer>().open(context, photos, initialEntry);
    return;
  }
  final collection = CollectionLens(source: context.read<CollectionSource>(), filters: {}, fixedSelection: photos, listenToSource: false, stackBursts: false, stackDevelopedRaws: false);
  Navigator.push(
    context,
    MaterialPageRoute(
      settings: const RouteSettings(name: EntryViewerPage.routeName),
      builder: (_) => EntryViewerPage(collection: collection, initialEntry: initialEntry),
    ),
  );
}

Widget galleryThumbnail(BuildContext context, AvesEntry entry, double extent) {
  final ratio = MediaQuery.devicePixelRatioOf(context);
  if (context.usesPhotoKit) return PhotoKitImage(photo: entry, pixels: (extent * ratio).round().clamp(120, 1024));
  return ThumbnailImage(entry: entry, extent: extent, devicePixelRatio: ratio, fit: BoxFit.cover);
}

class PhotoKitImage extends StatefulWidget {
  final AvesEntry photo;
  final int pixels;
  final BoxFit fit;
  const new({required this.photo, this.pixels = 320, this.fit = BoxFit.cover, super.key});

  @override
  State<PhotoKitImage> createState() => _PhotoKitImageState();
}

class _PhotoKitImageState extends State<PhotoKitImage> {
  late Future<Uint8List?> _bytes = IosLibrary.preview(widget.photo, widget.pixels);

  @override
  void didUpdateWidget(covariant PhotoKitImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo.uri != widget.photo.uri || oldWidget.photo.dateModifiedMillis != widget.photo.dateModifiedMillis || oldWidget.pixels != widget.pixels) {
      _bytes = IosLibrary.preview(widget.photo, widget.pixels);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const SizedBox.shrink();
      final bytes = snapshot.data;
      if (bytes == null) return const Center(child: Icon(Icons.broken_image_outlined, semanticLabel: '本机没有可读取的预览'));
      return Image.memory(bytes, fit: widget.fit);
    },
  );
}
