import 'package:flutter/widgets.dart';

import 'package:holyquran/ui/core/widgets/sheet_route.dart';
import 'package:holyquran/ui/features/crash_offer/view_models/crash_offer_view_model.dart';
import 'package:holyquran/ui/features/crash_offer/views/crash_offer_sheet.dart';
import 'package:provider/provider.dart';

/// Shows the crash offer over [child], the home screen, after its first
/// frame, when the provided [CrashOfferViewModel] has records to offer. The
/// first-run setup is left first, as home is not built before it ends. When
/// the sheet is left without a choice, the records are marked offered.
class CrashOfferHost extends StatefulWidget {
  const CrashOfferHost({required this.child, super.key});

  final Widget child;

  @override
  State<CrashOfferHost> createState() => _CrashOfferHostState();
}

class _CrashOfferHostState extends State<CrashOfferHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offer());
  }

  Future<void> _offer() async {
    if (!mounted) return;
    final viewModel = context.read<CrashOfferViewModel>();
    if (!await viewModel.shouldOffer() || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(
      sheetRoute<void>(
        context,
        builder: (_) => ChangeNotifierProvider.value(
          value: viewModel,
          child: const CrashOfferSheet(),
        ),
      ),
    );
    await viewModel.dismiss();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
