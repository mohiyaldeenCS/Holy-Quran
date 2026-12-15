/// The URIs a Dart source imports or exports, as the project's own `lib/...`
/// paths for what lies inside this package and as written for the rest.
List<String> importsOf(String path, String source) => [
  for (final directive in _directive.allMatches(source))
    for (final uri in _quoted.allMatches(directive[1]!))
      _normalise(path, uri[1]!),
];

final _directive = RegExp(r'^\s*(?:import|export)\s+([^;]+);', multiLine: true);
final _quoted = RegExp('''['"]([^'"]+)['"]''');
const _package = 'package:holyquran/';

String _normalise(String fromPath, String uri) {
  if (uri.startsWith(_package)) return 'lib/${uri.substring(_package.length)}';
  if (uri.contains(':')) return uri;
  return Uri(path: '/$fromPath').resolve(uri).path.substring(1);
}
