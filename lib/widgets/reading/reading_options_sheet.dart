import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/uthmani_text_service.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/reading/reading_parts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

typedef ReadingOption = ({IconData icon, String label, VoidCallback onTap});

/// What the reading screen offers beyond the page, behind "Juz 29 · Page 562".
Future<void> showReadingOptions(
  BuildContext context, {
  required JawharColors colors,
  required List<ReadingOption> options,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: colors.backgroundRaised,
  barrierColor: colors.backgroundScrim,
  constraints: const BoxConstraints(maxWidth: 680),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(
      top: Radius.circular(JawharLayout.radiusLg),
    ),
  ),
  builder: (sheet) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: JawharLayout.spacing3xl,
        vertical: JawharLayout.spacingXl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: DesignText(
              AppLocalizations.of(sheet)!.readingOptions,
              JawharText.uiHeading,
              colors.textPrimary,
            ),
          ),
          const SizedBox(height: JawharLayout.spacingMd),
          for (final option in options)
            Semantics(
              button: true,
              child: InkWell(
                onTap: () {
                  Navigator.pop(sheet);
                  option.onTap();
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: JawharLayout.sizeButton,
                  ),
                  child: Row(
                    spacing: JawharLayout.spacingXl,
                    children: [
                      Icon(
                        option.icon,
                        size: JawharLayout.sizeIconMd,
                        color: colors.iconPrimary,
                      ),
                      Expanded(
                        child: DesignText(
                          option.label,
                          JawharText.uiBody,
                          colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (MushafText.isUthmani) _textSource(sheet, colors),
        ],
      ),
    ),
  ),
);

/// The source of the Quran text, with the link that its terms ask for.
Widget _textSource(BuildContext context, JawharColors colors) => Semantics(
  link: true,
  child: InkWell(
    onTap: openUthmaniSource,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: JawharLayout.spacingXl),
      child: DesignText(
        '${AppLocalizations.of(context)!.quranTextSource} · '
        '${UthmaniTextService.credit}',
        JawharText.uiMeta,
        colors.textSecondary,
      ),
    ),
  ),
);

Future<void> openUthmaniSource() async {
  try {
    await launchUrl(
      Uri.parse(UthmaniTextService.creditUrl),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    // No browser to open. The credit itself stays readable.
  }
}
