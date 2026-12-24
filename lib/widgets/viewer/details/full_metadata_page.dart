import 'package:aves/app_flavor.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_lens.dart';
import 'package:aves/widgets/common/basic/insets.dart';
import 'package:aves/widgets/common/basic/scaffold.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/identity/aves_filter_chip.dart';
import 'package:aves/widgets/viewer/action/entry_info_action_delegate.dart';
import 'package:aves/widgets/viewer/controls/notifications.dart';
import 'package:aves/widgets/viewer/info/color_section.dart';
import 'package:aves/widgets/viewer/info/embedded/embedded_data_opener.dart';
import 'package:aves/widgets/viewer/info/info_app_bar.dart';
import 'package:aves/widgets/viewer/info/metadata/metadata_dir.dart';
import 'package:aves/widgets/viewer/info/metadata/metadata_section.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const FullMetadataPage({
  super.key,
  required final CollectionLens? collection,
  required final AvesEntry entry,
  required final AFilterCallback onFilterSelection,
}) extends StatefulWidget {
  static const routeName = '/viewer/full_metadata';

  @override
  State<FullMetadataPage> createState() => _FullMetadataPageState();
}

class _FullMetadataPageState extends State<FullMetadataPage> {
  final EntryInfoActionDelegate _actionDelegate = EntryInfoActionDelegate();
  final ValueNotifier<Map<String, MetadataDirectory>> _metadataNotifier = ValueNotifier({});

  @override
  void dispose() {
    _metadataNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final minimalGallery = context.read<AppFlavor>() == .china;
    return AvesScaffold(
      body: GestureAreaProtectorStack(
        child: SafeArea(
          bottom: false,
          child: EmbeddedDataOpener(
            enabled: true,
            entry: widget.entry,
            child: NotificationListener<SelectFilterNotification>(
              onNotification: (notification) {
                widget.onFilterSelection(notification.filter);
                return true;
              },
              child: CustomScrollView(
                slivers: [
                  if (minimalGallery)
                    SliverAppBar(
                      leading: IconButton(
                        key: const Key('back-button'),
                        icon: const Icon(LucideIcons.arrowLeft),
                        onPressed: () => Navigator.maybeOf(context)?.pop(),
                        tooltip: context.l10n.viewerInfoBackToViewerTooltip,
                      ),
                      title: Text(
                        context.l10n.viewerDetailsFullMetadata,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                      surfaceTintColor: Colors.transparent,
                      elevation: 0,
                      scrolledUnderElevation: 0,
                      pinned: true,
                    )
                  else
                    InfoAppBar(
                      entry: widget.entry,
                      collection: widget.collection,
                      actionDelegate: _actionDelegate,
                      metadataNotifier: _metadataNotifier,
                      onBackPressed: () => Navigator.maybeOf(context)?.pop(),
                    ),
                  SliverPadding(
                    padding: minimalGallery ? EdgeInsets.zero : const EdgeInsets.fromLTRB(8, 8, 8, 0),
                    sliver: MetadataSectionSliver(
                      entry: widget.entry,
                      metadataNotifier: _metadataNotifier,
                    ),
                  ),
                  if (!minimalGallery && !settings.useTvLayout)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      sliver: ColorSectionSliver(entry: widget.entry),
                    ),
                  const BottomPaddingSliver(),
                ],
              ),
            ),
          ),
        ),
      ),
      resizeToAvoidBottomInset: false,
    );
  }
}
