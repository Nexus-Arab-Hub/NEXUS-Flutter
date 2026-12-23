import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';

import '../l10n/l10n.dart';

/// How a file is handed to the phone; tests replace it.
@visibleForTesting
Future<OpenResult> Function(String path) fileOpener = OpenFilex.open;

/// Opens the file at [path] in another app. Null when it opened, otherwise
/// why not, in the user's language: the phone reports a missing app as a
/// result, not as an error, so without this a tap would do nothing.
Future<String?> openFileOrExplain(String path) async {
  final l10n = currentL10n();
  try {
    final result = await fileOpener(path);
    return switch (result.type) {
      ResultType.done => null,
      ResultType.noAppToOpen => l10n.noAppToOpenFile,
      _ => l10n.couldNotOpenTheFile,
    };
  } catch (_) {
    return l10n.couldNotOpenTheFile;
  }
}
