import 'package:aves/model/settings/settings.dart';
import 'package:aves/widgets/common/extensions/build_context.dart';
import 'package:aves/widgets/common/fx/modern_gallery_surface.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'aves_dialog.dart';

Future<bool> showConfirmationDialog({
  required BuildContext context,
  required String message,
  String? ok,
  String? cancel,
}) async {
  final confirmed = await showAvesDialog<bool>(
    context: context,
    builder: (context) => AvesMessageDialog(
      message: message,
      actions: [
        CancelButton<bool>(text: cancel, result: false),
        OkButton<bool>(text: ok, result: true),
      ],
    ),
    routeSettings: const RouteSettings(name: AvesDialog.confirmationRouteName),
  );
  return confirmed ?? false;
}

Future<bool> showBottomConfirmationDialog({
  required BuildContext context,
  required String title,
  required String message,
  String? ok,
  String? cancel,
}) async {
  final animate = context.read<Settings>().animate;
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    showDragHandle: false,
    routeSettings: const RouteSettings(name: AvesDialog.confirmationRouteName),
    sheetAnimationStyle: animate ? null : AnimationStyle.noAnimation,
    builder: (context) {
      final theme = Theme.of(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: ModernGallerySurface(
          onImage: true,
          denseGlass: true,
          glassOpacityFactor: .88,
          borderRadius: const BorderRadius.all(Radius.circular(28)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.headlineSmall?.copyWith(color: theme.colorScheme.onSurface, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      message,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: TextButton(
                          onPressed: () => Navigator.maybeOf(context)?.pop<bool>(false),
                          style: TextButton.styleFrom(
                            foregroundColor: theme.colorScheme.onSurface,
                            textStyle: theme.textTheme.titleMedium?.copyWith(fontSize: 18),
                          ),
                          child: Text(cancel ?? context.l10n.cancelTooltip),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: TextButton(
                          onPressed: () => Navigator.maybeOf(context)?.pop<bool>(true),
                          style: TextButton.styleFrom(
                            foregroundColor: theme.colorScheme.error,
                            textStyle: theme.textTheme.titleMedium?.copyWith(fontSize: 18),
                          ),
                          child: Text(ok ?? MaterialLocalizations.of(context).okButtonLabel),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  return confirmed ?? false;
}

Future<bool> showSkippableConfirmationDialog({
  required BuildContext context,
  required ConfirmationDialog type,
  String? message,
  ConfirmationDialogDelegate? delegate,
  required String confirmationButtonLabel,
}) async {
  if (!_shouldConfirm(type)) return true;

  assert((message != null) ^ (delegate != null));
  final effectiveDelegate = delegate ?? MessageConfirmationDialogDelegate(message!);
  final confirmed = await showAvesDialog<bool>(
    context: context,
    builder: (context) => _SkippableConfirmationDialog(
      type: type,
      delegate: effectiveDelegate,
      confirmationButtonLabel: confirmationButtonLabel,
    ),
    routeSettings: const RouteSettings(name: _SkippableConfirmationDialog.routeName),
  );
  if (confirmed == null) return false;

  if (confirmed) {
    effectiveDelegate.apply();
  }
  return confirmed;
}

bool _shouldConfirm(ConfirmationDialog type) {
  switch (type) {
    case .createVault:
      return settings.confirmCreateVault;
    case .deleteForever:
      return settings.confirmDeleteForever;
    case .moveToBin:
      return settings.confirmMoveToBin;
  }
}

void _skipConfirmation(ConfirmationDialog type) {
  switch (type) {
    case .createVault:
      settings.confirmCreateVault = false;
    case .deleteForever:
      settings.confirmDeleteForever = false;
    case .moveToBin:
      settings.confirmMoveToBin = false;
  }
}

abstract class ConfirmationDialogDelegate {
  List<Widget> build(BuildContext context);

  void apply() {}
}

class MessageConfirmationDialogDelegate extends ConfirmationDialogDelegate {
  final String message;

  new(this.message);

  @override
  List<Widget> build(BuildContext context) => [
    Padding(
      padding: const EdgeInsets.all(16) + const EdgeInsets.only(top: 8),
      child: Text(message),
    ),
  ];
}

class _SkippableConfirmationDialog extends StatefulWidget {
  static const routeName = '/dialog/skippable_confirmation';

  final ConfirmationDialog type;
  final ConfirmationDialogDelegate delegate;
  final String confirmationButtonLabel;

  const new({
    required this.type,
    required this.delegate,
    required this.confirmationButtonLabel,
  });

  @override
  State<_SkippableConfirmationDialog> createState() => _SkippableConfirmationDialogState();
}

class _SkippableConfirmationDialogState extends State<_SkippableConfirmationDialog> {
  final ValueNotifier<bool> _skipNotifier = ValueNotifier(false);

  @override
  void dispose() {
    _skipNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AvesDialog(
      scrollableContent: [
        ...widget.delegate.build(context),
        ValueListenableBuilder<bool>(
          valueListenable: _skipNotifier,
          builder: (context, flag, child) => SwitchListTile(
            value: flag,
            onChanged: (v) => _skipNotifier.value = v,
            title: Text(context.l10n.doNotAskAgain),
          ),
        ),
      ],
      actions: [
        const CancelButton(),
        TextButton(
          onPressed: () {
            if (_skipNotifier.value) {
              _skipConfirmation(widget.type);
            }
            Navigator.maybeOf(context)?.pop<bool>(true);
          },
          child: Text(widget.confirmationButtonLabel),
        ),
      ],
    );
  }
}
