import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/card_focus_scope.dart';
import '../focus/dpad_navigator.dart';
import '../focus/key_event_utils.dart';
import '../i18n/strings.g.dart';
import '../media/media_review.dart';
import '../theme/mono_tokens.dart';
import '../utils/dialogs.dart';
import '../utils/formatters.dart';
import '../utils/initials_palette.dart';
import '../utils/media_image_helper.dart';
import '../utils/scroll_utils.dart';
import 'app_icon.dart';
import 'dialog_action_button.dart';
import 'focus_builders.dart';
import 'horizontal_scroll_with_arrows.dart';

/// Rotten Tomatoes fresh/rotten mark for a review, or nothing when the
/// server gives no verdict.
class ReviewVerdictIcon extends StatelessWidget {
  final ReviewVerdict verdict;
  final double size;

  const ReviewVerdictIcon({super.key, required this.verdict, required this.size});

  @override
  Widget build(BuildContext context) {
    final asset = switch (verdict) {
      .fresh => 'assets/rating_icons/rt_fresh.svg',
      .rotten => 'assets/rating_icons/rt_rotten.svg',
      .unknown => null,
    };
    if (asset == null) return SizedBox.shrink(key: const ValueKey('review-verdict-none'));
    return SvgPicture.asset(
      asset,
      key: ValueKey('review-verdict-${verdict.name}'),
      width: size,
      height: size,
      semanticsLabel: verdict == .fresh ? t.discover.reviewFresh : t.discover.reviewRotten,
    );
  }
}

/// Five-star rating row with half-star precision for Plex user reviews.
class ReviewStarRating extends StatelessWidget {
  final double rating;
  final double size;

  const ReviewStarRating({super.key, required this.rating, required this.size});

  @override
  Widget build(BuildContext context) {
    final mono = tokens(context);
    final clamped = rating.clamp(0.0, 5.0).toDouble();
    final halfSteps = (clamped * 2).round();
    final emptyColor = mono.textMuted.withValues(alpha: 0.38);

    return Semantics(
      label: t.discover.reviewStarRating(rating: formatRating(clamped)),
      child: ExcludeSemantics(
        child: Row(
          key: const ValueKey('review-star-rating'),
          mainAxisSize: .min,
          children: List.generate(5, (i) {
            final threshold = (i + 1) * 2;
            final filled = halfSteps >= threshold;
            final half = halfSteps == threshold - 1;
            return AppIcon(
              half ? Symbols.star_half_rounded : Symbols.star_rounded,
              fill: filled || half ? 1 : 0,
              color: filled || half ? Colors.amber : emptyColor,
              size: size,
            );
          }),
        ),
      ),
    );
  }
}

/// Circular avatar for a Plex user review, falling back to a coloured initial
/// circle when [avatarUrl] is absent or fails to load.
class _ReviewUserAvatar extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final double size;

  const _ReviewUserAvatar({required this.name, required this.avatarUrl, required this.size});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final memCacheSize = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 512);
    final url = avatarUrl;

    Widget fallback() => Container(
      key: const ValueKey('review-user-avatar-fallback'),
      color: colorForName(name, theme),
      alignment: .center,
      child: Text(
        initialOf(name),
        style: TextStyle(color: Colors.white, fontSize: size * 0.44, fontWeight: .w600, height: 1.0),
      ),
    );

    final Widget content;
    if (url != null && url.isNotEmpty) {
      content = Image(
        image: MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: memCacheSize, memHeight: memCacheSize),
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => fallback(),
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return fallback();
        },
      );
    } else {
      content = fallback();
    }

    return Semantics(
      label: t.discover.reviewPlexUser,
      image: true,
      child: ExcludeSemantics(
        child: ClipOval(
          key: const ValueKey('review-user-avatar'),
          child: SizedBox(width: size, height: size, child: content),
        ),
      ),
    );
  }
}

/// The inside of a review card: verdict/critic or Plex user avatar/stars on
/// top, the review text below. Sized by its parent; the text fills the
/// remaining height.
class ReviewCardContent extends StatelessWidget {
  final MediaReview review;
  final double scale;

  const ReviewCardContent({super.key, required this.review, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    final mono = tokens(context);
    return Padding(
      padding: EdgeInsets.all(12 * scale),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          review.isPlexUser ? _buildPlexUserHeader(mono) : _buildCriticHeader(mono),
          SizedBox(height: 8 * scale),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final style = TextStyle(color: mono.text, fontSize: 12.5 * scale, height: 1.3);
                final lineHeight = 12.5 * scale * 1.3;
                final lines = (constraints.maxHeight / lineHeight).floor().clamp(1, 12);
                return Text(review.text, maxLines: lines, overflow: .ellipsis, style: style);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCriticHeader(MonoTokens mono) {
    final iconSize = 18 * scale;
    return Row(
      children: [
        if (review.verdict != .unknown) ...[
          ReviewVerdictIcon(verdict: review.verdict, size: iconSize),
          SizedBox(width: 8 * scale),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            children: [
              Text(
                review.reviewer,
                maxLines: 1,
                overflow: .ellipsis,
                style: TextStyle(color: mono.text, fontSize: 13 * scale, height: 1.15, fontWeight: .w700),
              ),
              if (review.source != null)
                Text(
                  review.source!,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: TextStyle(color: mono.textMuted, fontSize: 11 * scale, height: 1.15),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPlexUserHeader(MonoTokens mono) {
    final avatarSize = 28 * scale;
    final dateText = review.date != null ? formatAbbreviatedDateTime(review.date!) : null;
    final hasSubline = review.starRating != null || dateText != null;

    return Row(
      children: [
        _ReviewUserAvatar(name: review.reviewer, avatarUrl: review.avatarUrl, size: avatarSize),
        SizedBox(width: 8 * scale),
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            children: [
              Text(
                review.reviewer,
                maxLines: 1,
                overflow: .ellipsis,
                style: TextStyle(color: mono.text, fontSize: 13 * scale, height: 1.15, fontWeight: .w700),
              ),
              SizedBox(height: 2 * scale),
              if (hasSubline)
                Row(
                  children: [
                    if (review.starRating != null) ReviewStarRating(rating: review.starRating!, size: 12 * scale),
                    if (review.starRating != null && dateText != null) SizedBox(width: 6 * scale),
                    if (dateText != null)
                      Flexible(
                        child: Text(
                          dateText,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: TextStyle(color: mono.textMuted, fontSize: 11 * scale, height: 1.15),
                        ),
                      ),
                  ],
                )
              else
                Text(
                  t.discover.reviewPlexUser,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: TextStyle(color: mono.textMuted, fontSize: 11 * scale, height: 1.15),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A rounded review card with the focus border, as used on the TV rail.
class ReviewCard extends StatelessWidget {
  final MediaReview review;
  final double width;
  final double height;
  final double scale;

  const ReviewCard({super.key, required this.review, required this.width, required this.height, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    final radius = tokens(context).radiusSm;
    return SizedBox(
      width: width,
      height: height,
      child: CardFocusBorder(
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: ReviewCardContent(review: review, scale: scale),
        ),
      ),
    );
  }
}

/// The whole review in a dialog (the card may cut the quote short).
Future<void> showReviewDialog(BuildContext context, MediaReview review) {
  return showScopedDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: review.isPlexUser ? _buildPlexUserDialogTitle(ctx, review) : _buildCriticDialogTitle(ctx, review),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(child: Text(review.text, style: Theme.of(ctx).textTheme.bodyLarge)),
      ),
      actions: [
        DialogActionButton(
          autofocus: true,
          onPressed: () => Navigator.of(ctx).pop(),
          label: t.common.close,
          isPrimary: true,
        ),
      ],
    ),
  );
}

Widget _buildCriticDialogTitle(BuildContext ctx, MediaReview review) {
  return Row(
    children: [
      if (review.verdict != .unknown) ...[
        ReviewVerdictIcon(verdict: review.verdict, size: 24),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            Text(review.reviewer),
            if (review.source != null) Text(review.source!, style: Theme.of(ctx).textTheme.bodyMedium),
          ],
        ),
      ),
    ],
  );
}

Widget _buildPlexUserDialogTitle(BuildContext ctx, MediaReview review) {
  final dateText = review.date != null ? formatAbbreviatedDateTime(review.date!) : null;
  final mutedStyle = Theme.of(ctx).textTheme.bodyMedium?.copyWith(color: tokens(ctx).textMuted);

  return Row(
    children: [
      _ReviewUserAvatar(name: review.reviewer, avatarUrl: review.avatarUrl, size: 36),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            Text(review.reviewer),
            if (review.starRating != null || dateText != null) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (review.starRating != null) ReviewStarRating(rating: review.starRating!, size: 16),
                  if (dateText != null) Text(dateText, style: mutedStyle),
                ],
              ),
            ] else
              Text(t.discover.reviewPlexUser, style: mutedStyle),
          ],
        ),
      ),
    ],
  );
}

/// Horizontal review row for the scrolling detail page (phones, tablets,
/// desktop). Same locked-focus model as the cast strip: one focus node, a
/// highlighted index, and the parent decides what is above and below.
class ReviewStrip extends StatefulWidget {
  final List<MediaReview> reviews;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateDown;

  const ReviewStrip({super.key, required this.reviews, this.onNavigateUp, this.onNavigateDown});

  static double cardWidthFor(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return (width * 0.8).clamp(240.0, 340.0).toDouble();
  }

  static const double cardHeight = 168;
  static const double _gap = 12;

  @override
  State<ReviewStrip> createState() => ReviewStripState();
}

class ReviewStripState extends State<ReviewStrip> {
  late final FocusNode _focusNode;
  final ScrollController _scrollController = ScrollController();
  int _focusedIndex = 0;

  int get focusedIndex => _focusedIndex;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: 'review_row')..addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(ReviewStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reviews.isEmpty) {
      _focusedIndex = 0;
    } else if (_focusedIndex >= widget.reviews.length) {
      _focusedIndex = widget.reviews.length - 1;
    }
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_handleFocusChange)
      ..dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (mounted) setState(() {});
  }

  void requestFocus() {
    if (widget.reviews.isEmpty) return;
    _focusNode.requestFocus();
    _scrollToFocused();
  }

  void _scrollToFocused() {
    scrollListToIndex(
      _scrollController,
      _focusedIndex,
      itemExtent: ReviewStrip.cardWidthFor(context) + ReviewStrip._gap,
      leadingPadding: 0,
    );
  }

  void _moveFocus(int delta) {
    if (widget.reviews.isEmpty) return;
    final target = (_focusedIndex + delta).clamp(0, widget.reviews.length - 1).toInt();
    if (target == _focusedIndex) return;
    setState(() => _focusedIndex = target);
    _scrollToFocused();
  }

  void _open(int index) {
    if (_focusedIndex != index) setState(() => _focusedIndex = index);
    _focusNode.requestFocus();
    showReviewDialog(context, widget.reviews[index]);
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (key.isBackKey || widget.reviews.isEmpty) return KeyEventResult.ignored;
    final selectResult = handleOneShotSelect(event, () => _open(_focusedIndex));
    if (selectResult != KeyEventResult.ignored) return selectResult;
    if (!event.isActionable) return KeyEventResult.ignored;
    if (key.isContextMenuKey) return KeyEventResult.handled;
    if (key.isLeftKey) {
      _moveFocus(-1);
      return KeyEventResult.handled;
    }
    if (key.isRightKey) {
      _moveFocus(1);
      return KeyEventResult.handled;
    }
    if (key.isUpKey && widget.onNavigateUp != null) {
      widget.onNavigateUp!();
      return KeyEventResult.handled;
    }
    if (key.isDownKey && widget.onNavigateDown != null) {
      widget.onNavigateDown!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final cardWidth = ReviewStrip.cardWidthFor(context);
    final radius = tokens(context).radiusSm;
    return Focus(
      focusNode: _focusNode,
      descendantsAreFocusable: false,
      onKeyEvent: _handleKeyEvent,
      child: SizedBox(
        height: ReviewStrip.cardHeight + 10,
        child: HorizontalScrollWithArrows(
          controller: _scrollController,
          builder: (scrollController) => ListView.builder(
            addAutomaticKeepAlives: false,
            controller: scrollController,
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.symmetric(vertical: 5),
            itemCount: widget.reviews.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(right: ReviewStrip._gap),
              child: FocusBuilders.buildLockedFocusWrapper(
                context: context,
                isFocused: _focusNode.hasFocus && index == _focusedIndex,
                borderRadius: radius,
                onTap: () => _open(index),
                delegateFocusBorder: true,
                child: ReviewCard(
                  key: ValueKey('review-card-$index'),
                  review: widget.reviews[index],
                  width: cardWidth,
                  height: ReviewStrip.cardHeight,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
