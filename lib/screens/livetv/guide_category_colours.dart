import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../models/livetv_program_category.dart';
import '../../theme/mono_tokens.dart';

/// Hue for a programme category in the colour-coded guide (#3290), or null
/// for programmes that stay untinted.
Color? guideCategoryColour(LiveTvProgramCategory category) => switch (category) {
  LiveTvProgramCategory.movie => const Color(0xFF9C6ADE),
  LiveTvProgramCategory.sports => const Color(0xFF3FAE5A),
  LiveTvProgramCategory.news => const Color(0xFF3D8BD9),
  LiveTvProgramCategory.kids => const Color(0xFFF0A030),
  LiveTvProgramCategory.other => null,
};

/// [base] tinted with [category]'s hue; past programmes get a fainter wash so
/// they still read as past. Untinted categories return [base] unchanged.
Color tintGuideCell(Color base, LiveTvProgramCategory category, {required bool isPast}) {
  final hue = guideCategoryColour(category);
  if (hue == null) return base;
  return Color.alphaBlend(hue.withValues(alpha: isPast ? 0.12 : 0.28), base);
}

String guideCategoryLabel(LiveTvProgramCategory category) => switch (category) {
  LiveTvProgramCategory.movie => t.liveTv.categoryMovie,
  LiveTvProgramCategory.sports => t.liveTv.categorySports,
  LiveTvProgramCategory.news => t.liveTv.categoryNews,
  LiveTvProgramCategory.kids => t.liveTv.categoryKids,
  LiveTvProgramCategory.other => '',
};

/// The colour key shown under the guide while colour coding is on. Purely
/// informational: it takes no focus, so D-pad navigation is unchanged.
class GuideCategoryLegend extends StatelessWidget {
  const GuideCategoryLegend({super.key});

  static const categories = [
    LiveTvProgramCategory.movie,
    LiveTvProgramCategory.sports,
    LiveTvProgramCategory.news,
    LiveTvProgramCategory.kids,
  ];

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(color: tk.textMuted);
    return ExcludeFocus(
      child: Semantics(
        label: t.liveTv.categoryLegend,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Wrap(
            spacing: 16,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final category in categories)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: guideCategoryColour(category),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(guideCategoryLabel(category), style: style),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
