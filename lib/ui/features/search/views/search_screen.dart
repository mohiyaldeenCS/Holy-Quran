import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/ui/core/base_pack_problem.dart';
import 'package:holyquran/ui/core/metrics/search_metrics.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/base_pack_alert.dart';
import 'package:holyquran/ui/core/widgets/icon_button.dart';
import 'package:holyquran/ui/core/widgets/icon_paths.g.dart';
import 'package:holyquran/ui/core/widgets/mode_chips.dart';
import 'package:holyquran/ui/core/widgets/number_field.dart';
import 'package:holyquran/ui/core/widgets/place_refusal.dart';
import 'package:holyquran/ui/core/widgets/search_field.dart';
import 'package:holyquran/ui/features/search/view_models/search_view_model.dart';
import 'package:holyquran/ui/features/search/view_models/tafsir_search_view_model.dart';
import 'package:holyquran/ui/features/search/views/pinned_controls.dart';
import 'package:holyquran/ui/features/search/views/search_history.dart';
import 'package:holyquran/ui/features/search/views/search_results.dart';
import 'package:holyquran/ui/features/search/views/tafsir_search_books.dart';
import 'package:holyquran/ui/features/search/views/tafsir_search_results.dart';

/// The search screen (`SR-01` to `SR-07`, `SR-10`) as the Search board draws
/// it: the back button and title, the field, the chips of the search kinds
/// the pack has data for, the summary and the result cards. The board does
/// not draw the scope, which `SR-06` asks for: it is a second group of chips
/// and a number field built from the same parts. [viewModel] is null while
/// the app has no verified base pack, and then the title is shown with the
/// alert of [baseProblem], or alone when there is none (D-180).
///
/// With a [tafsirViewModel] the chips of the search kinds are followed by the
/// chip of the tafsir mode (`TF-07`): the same field then searches the
/// downloaded tafsir books, and the scope, which is the Quran's, is not
/// shown.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    required this.viewModel,
    this.tafsirViewModel,
    this.baseProblem,
    super.key,
  });

  final SearchViewModel? viewModel;
  final TafsirSearchViewModel? tafsirViewModel;
  final BasePackProblem? baseProblem;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _field = TextEditingController();
  final _scope = TextEditingController();
  bool _tafsirMode = false;

  @override
  void dispose() {
    _field.dispose();
    _scope.dispose();
    super.dispose();
  }

  void _edit(SearchViewModel viewModel, String text) {
    viewModel.edit(text);
    widget.tafsirViewModel?.edit(text);
  }

  void _chooseMode(SearchViewModel viewModel, int index) {
    final tafsir = widget.tafsirViewModel;
    if (tafsir != null && index == viewModel.kinds.length) {
      setState(() => _tafsirMode = true);
      if (_field.text.trim().isNotEmpty) tafsir.submit(_field.text);
      return;
    }
    setState(() => _tafsirMode = false);
    viewModel.selectKind(index);
  }

  Future<void> _submit(SearchViewModel viewModel, String text) async {
    final tafsir = widget.tafsirViewModel;
    if (_tafsirMode && tafsir != null) {
      await tafsir.submit(text);
      return;
    }
    final target = await viewModel.submit(text);
    // Pushed over the results, so that Back returns to them.
    if (target != null && mounted) {
      unawaited(context.push<void>(Routes.mushafRead(target.start)));
    }
  }

  void _choose(SearchViewModel viewModel, String query) {
    _field.text = query;
    _submit(viewModel, query);
  }

  void _back() => context.canPop() ? context.pop() : context.go(Routes.study);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final viewModel = widget.viewModel;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: SearchMetrics.header,
            child: Row(
              spacing: SearchMetrics.headerGap,
              children: [
                IconButton(
                  icon: IconName.previous,
                  label: l10n.back,
                  tone: IconButtonTone.tint,
                  onPressed: _back,
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.searchTitle,
                      style: SearchMetrics.titleStyle.copyWith(
                        color: context.colors.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (viewModel != null)
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  viewModel,
                  widget.tafsirViewModel,
                ]),
                builder: (context, _) => _body(viewModel),
              ),
            )
          else if (widget.baseProblem case final problem?)
            _BaseAlert(problem),
        ],
      ),
    );
  }

  Widget _body(SearchViewModel viewModel) {
    // A pack that fails its check shows no text, not even in a result
    // (PRD §9.5), whether it failed before the screen opened or after.
    if (!viewModel.hasData) return const _BaseAlert(BasePackProblem.failed);
    // Which chips there are is not known until the pack has answered, which
    // the first index build can make slow: the field waits, disabled.
    if (!viewModel.loaded) {
      return Padding(
        padding: SearchMetrics.controls,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: SearchField(
            controller: _field,
            enabled: false,
            onChanged: viewModel.edit,
            onSubmitted: (_) {},
          ),
        ),
      );
    }
    // The pack could not answer: a failure, shown as a failed search is.
    if (viewModel.kindsFailed) return const _KindsFailed();
    // The pack has no search form this screen knows, so nothing can be
    // searched and there is nothing to show: a field with no data is not
    // shown (docs/DESIGN_SYSTEM.md, "When data is missing").
    if (!viewModel.canSearch) return const SizedBox.shrink();
    return PinnedControls(
      controls: _Controls(
        viewModel: viewModel,
        field: _field,
        scope: _scope,
        tafsirViewModel: widget.tafsirViewModel,
        tafsirMode: _tafsirMode,
        onEdited: (text) => _edit(viewModel, text),
        onMode: (index) => _chooseMode(viewModel, index),
        onSubmitted: (text) => _submit(viewModel, text),
      ),
      results: _results(viewModel),
    );
  }

  List<Widget> _results(SearchViewModel viewModel) {
    final tafsir = widget.tafsirViewModel;
    if (_tafsirMode && tafsir != null) {
      return tafsirSearchSlivers(context, tafsir);
    }
    if (viewModel.typed.trim().isEmpty) {
      return [
        if (viewModel.history.isNotEmpty)
          SearchHistorySliver(
            queries: viewModel.history,
            onChoose: (query) => _choose(viewModel, query),
            onClear: viewModel.canClearHistory ? viewModel.clearHistory : null,
            clearFailed: viewModel.historyClearFailed,
          ),
      ];
    }
    return [if (viewModel.searched) SearchResultsSliver(viewModel: viewModel)];
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.viewModel,
    required this.field,
    required this.scope,
    required this.tafsirViewModel,
    required this.tafsirMode,
    required this.onEdited,
    required this.onMode,
    required this.onSubmitted,
  });

  final SearchViewModel viewModel;
  final TextEditingController field;
  final TextEditingController scope;
  final TafsirSearchViewModel? tafsirViewModel;
  final bool tafsirMode;
  final ValueChanged<String> onEdited;
  final ValueChanged<int> onMode;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tafsir = tafsirViewModel;
    final refusal = tafsirMode ? null : viewModel.refusal;
    final choice = viewModel.scopeChoice;
    final kindLabels = {
      SearchKinds.word: l10n.searchModeWord,
      SearchKinds.bare: l10n.searchModeBare,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: SearchMetrics.controlsGap,
      children: [
        SearchField(
          controller: field,
          hint: tafsirMode && tafsir != null
              ? l10n.searchFieldHintTafsir
              : null,
          onChanged: onEdited,
          onSubmitted: onSubmitted,
        ),
        ModeChips(
          label: l10n.searchModesLabel,
          options: [
            for (final kind in viewModel.kinds) kindLabels[kind]!,
            if (tafsir != null) l10n.searchModeTafsir,
          ],
          selectedIndex: tafsirMode
              ? viewModel.kinds.length
              : viewModel.kindIndex,
          onChanged: onMode,
        ),
        if (tafsirMode && tafsir != null) TafsirSearchBooks(viewModel: tafsir),
        if (!tafsirMode)
          ModeChips(
            label: l10n.searchScopeLabel,
            options: [l10n.searchScopeAll, l10n.goToSurah, l10n.goToJuz],
            selectedIndex: choice.index,
            onChanged: (index) {
              scope.clear();
              viewModel.selectScope(ScopeChoice.values[index]);
            },
          ),
        if (!tafsirMode && choice != ScopeChoice.whole)
          NumberField(
            controller: scope,
            label: choice == ScopeChoice.surah
                ? l10n.searchScopeSurahNumber
                : l10n.searchScopeJuzNumber,
            onChanged: viewModel.setScopeText,
          ),
        if (refusal != null)
          PlaceRefusal(error: refusal, surahName: viewModel.surahName),
        if (tafsirMode && tafsir != null)
          TafsirSearchSummary(viewModel: tafsir)
        else if (viewModel.typed.trim().isNotEmpty &&
            (viewModel.searched || viewModel.failed))
          SearchSummaryLine(viewModel: viewModel),
      ],
    );
  }
}

/// The failed-search sentence where the controls would be, when the pack
/// could not say which form kinds it has.
class _KindsFailed extends StatelessWidget {
  const _KindsFailed();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: SearchMetrics.controls,
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: SearchNothingFound(),
    ),
  );
}

/// The alert of the base pack where the controls would be.
class _BaseAlert extends StatelessWidget {
  const _BaseAlert(this.problem);

  final BasePackProblem problem;

  @override
  Widget build(BuildContext context) => Padding(
    padding: SearchMetrics.controls,
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: BasePackAlert(problem),
    ),
  );
}
