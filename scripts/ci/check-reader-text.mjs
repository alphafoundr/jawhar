#!/usr/bin/env node
// Fails when a change could show a reader a raw verse reference ("12:87"), or
// Hafs text or a Hafs page to someone who reads Warsh. AGENTS.md section 5 has the rule.
//
//   node scripts/ci/check-reader-text.mjs [folder]
//
// A line that builds a key for a lookup, not for the screen, says so with a
// `// verse-key: <why>` comment on the line or on the one above.
import { readdirSync, readFileSync } from 'node:fs';
import { join, relative } from 'node:path';

const root = process.argv[2] ?? 'lib';

/** Files that put text in front of a reader. */
const readerFiles =
  /^(screens|widgets)\/|^services\/(sharing|notification|motivational_messages)_service\.dart$|^providers\/bookmark_provider\.dart$/;
const notForReaders = /^screens\/api_debug_screen\.dart$/;

const key = String.raw`(?:verseKey|nativeKey|activeVerseKey|activeNativeKey)`;
const rules = [
  {
    name: 'raw verse reference',
    fix: 'Pass the key to VerseRefFormatter.format, or the verse to formatVerse.',
    applies: (file) => readerFiles.test(file) && !notForReaders.test(file),
    patterns: [
      // '... ${verse.verseKey} ...'
      new RegExp(String.raw`\$\{[^{}(]*\b${key}\b[!?]?\s*(?:\?\?[^{}]*)?\}|\$${key}\b`),
      // '$surah:$ayah', '${v.surah}:$n', '12:${v.verse}'
      /(?:\$\w+|\$\{[^{}]*(?:surah|chapter)[^{}]*\}|\b\d+):\$(?:\{[^{}]*(?:ayah|verse)[^{}]*\}|(?:start|end)?(?:ayah|verse)\w*)/i,
      // Text(verse.verseKey
      new RegExp(String.raw`\b(?:Text|SelectableText|TextSpan|Tooltip)\(\s*(?:(?:text|message):\s*)?[\w.!?]*\b${key}\b`),
      // title: verse.verseKey
      new RegExp(String.raw`\b(?:text|title|subtitle|label|message|hintText|semanticsLabel):\s*[\w.!?]*\b${key}\b[!]?\s*[,)]`),
      // l10n.verseCopied(verse.verseKey)
      new RegExp(String.raw`\b(?:l|l10n|AppLocalizations\.of\(\s*context,?\s*\)!)\s*\.\w+\(\s*[\w.!?]*\b${key}\b`),
    ],
  },
  {
    name: 'Hafs text or font outside the reading helper',
    fix: 'Use MushafText (lib/services/mushaf_text.dart), which follows the reading.',
    applies: (file) =>
      !['services/mushaf_text.dart', 'services/local_verse_service.dart'].includes(file),
    patterns: [/\bquran\.getVerse\(/, /\bGoogleFonts\.amiriQuran\b/],
  },
  {
    name: 'Hafs page for a reader of any mushaf',
    fix: 'Use MushafText.pageOf, pageOfKey or keysOnPage. Warsh breaks some pages at another verse.',
    applies: (file) =>
      ![
        'services/mushaf_text.dart',
        'services/local_verse_service.dart',
        'services/offline/offline_audio_service.dart',
      ].includes(file),
    patterns: [/\bquran\.(?:getPageNumber|getPageData)\(/],
  },
  {
    name: 'reading changed without its reciter',
    fix: 'Call switchRewaya (lib/utils/rewaya_switch.dart), which changes both.',
    applies: (file) =>
      !['utils/rewaya_switch.dart', 'providers/quran_reading_provider.dart'].includes(file),
    patterns: [/\.setRewaya\(/],
  },
];

const files = readdirSync(root, { recursive: true, withFileTypes: true })
  .filter((entry) => entry.isFile() && entry.name.endsWith('.dart'))
  .map((entry) => join(entry.parentPath ?? entry.path, entry.name));

const found = [];
for (const path of files) {
  const file = relative(root, path).replaceAll('\\', '/');
  const active = rules.filter((rule) => rule.applies(file));
  if (active.length === 0) continue;
  const lines = readFileSync(path, 'utf8').split('\n');
  // Comments go, line numbers stay.
  const code = lines
    .map((line) => line.replace(/^\s*\/\/.*$|\s\/\/ .*$/, (c) => ' '.repeat(c.length)))
    .join('\n');
  for (const rule of active) {
    const seen = new Set();
    for (const pattern of rule.patterns) {
      for (const match of code.matchAll(new RegExp(pattern, `${pattern.flags}g`))) {
        const row = code.slice(0, match.index).split('\n').length;
        if (seen.has(row)) continue;
        seen.add(row);
        // A log line: AppLogger.debug('Tag', '...'). Nobody reads it on a screen.
        const before = code.slice(0, match.index);
        if (/(?:AppLogger\.\w+|debugPrint)\([^;]*$/.test(before.slice(-400))) continue;
        const reason = /\/\/ verse-key: \S/;
        if (reason.test(lines[row - 1]) || reason.test(lines[row - 2] ?? '')) continue;
        found.push(
          `${root}/${file}:${row}  ${rule.name}: ${lines[row - 1].trim()}\n    ${rule.fix}`,
        );
      }
    }
  }
}

if (files.length === 0) {
  console.error(`No Dart files under ${root}.`);
  process.exit(1);
}
if (found.length > 0) {
  console.error(found.join('\n'));
  console.error(`\n${found.length} problem(s) in text a reader can see.`);
  process.exit(1);
}
console.log(`Reader text: ${files.length} files, no raw verse reference, no Hafs-only text or page.`);
