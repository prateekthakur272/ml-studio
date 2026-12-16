import 'dart:io';

import 'package:ml_studio_ipc/ml_studio_ipc.dart';
import 'package:path/path.dart' as p;

/// The built binder, which finds the runtime beside it.
WorkerConfig systemRuntime() =>
    WorkerConfig.discover(searchFrom: [Directory.current.path])!;

/// The runtime's own test data: these tests check the product as a whole.
String fixture(String relative) => p.join(
  // binder/build/mlstudio-binder sits two folders below the repository root.
  p.dirname(p.dirname(p.dirname(systemRuntime().binder))),
  'runtime',
  'fixtures',
  relative,
);
