import 'package:aves/app_flavor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class const DetailsCard({
  super.key,
  required final IconData icon,
  required final String title,
  required final Widget child,
  final Widget? trailing,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final modernGallery = context.read<AppFlavor>() == .china;
    final header = Row(
      children: [
        if (!modernGallery) ...[
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: modernGallery ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 10),
          trailing!,
        ],
      ],
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        SizedBox(height: modernGallery ? 12 : 14),
        child,
      ],
    );

    if (modernGallery) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, thickness: 1, indent: 20, endIndent: 20, color: theme.colorScheme.outlineVariant.withValues(alpha: .45)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: content,
          ),
        ],
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: content,
      ),
    );
  }
}
