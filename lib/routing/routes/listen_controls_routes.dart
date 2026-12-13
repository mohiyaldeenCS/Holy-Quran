import 'package:flutter/widgets.dart';

import 'package:holyquran/data/repositories/chosen_recitation_repository.dart';
import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/routing/routes.dart';
import 'package:holyquran/routing/routes/feature_routes.dart';
import 'package:holyquran/routing/routes/sheet_needs.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/play_options_view_model.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/queue_sheet_view_model.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/range_sheet_view_model.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/repeat_sheet_view_model.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/silence_sheet_view_model.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/sleep_sheet_view_model.dart';
import 'package:holyquran/ui/features/listen/view_models/controls/stop_after_sheet_view_model.dart';
import 'package:holyquran/ui/features/listen/views/controls/play_options_sheet.dart';
import 'package:holyquran/ui/features/listen/views/controls/queue_sheet.dart';
import 'package:holyquran/ui/features/listen/views/controls/range_sheet.dart';
import 'package:holyquran/ui/features/listen/views/controls/repeat_sheet.dart';
import 'package:holyquran/ui/features/listen/views/controls/silence_sheet.dart';
import 'package:holyquran/ui/features/listen/views/controls/sleep_sheet.dart';
import 'package:provider/provider.dart';

/// The player's control sheets (M1.9). Stop after (`AU-08`) is a section
/// of the sleep-timer sheet (`AU-07`), not a sheet of its own.
final listenControlsRoutes = FeatureRoutes(
  sheets: [
    SheetRoute(
      path: RoutePaths.rangeSheet,
      owner: _player,
      builder: (context, state) => SheetNeeds(
        available: _hasPlayer,
        child: _Scoped(
          create: (context) => RangeSheetViewModel(
            player: context.read(),
            builder: context.read(),
            index: context.read(),
          ),
          builder: (viewModel) => RangeSheet(viewModel: viewModel),
        ),
      ),
    ),
    SheetRoute(
      path: RoutePaths.playOptionsSheet,
      owner: (state) => Routes.mushafRead(Routes.addressOf(state)!),
      builder: (context, state) => SheetNeeds(
        available: _hasPlayer,
        child: _Scoped(
          create: (context) => PlayOptionsViewModel(
            address: Routes.addressOf(state)!,
            player: context.read(),
            builder: context.read(),
            index: context.read(),
            chosen: context.read<ChosenRecitationRepository?>(),
          ),
          builder: (viewModel) => PlayOptionsSheet(viewModel: viewModel),
        ),
      ),
    ),
    SheetRoute(
      path: RoutePaths.repeatSheet,
      owner: _player,
      builder: (context, state) => SheetNeeds(
        available: _hasPlayer,
        child: _Scoped(
          create: (context) => RepeatSheetViewModel(
            player: context.read(),
            builder: context.read(),
          ),
          builder: (viewModel) => RepeatSheet(viewModel: viewModel),
        ),
      ),
    ),
    SheetRoute(
      path: RoutePaths.silenceSheet,
      owner: _player,
      builder: (context, state) => SheetNeeds(
        available: _hasPlayer,
        child: _Scoped(
          create: (context) => SilenceSheetViewModel(
            player: context.read(),
            builder: context.read(),
          ),
          builder: (viewModel) => SilenceSheet(viewModel: viewModel),
        ),
      ),
    ),
    SheetRoute(
      path: RoutePaths.sleepSheet,
      owner: _player,
      builder: (context, state) => SheetNeeds(
        available: _hasPlayer,
        child: _Scoped(
          create: (context) => SleepSheetViewModel(player: context.read()),
          builder: (sleep) => _Scoped(
            create: (context) =>
                StopAfterSheetViewModel(player: context.read()),
            builder: (stopAfter) =>
                SleepSheet(sleep: sleep, stopAfter: stopAfter),
          ),
        ),
      ),
    ),
    SheetRoute(
      path: RoutePaths.queueSheet,
      owner: _player,
      builder: (context, state) => SheetNeeds(
        available: _hasPlayer,
        child: _Scoped(
          create: (context) => QueueSheetViewModel(
            player: context.read(),
            index: context.read(),
          ),
          builder: (viewModel) => QueueSheet(viewModel: viewModel),
        ),
      ),
    ),
  ],
);

String _player(Object _) => Routes.listen;

bool _hasPlayer(BuildContext context) =>
    context.read<PlayerRepository?>() != null &&
    context.read<PlaybackPlanBuilder?>() != null &&
    context.read<QuranIndexRepository?>() != null;

/// Creates a sheet's view model once, so that the route rebuilding its page
/// keeps what the user has set, and disposes of it with the sheet.
class _Scoped<T extends ChangeNotifier> extends StatefulWidget {
  const _Scoped({required this.create, required this.builder, super.key});

  final T Function(BuildContext context) create;
  final Widget Function(T viewModel) builder;

  @override
  State<_Scoped<T>> createState() => _ScopedState<T>();
}

class _ScopedState<T extends ChangeNotifier> extends State<_Scoped<T>> {
  late final T _viewModel = widget.create(context);

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_viewModel);
}
