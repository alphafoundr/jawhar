import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/services/tafsir_service.dart';
import 'package:jawhar/theme/geist_typography.dart';

/// The translation of a verse. Use it wherever a translation is shown.
///
/// The source must be shown unmodified, so the text keeps its note numbers.
/// Each number, and the count below the text, opens the notes.
class TranslationText extends StatefulWidget {
  final VerseText translation;
  final TextStyle style;
  final TextAlign? textAlign;
  final TextDirection? textDirection;

  /// Turn off where one [TranslationCredit] serves a list of verses.
  final bool showCredit;

  /// Keeps the text itself out of the semantics tree. The notes stay in it.
  final bool excludeTextSemantics;

  const TranslationText({
    super.key,
    required this.translation,
    required this.style,
    this.textAlign,
    this.textDirection,
    this.showCredit = true,
    this.excludeTextSemantics = false,
  });

  @override
  State<TranslationText> createState() => _TranslationTextState();
}

class _TranslationTextState extends State<TranslationText> {
  late final TapGestureRecognizer _openNotes = TapGestureRecognizer()
    ..onTap = _showNotes;

  @override
  void dispose() {
    _openNotes.dispose();
    super.dispose();
  }

  void _showNotes() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 680),
      builder: (_) => _NotesSheet(
        translation: widget.translation,
        style: widget.style,
        textDirection: widget.textDirection,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final translation = widget.translation;
    final noteCount = translation.noteCount;

    final text = Text.rich(
      TextSpan(
        children: [
          for (final (index, part) in translation.parts.indexed) ...[
            if (index > 0) const TextSpan(text: '\n\n'),
            if (part.notes == null)
              TextSpan(text: part.text)
            else
              ..._withNoteLinks(part.text, theme.accentColor),
          ],
        ],
      ),
      style: widget.style,
      textAlign: widget.textAlign,
      textDirection: widget.textDirection,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.excludeTextSemantics)
          ExcludeSemantics(child: text)
        else
          text,
        if (noteCount > 0 || widget.showCredit)
          Wrap(
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (noteCount > 0)
                _TextLink(
                  label: AppLocalizations.of(
                    context,
                  )!.translationNotesCount(noteCount),
                  color: theme.accentColor,
                  onTap: _showNotes,
                ),
              if (widget.showCredit)
                TranslationCredit(resourceId: translation.resourceId),
            ],
          ),
      ],
    );
  }

  List<TextSpan> _withNoteLinks(String text, Color color) {
    final spans = <TextSpan>[];
    var start = 0;
    for (final number in VerseText.noteNumber.allMatches(text)) {
      spans
        ..add(TextSpan(text: text.substring(start, number.start)))
        ..add(
          TextSpan(
            text: number[0],
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
            recognizer: _openNotes,
          ),
        );
      start = number.end;
    }
    return spans..add(TextSpan(text: text.substring(start)));
  }
}

/// Who made a translation and its version, with a link to the publisher.
class TranslationCredit extends StatelessWidget {
  final int resourceId;

  const TranslationCredit({super.key, required this.resourceId});

  @override
  Widget build(BuildContext context) {
    final credit = TafsirService.creditFor(resourceId);
    if (credit == null) return const SizedBox.shrink();
    return _TextLink(
      label: credit.label,
      color: context.watch<ThemeProvider>().mutedText,
      onTap: () async {
        try {
          await launchUrl(
            Uri.parse(credit.url),
            mode: LaunchMode.externalApplication,
          );
        } catch (_) {
          // No browser to open. The credit itself stays readable.
        }
      },
    );
  }
}

class _TextLink extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _TextLink({
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: GeistTypography.primaryFontFamily,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: color,
              decoration: TextDecoration.underline,
              decorationColor: color,
            ),
          ),
        ),
      ),
    );
  }
}

class _NotesSheet extends StatelessWidget {
  final VerseText translation;
  final TextStyle style;
  final TextDirection? textDirection;

  const _NotesSheet({
    required this.translation,
    required this.style,
    this.textDirection,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final l = AppLocalizations.of(context)!;
    final parts = translation.parts;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      decoration: BoxDecoration(
        color: theme.sheetBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: theme.dividerColor, width: 0.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l.translationNotesCount(translation.noteCount),
                    style: TextStyle(
                      fontFamily: GeistTypography.primaryFontFamily,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: theme.primaryText,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: Icon(Icons.close, size: 22, color: theme.mutedText),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final part in parts)
                    if (part.notes case final notes?) ...[
                      // The numbers start again in every verse, so the text
                      // stands above its own notes.
                      if (parts.length > 1) ...[
                        Text(
                          part.text,
                          textDirection: textDirection,
                          style: style.copyWith(color: theme.mutedText),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Text(
                        notes.split(RegExp(r'\n\s*')).join('\n\n'),
                        textDirection: textDirection,
                        style: style.copyWith(color: theme.primaryText),
                      ),
                      const SizedBox(height: 16),
                    ],
                  TranslationCredit(resourceId: translation.resourceId),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
