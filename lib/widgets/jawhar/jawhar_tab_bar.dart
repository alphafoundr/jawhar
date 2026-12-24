import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:material_ui/material_ui.dart';

typedef JawharTab = ({IconData icon, String label});

/// The tabs at the bottom of the app, or at the side of a wide window.
class JawharTabBar extends StatelessWidget {
  final JawharColors colors;
  final List<JawharTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  /// The side of a wide window gets the tabs one under the other.
  final bool vertical;

  const JawharTabBar({
    super.key,
    required this.colors,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    this.vertical = false,
  });

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final (i, tab) in tabs.indexed)
        _Tab(
          colors: colors,
          tab: tab,
          selected: i == selected,
          onTap: () {
            if (i != selected) HapticFeedback.selectionClick();
            onSelected(i);
          },
        ),
    ];
    final rule = BorderSide(color: colors.borderRule);
    if (vertical) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.backgroundPage,
          border: BorderDirectional(end: rule),
        ),
        child: SafeArea(
          right: false,
          child: SizedBox(
            width: 112,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                vertical: JawharLayout.spacing3xl,
              ),
              child: Column(
                children: [
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: JawharLayout.spacingXl,
                      ),
                      child: SizedBox(width: double.infinity, child: item),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // The home indicator of an iPhone stands inside the bar, as drawn. The
    // buttons of an Android phone need the whole inset.
    final inset = MediaQuery.paddingOf(context).bottom;
    final bottom = Theme.of(context).platform == TargetPlatform.iOS
        ? math.max(0.0, inset - 20)
        : inset;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.backgroundPage,
        border: Border(top: rule),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          left: JawharLayout.spacing3xl,
          top: JawharLayout.borderWidthHairline,
          right: JawharLayout.spacing3xl,
          bottom: bottom,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final item in items) Expanded(child: item)],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final JawharColors colors;
  final JawharTab tab;
  final bool selected;
  final VoidCallback onTap;

  const _Tab({
    required this.colors,
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: tab.label,
    onTap: onTap,
    excludeSemantics: true,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(JawharLayout.radiusMd),
        focusColor: colors.backgroundHighlight,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: JawharLayout.spacingSm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: JawharLayout.sizeControl,
                decoration: selected
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          JawharLayout.radiusLg,
                        ),
                        border: Border.all(color: colors.brandOnyxBorder),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [colors.brandOnyxStart, colors.brandOnyxEnd],
                        ),
                      )
                    : null,
                child: Icon(
                  tab.icon,
                  size: JawharLayout.sizeIconLg,
                  color: selected ? colors.brandOnyxText : colors.iconSecondary,
                ),
              ),
              const SizedBox(height: JawharLayout.spacingXxs),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.5,
                child: JawharLabel(
                  tab.label,
                  selected ? JawharText.uiMetaStrong : JawharText.uiMeta,
                  selected ? colors.textPrimary : colors.textSecondary,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
