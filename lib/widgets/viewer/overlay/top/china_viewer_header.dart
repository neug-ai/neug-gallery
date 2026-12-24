import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/entry/extensions/location.dart';
import 'package:aves/model/settings/enums/coordinate_format.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/theme/format.dart';
import 'package:aves/theme/text.dart';
import 'package:material_ui/material_ui.dart';

/// The China viewer deliberately shows only the capture time and location.
/// Both values come from the entry already in memory; opening the photo does
/// not start a new address lookup or a full metadata read.
class ChinaViewerHeader extends StatelessWidget {
  final AvesEntry entry;

  const new({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([entry.metadataChangeNotifier, entry.addressChangeNotifier]),
      builder: (context, child) {
        final colors = Theme.of(context).colorScheme;
        final date = entry.bestDate;
        final dateText = date == null ? AText.valueNotAvailable : '${settings.avesLocale.MMMd(date)} · ${formatTime(date, settings.avesLocale, MediaQuery.alwaysUse24HourFormatOf(context))}';
        String? place;
        if (entry.hasAddress) place = entry.shortAddress;
        if (place == null || place.isEmpty) {
          final latLng = entry.latLng;
          if (latLng != null) place = settings.coordinateFormat.format(context, latLng);
        }

        return SizedBox(
          height: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                dateText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.onSurface, fontSize: 14, fontWeight: FontWeight.w500),
              ),
              if (place != null && place.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(
                  place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12, fontWeight: FontWeight.w400),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
