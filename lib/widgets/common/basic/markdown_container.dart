import 'package:aves/model/settings/settings.dart';
import 'package:aves/theme/themes.dart';
import 'package:aves/widgets/aves_app.dart';
import 'package:aves/widgets/common/fx/borders.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';

class MarkdownContainer extends StatefulWidget {
  final String data;
  final TextDirection? textDirection;
  final ScrollController? scrollController;

  const new({
    super.key,
    required this.data,
    this.textDirection,
    this.scrollController,
  });

  static const double mobileMaxWidth = 460;

  @override
  State<MarkdownContainer> createState() => _MarkdownContainerState();
}

class _MarkdownContainerState extends State<MarkdownContainer> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scrollController = widget.scrollController ?? _controller;
    final useTvLayout = settings.useTvLayout;

    Widget child = Markdown(
      data: widget.data,
      selectable: true,
      onTapLink: (text, href, title) => AvesApp.launchUrl(href),
      controller: scrollController,
      shrinkWrap: true,
    );

    if (!useTvLayout) {
      child = Theme(
        data: Theme.of(context).copyWith(
          scrollbarTheme: ScrollbarThemeData(
            thumbVisibility: WidgetStateProperty.all(true),
            radius: const Radius.circular(16),
            crossAxisMargin: 6,
            mainAxisMargin: 16,
            interactive: true,
          ),
        ),
        child: Scrollbar(
          controller: scrollController,
          child: child,
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Themes.secondLayerColor(context),
        border: Border.all(
          color: Theme.of(context).dividerColor,
          width: AvesBorder.curvedBorderWidth(context),
        ),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      constraints: BoxConstraints(maxWidth: useTvLayout ? double.infinity : MarkdownContainer.mobileMaxWidth),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        child: Directionality(
          textDirection: widget.textDirection ?? Directionality.of(context),
          // 兼容层需要异步加载语言资源，滚动条和正文应在同一帧挂载。
          // ignore: deprecated_member_use
          child: MaterialUiCompatibilityBridge(child: child),
        ),
      ),
    );
  }
}
