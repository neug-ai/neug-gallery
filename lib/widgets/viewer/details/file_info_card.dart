import 'package:aves/app_flavor.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/props.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/utils/file_utils.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/viewer/details/details_card.dart';
import 'package:aves/widgets/viewer/info/common.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const FileInfoCard({
  super.key,
  required final AvesEntry entry,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final locale = settings.avesLocale;
    final extension = entry.extension?.replaceFirst('.', '').toUpperCase();
    final fileType = extension?.isNotEmpty == true ? extension! : entry.mimeType;
    final size = entry.sizeBytes;

    return DetailsCard(
      icon: LucideIcons.fileText,
      title: context.l10n.viewerDetailsFileTitle,
      child: InfoRowGroup(
        tableLayout: context.read<AppFlavor>() == .china,
        info: {
          context.l10n.viewerDetailsFileType: fileType,
          if (!entry.isSvg && entry.isSized) context.l10n.viewerInfoLabelResolution: context.applyDirectionality(entry.getResolutionText(locale)),
          if (size != null) context.l10n.viewerInfoLabelSize: context.applyDirectionality(formatFileSize(locale, size)),
          if (entry.isVideo) context.l10n.viewerInfoLabelDuration: entry.durationText,
        },
      ),
    );
  }
}
