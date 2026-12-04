import 'package:flutter/material.dart';
import 'package:orbit/core/theme/theme.dart';

/// A flat group of rows (DESIGN-OVERHAUL §2.1, §2.3): an optional small label, then the rows straight on the
/// page, separated by inset hairlines. Space between groups, not borders, does the grouping.
///
/// Use [OrbitCard] only for a screen's one summary block, never around plain lists or settings.
class OrbitSection extends StatelessWidget {
  const OrbitSection({
    super.key,
    this.title,
    this.trailing,
    required this.children,
    this.dividers = true,
    this.padding = EdgeInsets.zero,
    this.first = false,
  });

  final String? title;

  /// A short action or status beside the title, for example a "See all" text action.
  final Widget? trailing;
  final List<Widget> children;
  final bool dividers;

  /// Padding around [children]; rows normally bring their own 16 dp gutter.
  final EdgeInsetsGeometry padding;

  /// The screen's first block: [OrbitSpacing.screenTop] (8 dp) below the bar instead of a group gap.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = <Widget>[
      for (var i = 0; i < children.length; i++) ...[
        if (dividers && i > 0)
          Divider(
            height: 1,
            thickness: 1,
            indent: OrbitSpacing.gutter,
            endIndent: OrbitSpacing.gutter,
            color: scheme.outlineVariant,
          ),
        children[i],
      ],
    ];
    final top = first
        ? OrbitSpacing.screenTop
        : title == null
        ? OrbitSpacing.s
        : OrbitSpacing.sectionGap;
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: OrbitSpacing.gutter,
                end: OrbitSpacing.xs,
                bottom: OrbitSpacing.headerToCard,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: trailing == null ? 0 : OrbitDimensions.touchTarget),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(title!, style: OrbitText.dim(context, OrbitText.label)),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The one summary block on a screen (net worth, a portfolio header): the surface one step above the page,
/// a 1 dp hairline edge (decorative) and 16 dp corners. No strong outline: that made every group a box.
class OrbitCard extends StatelessWidget {
  const OrbitCard({super.key, required this.child, this.padding = EdgeInsets.zero, this.margin = EdgeInsets.zero});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  /// The card fill for [scheme]: `surfaceContainerLow` in both themes.
  static Color fill(ColorScheme scheme) => scheme.surfaceContainerLow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: margin,
      child: Material(
        color: fill(scheme),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(OrbitRadius.large)),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
