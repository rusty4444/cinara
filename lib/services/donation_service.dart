import 'package:plezy/utils/platform_detector.dart';

class DonationService {
  /// This build's donation link; the tile is hidden without one.
  static const String donationUrl = String.fromEnvironment('CINARA_DONATION_URL');

  /// Suppressed inside a packaged (MSIX/Store) install: Microsoft Store policy
  /// treats a link that solicits payment outside the Store as a commerce
  /// mechanism, so the tile is a certification risk there. Every other Windows
  /// build shape and every other platform keeps it.
  static bool get isEnabled {
    return const bool.fromEnvironment('ENABLE_DONATIONS', defaultValue: false) &&
        donationUrl != '' &&
        !PlatformDetector.isPackagedInstall();
  }
}
