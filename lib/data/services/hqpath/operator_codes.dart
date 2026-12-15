import '../../../domain/models/page_operator.dart';

/// The operators a table entry may hold, with the coordinate pairs each
/// takes: `l c v y h` (docs/CONTENT_PACKS.md, "Shared subpaths").
final Map<int, int> tablePairs = {
  PageOperator.l.code: 1,
  PageOperator.c.code: 3,
  PageOperator.v.code: 2,
  PageOperator.y.code: 2,
  PageOperator.h.code: 0,
};
