import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'package:holyquran/domain/models/copy_form.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/quran_text.dart';
import 'package:holyquran/ui/core/widgets/radio_row.dart';
import 'package:holyquran/ui/core/widgets/stepper.dart';
import 'package:holyquran/ui/core/widgets/surah_name.dart';

/// The copy sheet (Share.dc.html): a handle, «نسخ الآية», the copy forms as
/// a radio group, a preview of what the selected form copies, and «انسخ».
/// With more than one ayah in reach it also has a `Stepper` for how many
/// consecutive ayat are copied (D-243 (6)), placed as `RangeSheet` places its
/// own, and, above 1, is titled «نسخ الآيات».
///
/// [forms] are the forms offered, in order.
/// The preview shows [ayah], read from the pack, quoted, followed by the
/// reference of [surahName], with [ayahNumber] when given, when the selected
/// form has one; it is hidden while [ayah] is null. What is copied is read
/// from the pack again when [onCopy] runs, never from the preview (SH-05).
/// Disabled while [onCopy] is null.
///
/// The stepper is shown when [onCountChanged] is given and [maxCount] is above
/// 1, with [count] ayat chosen. The preview of a [count] above 1 is [ayat],
/// consecutive from the ayah numbered [firstAyah], in place of [ayah]; the
/// reference of the full form then names the first and the last.
class CopySheet extends StatelessWidget {
  const CopySheet({
    required this.forms,
    required this.selected,
    required this.onSelected,
    required this.onCopy,
    this.ayah,
    this.surahName,
    this.ayahNumber,
    this.count = 1,
    this.maxCount = 1,
    this.onCountChanged,
    this.ayat,
    this.firstAyah,
    super.key,
  }) : assert(ayahNumber == null || surahName != null),
       assert(ayat == null || (ayah == null && firstAyah != null)),
       assert(1 <= count && count <= maxCount || maxCount == 1);

  final List<CopyForm> forms;
  final CopyForm selected;
  final ValueChanged<CopyForm> onSelected;
  final VoidCallback? onCopy;
  final PackText? ayah;
  final PackText? surahName;
  final int? ayahNumber;
  final int count;
  final int maxCount;
  final ValueChanged<int>? onCountChanged;
  final List<PackText>? ayat;
  final int? firstAyah;

  @override
  Widget build(BuildContext context) {
    assert(forms.contains(selected), 'The selected form is not shown.');
    final colors = context.colors;
    final l10n = AppLocalizations.of(context);
    final ayah = this.ayah;
    final ayat = this.ayat;
    final onCountChanged = this.onCountChanged;
    final title = count > 1 ? l10n.copySheetTitleRange : l10n.copySheetTitle;
    return CopySheetFrame(
      scrolling: ayat != null
          ? _RangePreview(
              ayat: ayat,
              firstAyah: firstAyah!,
              surahName: surahName,
              numbered: selected == CopyForm.withSurahAndNumber,
            )
          : ayah != null
          ? _Preview(ayah: ayah, surahName: surahName, ayahNumber: ayahNumber)
          : null,
      footer: [
        CopySheetFrame.action(
          Button(label: l10n.copyAction, onPressed: onCopy),
        ),
      ],
      children: [
        CopySheetTitle(title),
        Semantics(
          container: true,
          explicitChildNodes: true,
          role: SemanticsRole.radioGroup,
          label: title,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final form in forms)
                RadioRow(
                  label: _labelOf(form, l10n),
                  selected: form == selected,
                  onTap: () => onSelected(form),
                  child: Text(
                    _labelOf(form, l10n),
                    style: RadioRow.labelStyle.copyWith(color: colors.ink),
                  ),
                ),
            ],
          ),
        ),
        if (onCountChanged != null && maxCount > 1)
          Stepper(
            label: l10n.copyRangeCount,
            value: count,
            max: maxCount,
            onChanged: onCountChanged,
          ),
      ],
    );
  }
}

/// What the selected form copies: the ayah between the format's brackets,
/// and the reference after it.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.ayah,
    required this.surahName,
    required this.ayahNumber,
  });

  final PackText ayah;
  final PackText? surahName;
  final int? ayahNumber;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final surahName = this.surahName;
    return _PreviewBox(
      child: QuranText.quoted(
        ayah,
        after: surahName == null
            ? null
            : SurahName.span(
                surahName,
                format: ayahNumber == null
                    ? SurahNameFormat.copyReferenceSurah
                    : SurahNameFormat.copyReference,
                ayah: ayahNumber,
                style: _referenceStyle.copyWith(color: colors.inkMuted),
                l10n: AppLocalizations.of(context),
              ),
      ),
    );
  }
}

/// What the selected form copies of several ayat: each with its number
/// between the format's brackets, and the reference after them, which names
/// the first and the last ayah in the full form.
class _RangePreview extends StatelessWidget {
  const _RangePreview({
    required this.ayat,
    required this.firstAyah,
    required this.surahName,
    required this.numbered,
  });

  final List<PackText> ayat;
  final int firstAyah;
  final PackText? surahName;
  final bool numbered;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final surahName = this.surahName;
    final referenceStyle = _referenceStyle.copyWith(color: colors.inkMuted);
    return _PreviewBox(
      child: QuranText.quotedRange(
        ayat,
        firstAyah: firstAyah,
        numberStyle: referenceStyle,
        after: surahName == null
            ? null
            : SurahName.span(
                surahName,
                format: numbered
                    ? SurahNameFormat.copyReferenceRange
                    : SurahNameFormat.copyReferenceSurah,
                ayah: numbered ? firstAyah : null,
                lastAyah: numbered ? firstAyah + ayat.length - 1 : null,
                style: referenceStyle,
                l10n: AppLocalizations.of(context),
              ),
      ),
    );
  }
}

/// The frame of a preview: `ground` with a `line` border and rounded corners.
class _PreviewBox extends StatelessWidget {
  const _PreviewBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: _previewGap),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.ground,
          border: Border.all(color: colors.line),
          borderRadius: BorderRadius.circular(AppRadius.radiusButton),
        ),
        child: Padding(padding: _previewPadding, child: child),
      ),
    );
  }
}

/// The title of a sheet on [CopySheetFrame], as Share.dc.html draws it: 19
/// semibold on `ink`, with the board's padding, announced as a heading.
class CopySheetTitle extends StatelessWidget {
  const CopySheetTitle(this.text, {super.key}) : _surah = null, _ayah = null;

  /// The title «سورة {name} · الآية {ayah}», the name being the pack's, drawn
  /// by [SurahName] in the same style.
  const CopySheetTitle.surahWithAyah(
    PackText name, {
    required int this._ayah,
    super.key,
  }) : text = null,
       _surah = name;

  final String? text;
  final PackText? _surah;
  final int? _ayah;

  @override
  Widget build(BuildContext context) {
    final style = _titleStyle.copyWith(color: context.colors.ink);
    final text = this.text;
    return Padding(
      padding: _titlePadding,
      child: Semantics(
        header: true,
        child: text != null
            ? Text(text, style: style)
            : SurahName(
                _surah!,
                format: SurahNameFormat.titledWithAyah,
                ayah: _ayah,
                style: style,
              ),
      ),
    );
  }
}

/// The copy sheet's frame (Share.dc.html): `surface` with the sheet shadow,
/// rounded top corners, the handle, and [children] a fixed gap apart. The
/// share sheet, which the identity does not draw, takes it too.
///
/// [footer], the sheet's action, stays at the bottom of the sheet, in view,
/// and everything above it scrolls in the room it leaves when the screen is
/// shorter than the sheet. Given [scrolling], that part alone scrolls, held
/// to the room [children] and [footer] leave, as long as that room is at
/// least [footer]'s own height, enough to read from; at its natural height it
/// looks as it would among [children]. When the room is less, as on a phone
/// held sideways, [children] and [scrolling] scroll together above [footer].
/// Only when [footer] takes more than half of the screen, at an extreme text
/// scale on a small screen, does the whole sheet scroll, [footer] last.
class CopySheetFrame extends StatelessWidget {
  const CopySheetFrame({
    required this.children,
    this.scrolling,
    this.footer = const [],
    super.key,
  });

  /// [button] with the space the board sets above the sheet's button.
  static Widget action(Widget button) => Padding(
    padding: const EdgeInsets.only(top: _buttonGap),
    child: button,
  );

  final List<Widget> children;

  /// The part that scrolls inside the sheet, between [children] and [footer].
  final Widget? scrolling;

  /// What stays below [children] and [scrolling], in view.
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scrolling = this.scrolling;
    // The sheet route keeps no safe area at the bottom; the button stays
    // above the home indicator and the gesture strip.
    // CSS adds the border to the padding; Flutter draws it over the padding,
    // so the content is moved down by its width.
    final padding = _padding.copyWith(
      top: _padding.top + _topBorder,
      bottom: _padding.bottom + MediaQuery.viewPaddingOf(context).bottom,
    );
    final handle = Center(
      child: Container(
        width: _handleSize.width,
        height: _handleSize.height,
        decoration: BoxDecoration(
          color: colors.line,
          borderRadius: _handleRadius,
        ),
      ),
    );
    Widget column(List<Widget> parts) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: parts,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.line)),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.radiusSheet),
        ),
        boxShadow: context.shadows.shadowSheet,
      ),
      // One tree shape whether or not there is a body, so that a body that
      // comes and goes (the ayah is read after the sheet opens) does not
      // rebuild the children above it and take the focus from them.
      child: LayoutBuilder(
        builder: (context, sheet) {
          final available = sheet.maxHeight - padding.vertical;
          return SingleChildScrollView(
            padding: padding,
            child: _PinnedFoot(
              available: available,
              gap: _gap,
              children: [
                LayoutBuilder(
                  builder: (context, region) => SingleChildScrollView(
                    child: _HeadAndBody(
                      viewport: region.maxHeight,
                      // The foot's height, from the room it left the region.
                      minBody: footer.isEmpty || !region.hasBoundedHeight
                          ? 0
                          : available - region.maxHeight - _gap,
                      gap: _gap,
                      children: [
                        column([handle, ...children]),
                        SingleChildScrollView(
                          child: scrolling ?? const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
                column(footer),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Lays out a sheet's scrolling region and, a gap below it, its foot. The
/// foot takes its own height and the region is held to the room it leaves in
/// [available], so that the foot stays in view; the region scrolls in it.
/// When that room is less than the foot's own height, the region takes its
/// own height and the sheet, in the scroll view around this, scrolls as a
/// whole, so that the foot can still be reached and nothing overflows.
class _PinnedFoot extends MultiChildRenderObjectWidget {
  const _PinnedFoot({
    required this.available,
    required this.gap,
    required super.children,
  });

  final double available;
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPinnedFoot(available: available, gap: gap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPinnedFoot renderObject,
  ) {
    renderObject
      ..available = available
      ..gap = gap;
  }
}

class _RenderPinnedFoot extends _RenderStack {
  _RenderPinnedFoot({required this._available, required super.gap});

  double _available;
  double get available => _available;
  set available(double value) {
    if (_available == value) return;
    _available = value;
    markNeedsLayout();
  }

  // No dry layout: the region holds a LayoutBuilder, which has none.
  @override
  ({Size size, double gap}) _layout(
    BoxConstraints constraints,
    ChildLayouter layoutChild,
  ) {
    final width = constraints.maxWidth;
    final [region, foot] = _parts;
    final footHeight = layoutChild(
      foot,
      BoxConstraints.tightFor(width: width),
    ).height;
    final footGap = footHeight > 0 ? gap : 0.0;
    final room = available - footGap - footHeight;
    final regionHeight = layoutChild(
      region,
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: room >= footHeight ? room : double.infinity,
      ),
    ).height;
    return (
      size: constraints.constrain(
        Size(width, regionHeight + footGap + footHeight),
      ),
      gap: footGap,
    );
  }
}

/// Lays out, top to bottom and a gap apart, the fixed head and the scrolling
/// body of a sheet; a body with no height takes no gap. The body is held to
/// the room the head leaves in [viewport] when that room is at least
/// [minBody], enough to read from; when it is less, the body takes its own
/// height and the head and the body, in the scroll view around this, scroll
/// together.
class _HeadAndBody extends MultiChildRenderObjectWidget {
  const _HeadAndBody({
    required this.viewport,
    required this.minBody,
    required this.gap,
    required super.children,
  });

  final double viewport;
  final double minBody;
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeadAndBody(viewport: viewport, minBody: minBody, gap: gap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHeadAndBody renderObject,
  ) {
    renderObject
      ..viewport = viewport
      ..minBody = minBody
      ..gap = gap;
  }
}

class _RenderHeadAndBody extends _RenderStack {
  _RenderHeadAndBody({
    required this._viewport,
    required this._minBody,
    required super.gap,
  });

  double _viewport;
  double get viewport => _viewport;
  set viewport(double value) {
    if (_viewport == value) return;
    _viewport = value;
    markNeedsLayout();
  }

  double _minBody;
  double get minBody => _minBody;
  set minBody(double value) {
    if (_minBody == value) return;
    _minBody = value;
    markNeedsLayout();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, ChildLayoutHelper.dryLayoutChild).size;

  @override
  ({Size size, double gap}) _layout(
    BoxConstraints constraints,
    ChildLayouter layoutChild,
  ) {
    final width = constraints.maxWidth;
    final [head, body] = _parts;
    final headHeight = layoutChild(
      head,
      BoxConstraints.tightFor(width: width),
    ).height;
    final room = viewport - headHeight - gap;
    final bodyHeight = layoutChild(
      body,
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: room >= minBody ? room : double.infinity,
      ),
    ).height;
    final bodyGap = bodyHeight > 0 ? gap : 0.0;
    return (
      size: constraints.constrain(
        Size(width, headHeight + bodyGap + bodyHeight),
      ),
      gap: bodyGap,
    );
  }
}

/// Two boxes, the first above the second, the given gap apart, as full wide
/// as the constraints allow.
abstract class _RenderStack extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, MultiChildLayoutParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, MultiChildLayoutParentData> {
  _RenderStack({required this._gap});

  double _gap;
  double get gap => _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  List<RenderBox> get _parts => [firstChild!, childAfter(firstChild!)!];

  /// The size of this box, and the gap between the two parts.
  ({Size size, double gap}) _layout(
    BoxConstraints constraints,
    ChildLayouter layoutChild,
  );

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! MultiChildLayoutParentData) {
      child.parentData = MultiChildLayoutParentData();
    }
  }

  @override
  void performLayout() {
    final (:size, :gap) = _layout(constraints, ChildLayoutHelper.layoutChild);
    this.size = size;
    final [first, second] = _parts;
    (first.parentData! as MultiChildLayoutParentData).offset = Offset.zero;
    (second.parentData! as MultiChildLayoutParentData).offset = Offset(
      0,
      first.size.height + gap,
    );
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToHighestActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

String _labelOf(CopyForm form, AppLocalizations l10n) => switch (form) {
  CopyForm.ayahOnly => l10n.copyAyahOnly,
  CopyForm.withSurah => l10n.copyWithSurah,
  CopyForm.withSurahAndNumber => l10n.copyWithSurahAndNumber,
};

// Share.dc.html, the copy sheet: `padding:18px 22px 22px;gap:6px`, corners
// `border-radius:28px` (radius-sheet) on #FFFBF2 (surface) with the sheet
// shadow (shadow-sheet). Docked as a bottom sheet, it takes `.qk-sheet`'s top
// corners and `border-top: 1px solid var(--line)`, which keeps its edge in
// the contrast theme, where the shadow is none.
const EdgeInsets _padding = EdgeInsets.fromLTRB(22, 18, 22, 22);
// .qk-sheet: `border-top: 1px`, BorderSide's default width.
const double _topBorder = 1;
const double _gap = 6;

// Share.dc.html, the handle: `width:40px;height:5px;border-radius:3px` in
// #DDD2B8 (line).
const Size _handleSize = Size(40, 5);
const BorderRadius _handleRadius = BorderRadius.all(Radius.circular(3));

// Share.dc.html, the title: `font-size:19px;font-weight:600;
// padding:8px 0 4px`, no line height set.
const EdgeInsets _titlePadding = EdgeInsets.only(
  top: AppSpacing.space2,
  bottom: AppSpacing.space1,
);
const TextStyle _titleStyle = TextStyle(
  inherit: false,
  fontFamily: AppFonts.sans,
  fontSize: 19,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
  leadingDistribution: TextLeadingDistribution.even,
);

// Share.dc.html l.54, the preview: `margin-top:6px` beyond the column's 6px
// gap; `border-radius:16px` (radius-button) on #F8F2E4 (ground) with
// `border:1px solid #DDD2B8` (line); `padding:12px 14px`, 12 being space-3.
// CSS adds the border to the padding; Flutter draws it over the padding, so
// the padding grows by its width.
const double _previewGap = 6;
const double _previewBorder = 1;
const EdgeInsets _previewPadding = EdgeInsets.symmetric(
  vertical: AppSpacing.space3 + _previewBorder,
  horizontal: 14 + _previewBorder,
);

// Share.dc.html l.54, the reference: `font-size:15px` in #51605D
// (ink-muted), no weight or line height set, the space between the two
// spans included.
const TextStyle _referenceStyle = TextStyle(
  inherit: false,
  fontFamily: AppFonts.sans,
  fontSize: 15,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
  leadingDistribution: TextLeadingDistribution.even,
);

// Share.dc.html, the button: `margin-top:10px` beyond the column's 6px gap.
const double _buttonGap = 10;
