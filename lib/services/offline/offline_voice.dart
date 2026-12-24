import 'package:hifz_core/hifz_core.dart' show Riwaya;

import 'package:jawhar/models/quran_models.dart';

/// A recitation the app may keep on the device.
///
/// Every one comes from mp3quran.net, which lets any developer copy its
/// material. Quran.com audio allows it only after the user asks for it, with
/// further conditions, so its reciters are matched here to the same person and
/// style on mp3quran.net. See
/// `docs/decisions/2026-12-22-offline-content-sources.md`.
class OfflineVoice {
  final int moshafId;
  final String server;
  final Riwaya riwaya;

  const OfflineVoice({
    required this.moshafId,
    required this.server,
    required this.riwaya,
  });

  static const _host = 'https://cdn.mp3quran.net/audio/';

  /// Quran.com reciter id → mp3quran.net recitation id and folder.
  static const Map<int, (int, String)> _sameReciter = {
    1: (51, 'abdulbasit-abdulsamad/r1/'), // Mujawwad
    2: (53, 'abdulbasit-abdulsamad/r3/'), // Murattal
    3: (54, 'abdulrahman-sudais/r1/'),
    4: (4, 'abubakr-shatri/r1/'),
    5: (89, 'hani-rifai/r1/'),
    6: (118, 'mahmoud-husary/r1/'),
    7: (123, 'mishary-alafasy/r1/'),
    9: (112, 'muhammad-minshawi/r1/'),
    10: (31, 'saud-shuraim/r1/'),
    12: (332, 'mahmoud-husary/r6/'), // Muallim
    13: (30, 'saad-ghamdi/r1/'),
    19: (5, 'ahmad-ajmi/r1/'),
    158: (76, 'ali-jaber/r1/'),
    159: (102, 'maher-muaiqly/r1/'),
    160: (217, 'bandar-baleela/r1/'),
    161: (24, 'khalifa-tunaiji/r1/'),
    173: (123, 'mishary-alafasy/r1/'),
    174: (92, 'yasser-dosari/r1/'),
  };

  /// The voice to download for the reciter the user chose, or null when no
  /// source allows keeping that reciter's audio.
  static OfflineVoice? forReciter({
    required int reciterId,
    required ApiSource source,
    String? serverUrl,
    int? moshafId,
  }) {
    if (source == ApiSource.mp3Quran) {
      if (serverUrl == null) return null;
      return OfflineVoice(
        moshafId: moshafId ?? reciterId,
        server: serverUrl,
        riwaya: Riwaya.warsh, // The app lists only Warsh from this source.
      );
    }
    final match = _sameReciter[reciterId];
    if (match == null) return null;
    return OfflineVoice(
      moshafId: match.$1,
      server: '$_host${match.$2}',
      riwaya: Riwaya.hafs,
    );
  }

  String surahUrl(int surah) =>
      '$server${surah.toString().padLeft(3, '0')}.mp3';
}
