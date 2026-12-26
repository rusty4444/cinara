import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../focus/focusable_wrapper.dart';
import '../networks/network_brand.dart';
import '../networks/network_brand_data.dart';
import '../networks/network_sections.dart';
import '../services/image_cache_service.dart';
import '../theme/mono_tokens.dart';
import '../utils/platform_detector.dart';

LinearGradient networkGradient(BuildContext context, NetworkBrand? brand) {
  final argb = brand?.color;
  final base = argb == null ? tokens(context).surface : Color(argb);
  return LinearGradient(
    begin: argb == null ? Alignment.topCenter : Alignment.topLeft,
    end: argb == null ? Alignment.bottomCenter : Alignment.bottomRight,
    colors: [base, Color.lerp(base, Colors.black, argb == null ? .09 : .35)!],
  );
}

class NetworkLogo extends StatelessWidget {
  const NetworkLogo({super.key, required this.network, this.header = false});
  final MergedNetwork network;
  final bool header;

  @visibleForTesting
  static ImageProvider Function(NetworkBrand brand)? debugLogoProviderOverride;

  static ImageProvider providerFor(NetworkBrand brand) {
    final path = brand.logoPath!;
    return debugLogoProviderOverride?.call(brand) ??
        (path.startsWith('assets/')
            ? AssetImage(path)
            : CachedNetworkImageProvider('$networkLogoBaseUrl$path', cacheManager: PlexImageCacheManager.instance));
  }

  @override
  Widget build(BuildContext context) {
    final brand = network.brand;
    final path = brand?.logoPath;
    final alignment = header ? Alignment.centerLeft : Alignment.center;
    return LayoutBuilder(
      builder: (context, constraints) {
        final fallback = Align(
          alignment: alignment,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: header ? 0 : 12),
            child: Text(
              network.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: header ? TextAlign.left : TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: header
                    ? (constraints.maxHeight / 2.5).clamp(20, 32)
                    : constraints.maxWidth < 220
                    ? 16
                    : 20,
              ),
            ),
          ),
        );
        if (brand == null || path == null) return fallback;
        return Image(
          image: providerFor(brand),
          fit: BoxFit.contain,
          alignment: alignment,
          errorBuilder: (_, _, _) => fallback,
          frameBuilder: (context, child, frame, sync) => FractionallySizedBox(
            widthFactor: header ? 1 : .62,
            heightFactor: header ? 1 : .46,
            alignment: alignment,
            child: AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: sync || MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class NetworkTile extends StatelessWidget {
  const NetworkTile({
    super.key,
    required this.network,
    required this.onOpen,
    this.focusNode,
    this.onNavigateLeft,
    this.onNavigateRight,
    this.onNavigateUp,
    this.onNavigateDown,
    this.onBack,
    this.onFocusChange,
  });
  final MergedNetwork network;
  final FocusNode? focusNode;
  final VoidCallback onOpen;
  final VoidCallback? onNavigateLeft, onNavigateRight, onNavigateUp, onNavigateDown, onBack;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) {
    final radius = tokens(context).radiusSm;
    return FocusableWrapper(
      focusNode: focusNode,
      semanticLabel: network.name,
      borderRadius: radius,
      onSelect: onOpen,
      onNavigateLeft: onNavigateLeft,
      onNavigateRight: onNavigateRight,
      onNavigateUp: onNavigateUp,
      onNavigateDown: onNavigateDown,
      onBack: onBack,
      onFocusChange: onFocusChange,
      useComfortableZone: !PlatformDetector.isTV(),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: networkGradient(context, network.brand),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            excludeFromSemantics: true,
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(radius),
            onTap: onOpen,
            child: NetworkLogo(network: network),
          ),
        ),
      ),
    );
  }
}
