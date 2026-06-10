import 'package:flutter/foundation.dart';
import 'package:flutter_vodozemac/flutter_vodozemac.dart' as vod;
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Build a matrix SDK client backed by sqlite, with vodozemac for E2EE.
/// One sqlite file per Matrix user id keeps multi-account/relogin clean.
Future<Client> buildMatrixClient({required String dbScope}) async {
  await vod.init();

  sqfliteFfiInit();
  final dir = await getApplicationSupportDirectory();
  final dbPath = p.join(dir.path, 'safechat_$dbScope.sqlite');
  final database = await databaseFactoryFfi.openDatabase(dbPath);

  return Client(
    'SafeChat',
    database: await MatrixSdkDatabase.init('safechat', database: database),
    nativeImplementations: NativeImplementationsIsolate(
      compute,
      vodozemacInit: () => vod.init(),
    ),
  );
}
