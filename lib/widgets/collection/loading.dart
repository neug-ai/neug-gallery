import 'package:aves/app_flavor.dart';
import 'package:aves/model/settings/settings.dart';
import 'package:aves/model/source/collection_source.dart';
import 'package:aves/model/source/events.dart';
import 'package:aves/widgets/common/action_mixins/feedback.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/identity/empty.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class LoadingEmptyContent extends StatelessWidget {
  final CollectionSource source;

  const new({
    super.key,
    required this.source,
  });

  @override
  Widget build(BuildContext context) {
    final itemCountFormatter = settings.avesLocale.decimalNumberFormat();
    final theme = Theme.of(context);
    final isChina = context.read<AppFlavor>() == .china;
    final progressColor = isChina ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.primary;
    final progressTextStyle = TextStyle(
      color: progressColor.withValues(alpha: .5),
      fontSize: 18,
    );

    return Theme(
      data: isChina ? theme.copyWith(colorScheme: theme.colorScheme.copyWith(primary: progressColor)) : theme,
      child: EmptyContent(
        text: context.l10n.sourceStateLoading,
        bottom: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const ReportProgressIndicator(),
              ValueListenableBuilder<ProgressEvent>(
                valueListenable: source.progressNotifier,
                builder: (context, progress, snapshot) {
                  final done = progress.done;
                  return done > 0
                      ? Text(
                          itemCountFormatter.format(done),
                          style: progressTextStyle,
                        )
                      : const SizedBox();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
