// The host side for the targets that run longer than the 20 minutes
// `integrationDriver` waits by default (NF-09's hour of playback).

import 'package:integration_test/integration_test_driver.dart';

import 'perf_collect.dart';

const _longest = Duration(minutes: 130);

Future<void> main() => runPerfDriver(
  ({responseDataCallback, writeResponseOnFailure = false}) => integrationDriver(
    timeout: _longest,
    responseDataCallback: responseDataCallback,
    writeResponseOnFailure: writeResponseOnFailure,
  ),
);
