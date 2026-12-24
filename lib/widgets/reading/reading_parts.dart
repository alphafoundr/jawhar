import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Text in a style of the design system.
class DesignText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Color color;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final int? maxLines;

  const DesignText(
    this.text,
    this.style,
    this.color, {
    super.key,
    this.textAlign,
    this.textDirection,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style.copyWith(color: color),
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    textAlign: textAlign,
    textDirection: textDirection,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
  );
}

/// An icon with a 48 px touch target and no background.
class PlainIconButton extends StatelessWidget {
  final JawharColors colors;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const PlainIconButton({
    super.key,
    required this.colors,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tooltip,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(
      width: JawharLayout.sizeTouch,
      height: JawharLayout.sizeTouch,
    ),
    icon: Icon(icon, size: JawharLayout.sizeIconLg),
    color: colors.iconPrimary,
    disabledColor: colors.iconDisabled,
  );
}

/// The round 48 px button of the player and of the verse sheet. [filled] is
/// the play button: black in light mode, white in dark mode.
class RoundButton extends StatelessWidget {
  final JawharColors colors;
  final IconData icon;
  final String label;
  final bool filled;

  /// Shows a turning arc in place of the icon.
  final bool loading;

  /// Whether the button is switched on, for a button that has two states.
  final bool? toggled;
  final VoidCallback? onPressed;

  const RoundButton({
    super.key,
    required this.colors,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.filled = false,
    this.loading = false,
    this.toggled,
  });

  @override
  Widget build(BuildContext context) {
    final onFill = colors.buttonPrimaryText;
    final Color iconColor = filled
        ? onFill
        : onPressed == null
        ? colors.iconDisabled
        : colors.iconPrimary;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      toggled: toggled,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: Tooltip(
        message: label,
        child: Container(
          width: JawharLayout.sizeButtonMd,
          height: JawharLayout.sizeButtonMd,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: filled ? colors.buttonPrimaryBorder : colors.borderControl,
            ),
            gradient: filled
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      colors.buttonPrimaryStart,
                      colors.buttonPrimaryEnd,
                    ],
                  )
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkResponse(
              onTap: onPressed,
              radius: JawharLayout.sizeButtonMd / 2,
              containedInkWell: true,
              customBorder: const CircleBorder(),
              child: Center(
                child: loading
                    ? SizedBox.square(
                        dimension: JawharLayout.sizeIconSm,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: iconColor,
                        ),
                      )
                    : Icon(
                        icon,
                        size: JawharLayout.sizeIconLg,
                        color: iconColor,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The surah on one side, the juz and the page on the other.
class ReadingHeader extends StatelessWidget {
  final JawharColors colors;
  final int surahId;
  final int juz;
  final int page;

  /// Null when there is no screen to go back to.
  final VoidCallback? onBack;
  final VoidCallback onSurahTapped;
  final VoidCallback onPageTapped;

  const ReadingHeader({
    super.key,
    required this.colors,
    required this.surahId,
    required this.juz,
    required this.page,
    required this.onBack,
    required this.onSurahTapped,
    required this.onPageTapped,
  });

  static const double height = 56;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locale = l10n.localeName;
    final back = Directionality.of(context) == TextDirection.rtl
        ? LucideIcons.chevronRight
        : LucideIcons.chevronLeft;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: height),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: JawharLayout.spacingMd,
          end: JawharLayout.spacingMd,
        ),
        child: Row(
          children: [
            if (onBack != null)
              PlainIconButton(
                colors: colors,
                icon: back,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: onBack,
              ),
            Expanded(
              child: _HeaderButton(
                hint: l10n.readingOptionIndex,
                isHeader: true,
                alignment: AlignmentDirectional.centerStart,
                onTap: onSurahTapped,
                child: DesignText(
                  VerseRefFormatter.designSurahName(surahId, locale),
                  JawharText.uiBodyStrong,
                  colors.textPrimary,
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.45,
              ),
              child: _HeaderButton(
                hint: l10n.readingOptions,
                alignment: AlignmentDirectional.centerEnd,
                onTap: onPageTapped,
                child: DesignText(
                  l10n.readingPageInfo(
                    VerseRefFormatter.designDigits(juz, locale),
                    VerseRefFormatter.designDigits(page, locale),
                  ),
                  JawharText.uiSecondary,
                  colors.textSecondary,
                  textAlign: TextAlign.end,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  final String hint;
  final bool isHeader;
  final AlignmentGeometry alignment;
  final VoidCallback onTap;
  final Widget child;

  const _HeaderButton({
    required this.hint,
    required this.alignment,
    required this.onTap,
    required this.child,
    this.isHeader = false,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    header: isHeader,
    hint: hint,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(JawharLayout.radiusSm),
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: JawharLayout.spacingXs,
          end: isHeader ? JawharLayout.spacingXs : JawharLayout.spacingLg,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: JawharLayout.sizeTouch),
          child: Align(
            alignment: alignment,
            widthFactor: 1,
            heightFactor: 1,
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// Five page numbers around the open page. Higher pages stand on the left, as
/// in a bound mushaf, in both languages.
class PageStrip extends StatelessWidget {
  final JawharColors colors;
  final int page;
  final int pageCount;
  final ValueChanged<int> onPage;

  const PageStrip({
    super.key,
    required this.colors,
    required this.page,
    required this.pageCount,
    required this.onPage,
  });

  static const double _cell = 60;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Row(
      textDirection: TextDirection.ltr,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var p = page + 2; p >= page - 2; p--)
          Flexible(
            child: SizedBox(
              width: MediaQuery.textScalerOf(context).scale(_cell),
              height: JawharLayout.sizeTouch,
              child: p < 1 || p > pageCount ? null : _number(l10n, p),
            ),
          ),
      ],
    );
  }

  Widget _number(AppLocalizations l10n, int p) {
    final isOpen = p == page;
    final digits = VerseRefFormatter.designDigits(p, l10n.localeName);
    return Semantics(
      button: true,
      selected: isOpen,
      label: l10n.readingGoToPage(digits),
      excludeSemantics: true,
      onTap: isOpen ? null : () => onPage(p),
      child: InkResponse(
        onTap: isOpen ? null : () => onPage(p),
        radius: _cell / 2,
        child: Align(
          alignment: const Alignment(0, -0.2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: isOpen
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: colors.borderAccent,
                          width: JawharLayout.borderWidthEmphasis,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 4, 0, 5),
                      child: DesignText(
                        digits,
                        JawharText.uiBodyStrong,
                        colors.textPrimary,
                      ),
                    ),
                  )
                : DesignText(
                    digits,
                    JawharText.uiSecondary,
                    colors.textSecondary,
                  ),
          ),
        ),
      ),
    );
  }
}
