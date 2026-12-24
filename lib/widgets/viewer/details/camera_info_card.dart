import 'package:aves/app_flavor.dart';
import 'package:aves/convert/convert.dart';
import 'package:aves/model/entry/entry.dart';
import 'package:aves/model/metadata/overlay.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/services/common/services.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/viewer/details/details_card.dart';
import 'package:aves_model/aves_model.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const CameraInfoCard({
  super.key,
  required final AvesEntry entry,
}) extends StatefulWidget {
  @override
  State<CameraInfoCard> createState() => _CameraInfoCardState();
}

class _CameraInfoCardState extends State<CameraInfoCard> {
  late Future<_CameraDetails> _loader;

  @override
  void initState() {
    super.initState();
    _register(widget);
    _loader = _load();
  }

  @override
  void didUpdateWidget(covariant CameraInfoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry != widget.entry) {
      _unregister(oldWidget);
      _register(widget);
      _loader = _load();
    }
  }

  @override
  void dispose() {
    _unregister(widget);
    super.dispose();
  }

  void _register(CameraInfoCard widget) => widget.entry.metadataChangeNotifier.addListener(_reload);

  void _unregister(CameraInfoCard widget) => widget.entry.metadataChangeNotifier.removeListener(_reload);

  void _reload() {
    setState(() {
      _loader = _load();
    });
  }

  Future<_CameraDetails> _load() async {
    final fieldsFuture = metadataFetchService.getFields(widget.entry, {
      MetadataField.exifMake,
      MetadataField.exifModel,
    });
    final shootingFuture = metadataFetchService.getOverlayMetadata(widget.entry, {
      MetadataSyntheticField.aperture,
      MetadataSyntheticField.exposureTime,
      MetadataSyntheticField.focalLength,
      MetadataSyntheticField.iso,
    });

    final fields = await fieldsFuture;
    final shooting = await shootingFuture;
    String? stringField(MetadataField field) {
      final value = fields[field.toPlatform];
      final text = value?.toString().trim();
      return text == null || text.isEmpty ? null : text;
    }

    return _CameraDetails(
      make: stringField(MetadataField.exifMake),
      model: stringField(MetadataField.exifModel),
      shooting: shooting,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_CameraDetails>(
      future: _loader,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const CameraInfoPlaceholderCard();
        }

        final details = snapshot.data;
        if (snapshot.hasError || details == null || details.isEmpty) return const SizedBox();

        final theme = Theme.of(context);
        final modernGallery = context.read<AppFlavor>() == .china;
        final metrics = details.metrics(context);
        return DetailsCard(
          icon: LucideIcons.camera,
          title: context.l10n.viewerDetailsCameraTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (details.cameraName != null) ...[
                Text(
                  details.cameraName!,
                  style: theme.textTheme.titleMedium,
                ),
                if (metrics.isNotEmpty) const SizedBox(height: 16),
              ],
              if (metrics.isNotEmpty)
                modernGallery
                    ? _ModernCameraMetrics(metrics: metrics)
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final itemWidth = (constraints.maxWidth - 12) / 2;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 14,
                            children: metrics
                                .map(
                                  (metric) => SizedBox(
                                    width: itemWidth,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(metric.$2, style: theme.textTheme.titleMedium),
                                        const SizedBox(height: 2),
                                        Text(
                                          metric.$1,
                                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                          );
                        },
                      ),
            ],
          ),
        );
      },
    );
  }
}

class const CameraInfoPlaceholderCard({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double width, double height, {double radius = 8}) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.all(Radius.circular(radius)),
        ),
      );
    }

    return ExcludeSemantics(
      child: DetailsCard(
        icon: LucideIcons.camera,
        title: context.l10n.viewerDetailsCameraTitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bar(164, 18),
            const SizedBox(height: 16),
            SizedBox(
              height: 60,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .62),
                  borderRadius: const BorderRadius.all(Radius.circular(20)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (var i = 0; i < 4; i++) bar(42, 12, radius: 6),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class const _ModernCameraMetrics({required final List<(String, String)> metrics}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < metrics.length; i++) ...[
            if (i > 0)
              SizedBox(
                height: 36,
                child: VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: colors.outlineVariant.withValues(alpha: .55),
                ),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        metrics[i].$2,
                        maxLines: 1,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      metrics[i].$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class const _CameraDetails({
  required final String? make,
  required final String? model,
  required final OverlayMetadata shooting,
}) {
  String? get cameraName {
    if (model == null) return make;
    if (make == null || model!.toLowerCase().startsWith(make!.toLowerCase())) return model;
    return '$make $model';
  }

  bool get isEmpty => cameraName == null && !shooting.hasShootingDetails;

  List<(String, String)> metrics(BuildContext context) {
    final locale = settings.avesLocale;
    final focalLength = shooting.focalLength;
    final aperture = shooting.aperture;
    return [
      if (focalLength != null)
        (
          context.l10n.viewerDetailsFocalLength,
          context.l10n.focalLength(locale.numberFormat('0.#').format(focalLength)),
        ),
      if (aperture != null)
        (
          context.l10n.viewerDetailsAperture,
          'ƒ/${locale.numberFormat('0.0').format(aperture)}',
        ),
      if (shooting.exposureTime != null) (context.l10n.viewerDetailsExposure, shooting.exposureTime!),
      if (shooting.iso != null) (context.l10n.viewerDetailsIso, 'ISO ${shooting.iso}'),
    ];
  }
}
