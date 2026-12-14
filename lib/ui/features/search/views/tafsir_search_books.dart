import 'package:flutter/widgets.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/widgets/radio_row.dart';
import 'package:holyquran/ui/core/widgets/tafsir_text.dart';
import 'package:holyquran/ui/features/search/view_models/tafsir_search_view_model.dart';

/// The books the tafsir mode searches (`TF-07`): all the downloaded ones
/// together, or one alone, as a single-choice list of the radio rows the
/// default tafsir is chosen from. Nothing is shown while fewer than two
/// books are downloaded, as there is then nothing to choose between.
class TafsirSearchBooks extends StatelessWidget {
  const TafsirSearchBooks({required this.viewModel, super.key});

  final TafsirSearchViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final books = viewModel.books;
    if (books.isEmpty) return const SizedBox.shrink();
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RadioRow(
            selected: viewModel.allBooks,
            onTap: () => viewModel.chooseBook(null),
            child: Text(
              AppLocalizations.of(context).searchModeTafsir,
              style: RadioRow.labelStyle.copyWith(color: context.colors.ink),
            ),
          ),
          for (final book in books)
            RadioRow(
              key: ValueKey(book.packId),
              selected: book.chosen,
              onTap: () => viewModel.chooseBook(book.packId),
              child: TafsirText(book.title, style: RadioRow.labelStyle),
            ),
        ],
      ),
    );
  }
}
