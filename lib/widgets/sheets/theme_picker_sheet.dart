import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/geist_typography.dart';

// ─── Theme Picker Sheet ───

class ThemePickerSheet extends StatefulWidget {
  final VoidCallback onClose;

  const ThemePickerSheet({super.key, required this.onClose});

  @override
  State<ThemePickerSheet> createState() => _ThemePickerSheetState();
}

class _ThemePickerSheetState extends State<ThemePickerSheet> {
  int _activeTab = 0; // 0 for Appearance, 1 for Spotlight

  Widget _buildSpotlightSettings(ThemeProvider theme, AppLocalizations l) {
    final isDualZone = theme.spotlightCurveType == SpotlightCurveType.dualZone;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Descriptive context card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.pillBackground,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.info, size: 18, color: theme.accentColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l.themeSpotlightDesc,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: theme.secondaryText,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),

        // Curve Selector Section
        Text(
          l.themeSpotlightCurve,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: theme.primaryText,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<SpotlightCurveType>(
            groupValue: theme.spotlightCurveType,
            backgroundColor: Colors.black.withValues(alpha: 0.05),
            thumbColor: theme.canvasBackground,
            children: {
              SpotlightCurveType.linear: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  l.themeSpotlightCurveLinear,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight:
                        theme.spotlightCurveType == SpotlightCurveType.linear
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: theme.primaryText,
                  ),
                ),
              ),
              SpotlightCurveType.quadratic: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  l.themeSpotlightCurveQuadratic,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight:
                        theme.spotlightCurveType == SpotlightCurveType.quadratic
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: theme.primaryText,
                  ),
                ),
              ),
              SpotlightCurveType.quartic: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  l.themeSpotlightCurveQuartic,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight:
                        theme.spotlightCurveType == SpotlightCurveType.quartic
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: theme.primaryText,
                  ),
                ),
              ),
              SpotlightCurveType.dualZone: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  l.themeSpotlightCurveDualZone,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight:
                        theme.spotlightCurveType == SpotlightCurveType.dualZone
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: theme.primaryText,
                  ),
                ),
              ),
            },
            onValueChanged: (v) {
              if (v != null) {
                theme.setSpotlightCurveType(v);
              }
            },
          ),
        ),
        const SizedBox(height: 28),

        // Sliders Group
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.pillBackground,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DebouncedSliderControl(
                label: l.themeSpotlightMinRadius,
                initialValue: theme.spotlightMinRadius,
                min: 10,
                max: 100,
                step: 5,
                displayFormat: (v) => '${v.round()} px',
                onChanged: (v) => theme.setSpotlightMinRadius(v),
                theme: theme,
              ),

              AnimatedCrossFade(
                duration: const Duration(milliseconds: 250),
                crossFadeState: isDualZone
                    ? CrossFadeState.showFirst
                    : CrossFadeState.showSecond,
                firstChild: Column(
                  children: [
                    const SizedBox(height: 20),
                    _DebouncedSliderControl(
                      label: l.themeSpotlightMidRadius,
                      initialValue: theme.spotlightMidRadius,
                      min: 60,
                      max: 300,
                      step: 10,
                      displayFormat: (v) => '${v.round()} px',
                      onChanged: (v) => theme.setSpotlightMidRadius(v),
                      theme: theme,
                    ),
                  ],
                ),
                secondChild: const SizedBox.shrink(),
              ),

              const SizedBox(height: 20),
              _DebouncedSliderControl(
                label: l.themeSpotlightMaskOpacity,
                initialValue: theme.spotlightMaskOpacity,
                min: 0.5,
                max: 1.0,
                step: 0.05,
                displayFormat: (v) => '${(v * 100).round()}%',
                onChanged: (v) => theme.setSpotlightMaskOpacity(v),
                theme: theme,
              ),

              const SizedBox(height: 20),
              _DebouncedSliderControl(
                label: l.themeSpotlightFeathering,
                initialValue: theme.spotlightFeathering,
                min: 0.0,
                max: 1.0,
                step: 0.05,
                displayFormat: (v) => '${(v * 100).round()}%',
                onChanged: (v) => theme.setSpotlightFeathering(v),
                theme: theme,
              ),

              const SizedBox(height: 20),
              _DebouncedSliderControl(
                label: l.themeSpotlightSensitivity,
                initialValue: theme.spotlightSensitivity,
                min: 0.2,
                max: 2.0,
                step: 0.1,
                displayFormat: (v) => '${v.toStringAsFixed(1)}x',
                onChanged: (v) => theme.setSpotlightSensitivity(v),
                theme: theme,
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final l = AppLocalizations.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.sheetBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      ),
      padding: const EdgeInsets.only(top: 8, left: 24, right: 24, bottom: 24),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag Indicator
              Align(
                alignment: Alignment.center,
                child: Container(
                  width: 48,
                  height: 6,
                  margin: const EdgeInsets.only(bottom: 24),
                  decoration: BoxDecoration(
                    color: theme.sheetDragHandle,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _activeTab == 0
                        ? l!.themeTabAppearance
                        : l!.themeTabSpotlight,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: theme.accentColor,
                    ),
                  ),
                  GestureDetector(
                    onTap: widget.onClose,
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Icon(
                        LucideIcons.x,
                        size: 18,
                        color: theme.mutedText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Segmented Tab Selector
              SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<int>(
                  groupValue: _activeTab,
                  backgroundColor: Colors.black.withValues(alpha: 0.05),
                  thumbColor: theme.canvasBackground,
                  children: {
                    0: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        l.themeTabAppearance,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _activeTab == 0
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: theme.primaryText,
                        ),
                      ),
                    ),
                    1: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        l.themeTabSpotlight,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _activeTab == 1
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: theme.primaryText,
                        ),
                      ),
                    ),
                  },
                  onValueChanged: (v) {
                    if (v != null) {
                      setState(() => _activeTab = v);
                    }
                  },
                ),
              ),
              const SizedBox(height: 24),
              if (_activeTab == 0) ...[
                Row(
                  children: [
                    _buildThemeOption(
                      context: context,
                      theme: theme,
                      label: l.themeLight,
                      targetTheme: AppTheme.light,
                      bgColor: Colors.white,
                      textColor: const Color(0xFF171717),
                      icon: LucideIcons.sun,
                    ),
                    const SizedBox(width: 12),
                    _buildThemeOption(
                      context: context,
                      theme: theme,
                      label: l.themeDark,
                      targetTheme: AppTheme.dark,
                      bgColor: const Color(0xFF000000),
                      textColor: const Color(0xFFEDEDED),
                      icon: LucideIcons.moon,
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                // ── Fit Screen Height Toggle ──
                Container(
                  decoration: BoxDecoration(
                    color: theme.pillBackground,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SwitchListTile(
                    title: Text(
                      l.themeFitScreen,
                      style: TextStyle(
                        fontFamily: GeistTypography.primaryFontFamily,
                        fontWeight: FontWeight.w500,
                        color: theme.primaryText,
                      ),
                    ),
                    subtitle: Text(
                      l.themeFitScreenDesc,
                      style: TextStyle(
                        fontFamily: GeistTypography.primaryFontFamily,
                        fontSize: 12,
                        color: theme.mutedText,
                      ),
                    ),
                    value: theme.fitScreenHeight,
                    onChanged: (v) => theme.setFitScreenHeight(v),
                    activeThumbColor: theme.accentColor,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                const SizedBox(height: 28),

                // ── Manual Typography Controls ──
                Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Font Size Control ──
                        Expanded(
                          child: IgnorePointer(
                            ignoring: theme.fitScreenHeight,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 200),
                              opacity: theme.fitScreenHeight ? 0.4 : 1.0,
                              child: _DebouncedSliderControl(
                                label: l.themeFontSize,
                                initialValue: theme.quranFontSize,
                                min: 14,
                                max: 40,
                                step: 1,
                                displayFormat: (v) => v.round().toString(),
                                onChanged: (v) {
                                  if (!theme.fitScreenHeight) {
                                    theme.setQuranFontSize(v);
                                  }
                                },
                                theme: theme,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        // ── Line Height Control ──
                        Expanded(
                          child: _DebouncedSliderControl(
                            label: l.themeLineSpacing,
                            initialValue: theme.quranLineHeight,
                            min: 1.4,
                            max: 3.6,
                            step: 0.1,
                            displayFormat: (v) => v.toStringAsFixed(1),
                            onChanged: (v) {
                              theme.setQuranLineHeight(v);
                            },
                            theme: theme,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 28),

                // ── Text Alignment & Content Alignment ──
                Row(
                  children: [
                    Expanded(
                      child: _AlignmentSelector<QuranTextAlign>(
                        label: l.themeTextAlign,
                        icon1: Icons.format_align_right,
                        icon2: Icons.format_align_center,
                        icon3: Icons.format_align_justify,
                        value1: QuranTextAlign.right,
                        value2: QuranTextAlign.center,
                        value3: QuranTextAlign.justify,
                        groupValue: theme.quranTextAlign,
                        onChanged: (v) => theme.setQuranTextAlign(v),
                        theme: theme,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _AlignmentSelector<QuranContentAlignment>(
                        label: l.themeContentAlign,
                        icon1: Icons.vertical_align_top,
                        icon2: Icons.vertical_align_center,
                        icon3: Icons.vertical_align_bottom,
                        value1: QuranContentAlignment.top,
                        value2: QuranContentAlignment.center,
                        value3: QuranContentAlignment.bottom,
                        groupValue: theme.contentAlignment,
                        onChanged: (v) => theme.setContentAlignment(v),
                        theme: theme,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),

                // ── Group 1: Overlay Typography ──
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.pillBackground,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            LucideIcons.type,
                            size: 16,
                            color: theme.accentColor,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            l.themeOverlayTypo,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: theme.primaryText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _DebouncedSliderControl(
                        label: l.themeFontSize,
                        initialValue: theme.overlayFontSize,
                        min: 10,
                        max: 24,
                        step: 1,
                        displayFormat: (v) => v.round().toString(),
                        onChanged: (v) => theme.setOverlayFontSize(v),
                        theme: theme,
                      ),
                      const SizedBox(height: 12),
                      _DebouncedSliderControl(
                        label: l.themeOpacity,
                        initialValue: theme.overlayOpacity,
                        min: 0.1,
                        max: 1.0,
                        step: 0.05,
                        displayFormat: (v) => '${(v * 100).round()}%',
                        onChanged: (v) => theme.setOverlayOpacity(v),
                        theme: theme,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ── Group 2: Overlay Indicators ──
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.pillBackground,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            LucideIcons.layoutTemplate,
                            size: 16,
                            color: theme.accentColor,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            l.themeOverlayIndicators,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: theme.primaryText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            l.themeAlternateInfo,
                            style: TextStyle(
                              fontSize: 13,
                              color: theme.primaryText,
                            ),
                          ),
                          SizedBox(
                            height: 24,
                            child: Switch.adaptive(
                              value: theme.dynamicPageInfoEnabled,
                              activeTrackColor: theme.accentColor,
                              onChanged: (v) =>
                                  theme.setDynamicPageInfoEnabled(v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            l.themeShowJuz,
                            style: TextStyle(
                              fontSize: 13,
                              color: theme.primaryText,
                            ),
                          ),
                          SizedBox(
                            height: 24,
                            child: Switch.adaptive(
                              value: theme.showJuzInfo,
                              activeTrackColor: theme.accentColor,
                              onChanged: (v) => theme.setShowHizbInfo(v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            l.themeShowBookIcon,
                            style: TextStyle(
                              fontSize: 13,
                              color: theme.primaryText,
                            ),
                          ),
                          SizedBox(
                            height: 24,
                            child: Switch.adaptive(
                              value: theme.showBookIconIndicator,
                              activeTrackColor: theme.accentColor,
                              onChanged: (v) =>
                                  theme.setShowBookIconIndicator(v),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ── Group 3: Page Shadow Effects ──
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.pillBackground,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                LucideIcons.bookOpen,
                                size: 16,
                                color: theme.accentColor,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                l.themePageShadow,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: theme.primaryText,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(
                            height: 28,
                            child: Switch.adaptive(
                              value: theme.spineEffectEnabled,
                              activeTrackColor: theme.accentColor,
                              onChanged: (v) => theme.setSpineEffectEnabled(v),
                            ),
                          ),
                        ],
                      ),
                      AnimatedCrossFade(
                        duration: const Duration(milliseconds: 250),
                        crossFadeState: theme.spineEffectEnabled
                            ? CrossFadeState.showFirst
                            : CrossFadeState.showSecond,
                        firstChild: Column(
                          children: [
                            const SizedBox(height: 16),
                            // ── Indicator Style ──
                            LayoutBuilder(
                              builder: (context, constraints) {
                                // During sheet open/close animation the width
                                // can be 0, which makes the segmented control
                                // produce negative child widths. Skip rendering
                                // until the sheet has a usable width.
                                if (constraints.maxWidth < 50) {
                                  return const SizedBox.shrink();
                                }
                                return SizedBox(
                                  width: double.infinity,
                                  child: ExcludeSemantics(
                                    child:
                                        CupertinoSlidingSegmentedControl<
                                          PageIndicatorEffect
                                        >(
                                          groupValue: theme.pageIndicatorEffect,
                                          backgroundColor: Colors.black
                                              .withValues(alpha: 0.05),
                                          thumbColor: theme.canvasBackground,
                                          children: {
                                            PageIndicatorEffect.center: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 8,
                                                  ),
                                              child: Text(
                                                l.themeCenterSpine,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight:
                                                      theme.pageIndicatorEffect ==
                                                          PageIndicatorEffect
                                                              .center
                                                      ? FontWeight.w600
                                                      : FontWeight.w400,
                                                  color: theme.primaryText,
                                                ),
                                              ),
                                            ),
                                            PageIndicatorEffect.edge: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 8,
                                                  ),
                                              child: Text(
                                                l.themeOuterEdge,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight:
                                                      theme.pageIndicatorEffect ==
                                                          PageIndicatorEffect
                                                              .edge
                                                      ? FontWeight.w600
                                                      : FontWeight.w400,
                                                  color: theme.primaryText,
                                                ),
                                              ),
                                            ),
                                          },
                                          onValueChanged: (v) {
                                            if (v != null) {
                                              theme.setPageIndicatorEffect(v);
                                            }
                                          },
                                        ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 20),
                            _DebouncedSliderControl(
                              label: l.themeIntensity,
                              initialValue: theme.spineEffectIntensity,
                              min: 0.0,
                              max: 0.20,
                              step: 0.01,
                              displayFormat: (v) =>
                                  (v * 100).round().toString(),
                              onChanged: (v) =>
                                  theme.setSpineEffectIntensity(v),
                              theme: theme,
                            ),
                            const SizedBox(height: 12),
                            _DebouncedSliderControl(
                              label:
                                  theme.pageIndicatorEffect ==
                                      PageIndicatorEffect.center
                                  ? l.themeSpineWidth
                                  : l.themeEdgeWidth,
                              initialValue: theme.spineEffectWidth,
                              min: 5,
                              max: 60,
                              step: 1,
                              displayFormat: (v) => '${v.round()}',
                              onChanged: (v) => theme.setSpineEffectWidth(v),
                              theme: theme,
                            ),
                            const SizedBox(height: 12),
                            _DebouncedSliderControl(
                              label:
                                  theme.pageIndicatorEffect ==
                                      PageIndicatorEffect.center
                                  ? l.themeSpinePadding
                                  : l.themeEdgePadding,
                              initialValue: theme.spineEffectPadding,
                              min: 0,
                              max: 16,
                              step: 1,
                              displayFormat: (v) => '${v.round()}',
                              onChanged: (v) => theme.setSpineEffectPadding(v),
                              theme: theme,
                            ),
                          ],
                        ),
                        secondChild: const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ] else ...[
                _buildSpotlightSettings(theme, l),
                const SizedBox(height: 24),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThemeOption({
    required BuildContext context,
    required ThemeProvider theme,
    required String label,
    required AppTheme targetTheme,
    required Color bgColor,
    required Color textColor,
    required IconData icon,
  }) {
    final isSelected = theme.theme == targetTheme;

    return Expanded(
      child: GestureDetector(
        onTap: () => theme.setTheme(targetTheme),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? theme.accentColor : Colors.grey.shade300,
              width: isSelected ? 2.5 : 1,
            ),
            boxShadow: isSelected ? theme.shadowCard : null,
          ),
          child: Column(
            children: [
              Icon(icon, size: 28, color: textColor),
              const SizedBox(height: 10),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 6),
              if (isSelected)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: theme.accentColor,
                    borderRadius: BorderRadius.circular(theme.radiusMd),
                  ),
                  child: Text(
                    'Active',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: theme.chipSelectedText,
                    ),
                  ),
                )
              else
                const SizedBox(height: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _DebouncedSliderControl extends StatefulWidget {
  final String label;
  final double initialValue;
  final double min;
  final double max;
  final double step;
  final String Function(double) displayFormat;
  final ValueChanged<double> onChanged;
  final ThemeProvider theme;

  const _DebouncedSliderControl({
    required this.label,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.step,
    required this.displayFormat,
    required this.onChanged,
    required this.theme,
  });

  @override
  State<_DebouncedSliderControl> createState() =>
      _DebouncedSliderControlState();
}

class _DebouncedSliderControlState extends State<_DebouncedSliderControl> {
  late double _currentValue;

  @override
  void initState() {
    super.initState();
    _currentValue = widget.initialValue;
  }

  @override
  void didUpdateWidget(covariant _DebouncedSliderControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      _currentValue = widget.initialValue;
    }
  }

  void _handleFinalChange(double val) {
    widget.onChanged(val);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: widget.theme.primaryText,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            // Minus button
            GestureDetector(
              onTap: () {
                final newVal = _currentValue - widget.step;
                if (newVal >= widget.min) {
                  setState(() => _currentValue = newVal);
                  _handleFinalChange(newVal);
                }
              },
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: widget.theme.chipUnselected,
                  borderRadius: BorderRadius.circular(widget.theme.radiusMd),
                ),
                child: Icon(
                  LucideIcons.minus,
                  size: 14,
                  color: widget.theme.primaryText,
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Slider
            Expanded(
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                  activeTrackColor: widget.theme.sliderActive,
                  inactiveTrackColor: widget.theme.sliderInactive,
                  thumbColor: widget.theme.sliderActive,
                  overlayColor: widget.theme.sliderActive.withValues(
                    alpha: 0.15,
                  ),
                ),
                child: Slider(
                  value: _currentValue.clamp(widget.min, widget.max),
                  min: widget.min,
                  max: widget.max,
                  onChanged: (val) {
                    setState(() => _currentValue = val);
                  },
                  onChangeEnd: _handleFinalChange,
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Plus button
            GestureDetector(
              onTap: () {
                final newVal = _currentValue + widget.step;
                if (newVal <= widget.max) {
                  setState(() => _currentValue = newVal);
                  _handleFinalChange(newVal);
                }
              },
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: widget.theme.chipUnselected,
                  borderRadius: BorderRadius.circular(widget.theme.radiusMd),
                ),
                child: Icon(
                  LucideIcons.plus,
                  size: 14,
                  color: widget.theme.primaryText,
                ),
              ),
            ),
            const SizedBox(width: 12),
            // Value display
            Container(
              width: 36,
              alignment: Alignment.center,
              child: Text(
                widget.displayFormat(_currentValue),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: widget.theme.accentColor,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AlignmentSelector<T> extends StatelessWidget {
  final String label;
  final IconData icon1;
  final IconData icon2;
  final IconData icon3;
  final T value1;
  final T value2;
  final T value3;
  final T groupValue;
  final ValueChanged<T> onChanged;
  final ThemeProvider theme;

  const _AlignmentSelector({
    required this.label,
    required this.icon1,
    required this.icon2,
    required this.icon3,
    required this.value1,
    required this.value2,
    required this.value3,
    required this.groupValue,
    required this.onChanged,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: theme.primaryText,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: theme.pillBackground,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              _buildSegment(icon1, value1),
              _buildSegment(icon2, value2),
              _buildSegment(icon3, value3),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSegment(IconData icon, T value) {
    final isSelected = groupValue == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => onChanged(value),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? theme.chipSelected : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(
            icon,
            size: 16,
            color: isSelected ? theme.chipSelectedText : theme.mutedText,
          ),
        ),
      ),
    );
  }
}
