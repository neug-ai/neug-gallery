import 'package:material_ui/material_ui.dart';

class DirectPageTransitionsTheme extends PageTransitionsTheme {
  const new();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class DirectMaterialPageRoute<T> extends PageRouteBuilder<T> {
  new({
    super.settings,
    required WidgetBuilder builder,
  }) : super(
         transitionDuration: Duration.zero,
         pageBuilder: (context, a, sa) => builder(context),
       );

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    return child;
  }
}

class TransparentMaterialPageRoute<T> extends PageRouteBuilder<T> {
  final bool useDirectTransitions;

  new({
    super.settings,
    required super.pageBuilder,
    super.transitionDuration,
    super.reverseTransitionDuration,
    this.useDirectTransitions = false,
  });

  @override
  bool get opaque => false;

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (useDirectTransitions) {
      // Keep the Hero image in the Navigator overlay while the viewer's
      // background and controls reveal the collection underneath it.
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          // Keep the grid visible while the thumbnail is still small.
          curve: const Interval(.25, 1, curve: Curves.easeInOut),
          reverseCurve: const Interval(.25, 1, curve: Curves.easeInOut),
        ),
        child: child,
      );
    }
    final theme = Theme.of(context).pageTransitionsTheme;
    return theme.buildTransitions<T>(this, context, animation, secondaryAnimation, child);
  }
}
