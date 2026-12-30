/// Semantic version displayed in Settings and compared against GitHub Releases.
const String kHarrborAppVersion = '0.25.0';

/// One short sentence shown after updating. Change both together: a test fails
/// when this still belongs to an older version.
const ({String version, String text}) kWhatsNew = (
  version: '0.25.0',
  text: 'The whole queue goes into Gigapixel at once, without flicker, and goes on after a shutdown.',
);
