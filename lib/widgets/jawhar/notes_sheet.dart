import 'package:hifz_core/hifz_core.dart' show VerseMeaning;
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/jawhar_number.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The translator's notes on one verse, and who wrote them.
class VerseNotes {
  final String text;
  final int count;
  final String? credit;

  const VerseNotes._(this.text, this.count, this.credit);

  static VerseNotes? of(VerseMeaning? meaning) {
    final text = meaning?.notes?.trim() ?? '';
    if (text.isEmpty) return null;
    // Each note starts on its own line with its number, "[1] ...".
    final count = RegExp(r'^\s*\[\d+\]', multiLine: true).allMatches(text);
    return VerseNotes._(
      text,
      count.isEmpty ? 1 : count.length,
      meaning?.translationSource,
    );
  }

  String label(AppLocalizations l10n) =>
      l10n.notesCount(count, jawharNumber(l10n, count));
}

/// "1 note", which opens the notes from the bottom of the screen.
class NotesButton extends StatelessWidget {
  final JawharColors colors;
  final VerseNotes notes;

  const NotesButton({super.key, required this.colors, required this.notes});

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: () => showNotes(context, colors, notes),
        focusColor: colors.backgroundHighlight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: JawharLayout.sizeTouch),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: JawharLabel(
                  notes.label(AppLocalizations.of(context)!),
                  JawharText.uiMetaStrong,
                  colors.textPrimary,
                ),
              ),
              const SizedBox(width: JawharLayout.spacingSm),
              Icon(
                LucideIcons.chevronDown,
                size: JawharLayout.sizeIconMd,
                color: colors.iconPrimary,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showNotes(
  BuildContext context,
  JawharColors colors,
  VerseNotes notes,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  elevation: 0,
  backgroundColor: colors.backgroundCard,
  barrierColor: colors.backgroundScrimSoft,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(
      top: Radius.circular(JawharLayout.radiusLg),
    ),
  ),
  constraints: const BoxConstraints(maxWidth: 550),
  builder: (context) => _NotesSheet(colors: colors, notes: notes),
);

class _NotesSheet extends StatelessWidget {
  final JawharColors colors;
  final VerseNotes notes;

  const _NotesSheet({required this.colors, required this.notes});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final credit = notes.credit;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: JawharLayout.spacing3xl,
            end: JawharLayout.spacing3xl,
            top: JawharLayout.spacingMd,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: JawharLabel(
                    notes.label(l10n),
                    JawharText.uiBodyStrong,
                    colors.textPrimary,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: l10n.sheetClose,
                constraints: const BoxConstraints.tightFor(
                  width: JawharLayout.sizeTouch,
                  height: JawharLayout.sizeTouch,
                ),
                icon: Icon(
                  LucideIcons.x,
                  size: JawharLayout.sizeIconLg,
                  color: colors.iconPrimary,
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              JawharLayout.spacing3xl,
              JawharLayout.spacingLg,
              JawharLayout.spacing3xl,
              JawharLayout.spacing4xl + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                JawharLabel(notes.text, JawharText.uiBody, colors.textPrimary),
                if (credit != null) ...[
                  const SizedBox(height: JawharLayout.spacingLg),
                  JawharLabel(credit, JawharText.uiMeta, colors.textSecondary),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
