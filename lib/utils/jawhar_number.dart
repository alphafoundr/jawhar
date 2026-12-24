import 'package:jawhar/l10n/app_localizations.dart';

/// A number as the 2.0 screens show it: Arabic-Indic digits in Arabic.
String jawharNumber(AppLocalizations l10n, int number) =>
    l10n.localeName.startsWith('ar')
    ? String.fromCharCodes(
        '$number'.codeUnits.map(
          (unit) => unit >= 0x30 && unit <= 0x39 ? unit - 0x30 + 0x0660 : unit,
        ),
      )
    : '$number';
