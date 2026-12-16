import 'package:flutter/widgets.dart';

import 'package:holyquran/l10n/app_localizations.dart';
import 'package:holyquran/ui/core/theme/theme_context.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';
import 'package:holyquran/ui/core/widgets/button.dart';
import 'package:holyquran/ui/core/widgets/copy_sheet.dart';
import 'package:holyquran/ui/core/widgets/integrity_alert.dart';
import 'package:holyquran/ui/features/crash_offer/view_models/crash_offer_view_model.dart';
import 'package:provider/provider.dart';

/// The sheet that offers to send the crash record (NF-21, D-286): what the
/// record holds, then «أرسل التقرير» and «احذفه». It is the identity's sheet
/// frame, as the delete-recitation sheet uses it, with the identity's
/// buttons, which do nothing while one of them runs, and Back and the scrim
/// close nothing meanwhile. It closes, once, when the view model sent or
/// deleted the record, and only while its own route is the current one;
/// leaving it any other way is the caller's to settle
/// ([CrashOfferViewModel.dismiss]).
class CrashOfferSheet extends StatelessWidget {
  const CrashOfferSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final viewModel = context.watch<CrashOfferViewModel>();
    return PopScope(
      canPop: !viewModel.busy,
      child: CopySheetFrame(
        children: [
          CopySheetTitle(l10n.crashOfferTitle),
          Text(
            l10n.crashOfferBody,
            style: AppTextStyles.body.copyWith(color: context.colors.ink),
          ),
          if (viewModel.notOpened)
            IntegrityAlert(title: l10n.reportMailNotOpened),
          CopySheetFrame.action(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.space2,
              children: [
                Button(
                  label: l10n.crashOfferSend,
                  onPressed: viewModel.busy
                      ? null
                      : () => _send(context, viewModel, l10n),
                ),
                Button(
                  label: l10n.crashOfferDecline,
                  variant: ButtonVariant.outline,
                  onPressed: viewModel.busy
                      ? null
                      : () => _decline(context, viewModel),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _send(
    BuildContext context,
    CrashOfferViewModel viewModel,
    AppLocalizations l10n,
  ) async {
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    final sent = await viewModel.send(
      subject: l10n.crashReportSubject,
      separator: l10n.dataSeparator,
    );
    _close(navigator, route, closed: sent);
  }

  Future<void> _decline(
    BuildContext context,
    CrashOfferViewModel viewModel,
  ) async {
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    final declined = await viewModel.decline();
    _close(navigator, route, closed: declined);
  }

  /// The navigator is the root one, so only the sheet's own route being on top
  /// says the sheet is still there: popping otherwise would remove home.
  void _close(
    NavigatorState navigator,
    ModalRoute<Object?>? route, {
    required bool closed,
  }) {
    if (closed && route?.isCurrent == true) navigator.pop();
  }
}
