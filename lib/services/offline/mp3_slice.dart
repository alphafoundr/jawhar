import 'dart:typed_data';

/// The parts of an MP3 frame header that the slicer needs.
class Mp3Header {
  final int version; // 1 for MPEG-1, 2 for MPEG-2, 25 for MPEG-2.5
  final int kbps;
  final int sampleRate;
  final int length; // bytes, header included

  const Mp3Header(this.version, this.kbps, this.sampleRate, this.length);

  static const _kbps1 = [
    0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0, //
  ];
  static const _kbps2 = [
    0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0, //
  ];

  /// The Layer III header at [at], or null when there is none.
  static Mp3Header? at(Uint8List b, int at) {
    if (at < 0 || at + 4 > b.length) return null;
    if (b[at] != 0xFF || (b[at + 1] & 0xE0) != 0xE0) return null;
    final versionBits = (b[at + 1] >> 3) & 3;
    if (versionBits == 1 || (b[at + 1] >> 1) & 3 != 1) return null;
    final version = const {3: 1, 2: 2, 0: 25}[versionBits]!;
    final kbps = (version == 1 ? _kbps1 : _kbps2)[b[at + 2] >> 4];
    final rateIndex = (b[at + 2] >> 2) & 3;
    if (kbps == 0 || rateIndex == 3) return null;
    final rate =
        const [44100, 48000, 32000][rateIndex] ~/
        const {1: 1, 2: 2, 25: 4}[version]!;
    final padding = (b[at + 2] >> 1) & 1;
    final length = (version == 1 ? 144 : 72) * kbps * 1000 ~/ rate + padding;
    return Mp3Header(version, kbps, rate, length);
  }

  bool matches(Mp3Header other) =>
      version == other.version && sampleRate == other.sampleRate;
}

/// Where the audio of a constant bitrate MP3 lies, so that a time can be
/// turned into a byte position without reading the file.
class Mp3Layout {
  final int audioStart;
  final int fileBytes;
  final int kbps;

  const Mp3Layout({
    required this.audioStart,
    required this.fileBytes,
    required this.kbps,
  });

  int get durationMs => (fileBytes - audioStart) * 8 ~/ kbps;

  int byteAt(int ms) =>
      (audioStart + ms * kbps ~/ 8).clamp(audioStart, fileBytes);

  double msAt(int byte) => (byte - audioStart) * 8 / kbps;

  /// Read the layout from the bytes at the start of the audio.
  ///
  /// [head] starts at [headOffset] in the file. The result is null when the
  /// bitrate varies, because then a time says nothing about a position.
  static Mp3Layout? read(Uint8List head, int headOffset, int fileBytes) {
    final first = firstFrame(head);
    if (first == null) return null;
    final header = Mp3Header.at(head, first)!;
    // The first frame of a variable bitrate file carries one of these tags.
    // Its constant bitrate sibling is called "Info".
    final tagEnd = (first + header.length).clamp(0, head.length);
    final tag = String.fromCharCodes(head.sublist(first, tagEnd));
    if (tag.contains('Xing') || tag.contains('VBRI')) return null;

    final isInfoFrame = tag.contains('Info');
    var at = isInfoFrame ? first + header.length : first;
    final start = Mp3Header.at(head, at);
    if (start == null) return null;
    var frames = 0;
    for (
      Mp3Header? h = start;
      h != null;
      h = Mp3Header.at(head, at += h.length)
    ) {
      if (h.kbps != start.kbps) return null;
      frames++;
    }
    if (frames < 3) return null;
    return Mp3Layout(
      audioStart: headOffset + first,
      fileBytes: fileBytes,
      kbps: start.kbps,
    );
  }
}

/// The position of the first frame that three more frames follow, or as many
/// as fit. A slice cut anywhere starts with the tail of a frame, and some
/// players refuse a file that starts like that.
int? firstFrame(Uint8List bytes) {
  for (var i = 0; i + 4 <= bytes.length; i++) {
    final first = Mp3Header.at(bytes, i);
    if (first == null) continue;
    var at = i + first.length;
    var followers = 0;
    while (followers < 3 && at + 4 <= bytes.length) {
      final next = Mp3Header.at(bytes, at);
      if (next == null || !next.matches(first)) break;
      at += next.length;
      followers++;
    }
    if (followers == 3) return i;
  }
  return null;
}

/// The size of the ID3 tag at the start of a file, header included.
int id3Length(Uint8List b) {
  if (b.length < 10 || b[0] != 0x49 || b[1] != 0x44 || b[2] != 0x33) return 0;
  return 10 +
      ((b[6] & 127) << 21 |
          (b[7] & 127) << 14 |
          (b[8] & 127) << 7 |
          (b[9] & 127));
}
