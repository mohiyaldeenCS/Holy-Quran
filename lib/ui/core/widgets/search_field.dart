import 'package:flutter/material.dart' hide Icon, IconButton;

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/icon.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';

// .qk-search: gap 10px.
const double _gap = 10;
// .qk-search: padding-inline 16px 6px; the start is space-4.
const double _endInset = 6;
// SearchField in index.jsx: <Icon name="search" size={22} />, and the
// microphone's <Icon name="mic" size={22} />, whose place the clear button
// takes (D-089, 5).
const double _iconSize = 22;

/// The box of `.qk-search`, which the go-to sheet's number field takes too.
abstract final class SearchFieldBox {
  // .qk-search: height 56px.
  static const double height = 56;

  // .qk-search: box-shadow inset 0 0 0 1.5px var(--line-strong);
  // :focus-within: inset 0 0 0 2px var(--primary).
  static const double ringWidth = 1.5;
  static const double focusedRingWidth = 2;

  // .qk-search-input: font-size 18px; font-weight 600; ::placeholder 400. No
  // line height is set, so it is the font's own (CSS `normal`); the style does
  // not inherit, so the ambient body line height cannot reach it.
  static const TextStyle inputStyle = TextStyle(
    inherit: false,
    fontFamily: AppFonts.sans,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
    textBaseline: TextBaseline.alphabetic,
  );

  /// The hint's style: the input's at 400, in [color].
  static TextStyle hintStyle(Color color) =>
      inputStyle.copyWith(color: color, fontWeight: FontWeight.w400);
}

/// The search field (`SearchField`, `.qk-search`): the search icon and the
/// text, 56 high on `surface` with a `line-strong` ring that turns into a
/// 2 px `primary` ring while anything in it has focus. Its hint and spoken
/// name are «ابحث في القرآن»; the keyboard's action key searches.
///
/// The voice button is deferred, so it is not drawn. While the field holds
/// text, a plain 48 clear button stands in its place; when it is empty,
/// nothing does (D-089, 5). Clearing reports the empty text to [onChanged].
class SearchField extends StatefulWidget {
  const SearchField({
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    this.enabled = true,
    this.hint,
    super.key,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  /// Whether text can be typed. A field that cannot yet search is disabled
  /// rather than left to do nothing.
  final bool enabled;

  /// The hint and spoken name, «ابحث في القرآن» when null. The bookmarks
  /// screen, which searches the user's own marks, names what it searches.
  final String? hint;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  bool _focused = false;

  void _onFocusChange(bool focused) {
    if (focused != _focused) setState(() => _focused = focused);
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = AppLocalizations.of(context);
    final hint = widget.hint ?? l10n.searchFieldHint;
    final input = Material(
      // TextField draws through Material; the field itself has no Material
      // look.
      type: MaterialType.transparency,
      child: TextField(
        controller: widget.controller,
        enabled: widget.enabled,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        textDirection: TextDirection.rtl,
        textInputAction: TextInputAction.search,
        style: SearchFieldBox.inputStyle.copyWith(color: colors.ink),
        // .qk-search-input sets no caret-color, so the caret is its ink.
        cursorColor: colors.ink,
        // Not collapsed: the decorator keeps the input at least target-min
        // high, centred, so the text is a 48 target as `.qk-search-input`'s
        // `height: 100%` makes it one.
        decoration: InputDecoration(
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
          hintText: hint,
          hintStyle: SearchFieldBox.hintStyle(colors.inkMuted),
        ),
      ),
    );
    // :focus-within: the clear button's focus turns the ring too.
    // A boundary of its own: without one, the field's node takes in the
    // loose texts of its neighbours and spans their whole area, an unnamed
    // text field to a screen reader.
    return Semantics(
      container: true,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onFocusChange: _onFocusChange,
        child: DecoratedBox(
          // A border drawn inside the box, as an inset box-shadow: no layout.
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.radiusButton),
            border: Border.all(
              color: _focused ? colors.primary : colors.lineStrong,
              width: _focused
                  ? SearchFieldBox.focusedRingWidth
                  : SearchFieldBox.ringWidth,
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SearchFieldBox.height),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: AppSpacing.space4,
                end: _endInset,
              ),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: widget.controller,
                builder: (context, value, field) => Row(
                  spacing: _gap,
                  children: [
                    Icon(
                      IconName.search,
                      size: _iconSize,
                      color: colors.inkMuted,
                    ),
                    Expanded(
                      child: Semantics(
                        // `aria-label`: the shown hint names the empty field;
                        // once it holds text, the hint is gone and this does.
                        label: value.text.isEmpty ? null : hint,
                        child: field,
                      ),
                    ),
                    if (value.text.isNotEmpty)
                      IconButton(
                        icon: IconName.close,
                        label: l10n.searchFieldClear,
                        iconSize: _iconSize,
                        onPressed: _clear,
                      ),
                  ],
                ),
                child: input,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
