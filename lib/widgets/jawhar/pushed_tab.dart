import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/directional_icon.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Shows a screen that was made to be a tab, with a way back above it.
class PushedTab extends StatelessWidget {
  final Widget child;

  const PushedTab({super.key, required this.child});

  static Future<void> open(BuildContext context, Widget child) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => PushedTab(child: child)));

  @override
  Widget build(BuildContext context) {
    final colors = jawharColors(context);
    return ColoredBox(
      color: colors.backgroundPage,
      child: Column(
        children: [
          Material(
            color: colors.backgroundPage,
            child: SafeArea(
              bottom: false,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: JawharLayout.spacingMd,
                    vertical: JawharLayout.spacingXs,
                  ),
                  child: IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    tooltip: AppLocalizations.of(context)!.fcBack,
                    constraints: const BoxConstraints.tightFor(
                      width: JawharLayout.sizeTouch,
                      height: JawharLayout.sizeTouch,
                    ),
                    icon: DirectionalIcon(
                      icon: LucideIcons.arrowLeft,
                      size: JawharLayout.sizeIconLg,
                      color: colors.iconPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
