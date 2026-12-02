import 'package:flutter/material.dart';

import '../../../app/theme.dart';

/// Calm, monochrome stack of tappable follow-up questions rendered beneath
/// the latest completed assistant message.
class FollowUpSuggestions extends StatelessWidget {
  const FollowUpSuggestions({
    super.key,
    required this.suggestions,
    required this.isLoading,
    required this.onSelect,
  });

  final List<String> suggestions;
  final bool isLoading;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    if (!isLoading && suggestions.isEmpty) {
      return const SizedBox.shrink();
    }

    final colors = context.chinwag;

    if (isLoading && suggestions.isEmpty) {
      return Padding(
        key: const Key('follow_up_loading'),
        padding: const EdgeInsets.only(top: 2, bottom: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: colors.inkMuted,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Suggesting follow-ups…',
              style: TextStyle(
                fontSize: 12,
                color: colors.inkMuted,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      key: const Key('follow_up_suggestions_list'),
      padding: const EdgeInsets.only(top: 2, bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: List<Widget>.generate(suggestions.length, (index) {
          final question = suggestions[index];
          return Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 6),
            child: Material(
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
                side: BorderSide(color: colors.hairline, width: 0.75),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: Key('follow_up_suggestion_$index'),
                onTap: () => onSelect(question),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.subdirectory_arrow_right_rounded,
                          size: 15,
                          color: colors.inkMuted,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          question,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.35,
                            color: colors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
