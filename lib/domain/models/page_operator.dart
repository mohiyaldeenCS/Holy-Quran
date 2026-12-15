/// The operators of an `hqpath` 1 drawing (docs/CONTENT_PACKS.md, "Operator
/// codes"): the PDF operators sorted bytewise, then the encoding's own `BX`,
/// `EX`, `DI`, `LY` and `REF`. [code] is the index, the byte a record stores.
enum PageOperator {
  b('B'),
  bStar('B*'),
  bdc('BDC'),
  bmc('BMC'),
  csUpper('CS'),
  doOp('Do'),
  emc('EMC'),
  fUpper('F'),
  gUpper('G'),
  jUpper('J'),
  kUpper('K'),
  mUpper('M'),
  qUpper('Q'),
  rgUpper('RG'),
  sUpper('S'),
  scUpper('SC'),
  scnUpper('SCN'),
  tl('TL'),
  wUpper('W'),
  wStar('W*'),
  bLower('b'),
  bStarLower('b*'),
  c('c'),
  cm('cm'),
  cs('cs'),
  d('d'),
  f('f'),
  fStar('f*'),
  g('g'),
  gs('gs'),
  h('h'),
  i('i'),
  j('j'),
  k('k'),
  l('l'),
  m('m'),
  n('n'),
  q('q'),
  re('re'),
  rg('rg'),
  ri('ri'),
  s('s'),
  sc('sc'),
  scn('scn'),
  v('v'),
  wLower('w'),
  y('y'),
  bx('BX'),
  ex('EX'),
  di('DI'),
  ly('LY'),
  ref('REF');

  const PageOperator(this.token);

  /// How the operator is written in the canonical dump.
  final String token;

  int get code => index;

  /// Null for a code outside the table.
  static PageOperator? byCode(int code) =>
      code >= 0 && code < values.length ? values[code] : null;

  /// The operators `hqpath` 1 allows; every other code is refused.
  static const allowed = {
    bdc,
    emc,
    q,
    qUpper,
    cm,
    gs,
    cs,
    scn,
    k,
    g,
    tl,
    m,
    l,
    c,
    v,
    y,
    h,
    re,
    f,
    fStar,
    wUpper,
    n,
    bx,
    ex,
    di,
    ly,
    ref,
  };
}
