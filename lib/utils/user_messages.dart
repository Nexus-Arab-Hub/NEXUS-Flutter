import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../services/chat_service.dart' show ChatServiceException;
import '../services/user_service.dart' show UserServiceException;
import '../services/workspace_service.dart' show WorkspaceServiceException;
import '../l10n/l10n.dart';

/// User-facing text for a failed request with HTTP [status]. The server's
/// own wording ([raw], e.g. "workspace not found" or an rpc error) is never
/// shown as is: only validation messages (400 / 422) carry information the
/// user can act on, and those are tidied into a sentence.
String friendlyHttpError(int status, String raw, [AppLocalizations? l10n]) {
  final l = l10n ?? currentL10n();
  if (status == 401) return l.errorSessionExpired;
  if (status == 403) return l.errorNoPermission;
  if (status == 404) return l.errorNotFound;
  if (status == 409) return l.errorConflict;
  if (status == 413) return l.errorFileTooLarge;
  if (status == 408 || status == 429) return l.errorTryAgainLater;
  if (status >= 500) return l.errorServer;
  if ((status == 400 || status == 422) && _isReadable(raw)) {
    return sentenceCase(raw);
  }
  return l.somethingWentWrongTryAgain;
}

/// No connection, DNS failure or timeout.
String friendlyNetworkError([AppLocalizations? l10n]) =>
    (l10n ?? currentL10n()).errorNetwork;

/// "title is required" -> "Title is required."
String sentenceCase(String text) {
  final t = text.trim();
  if (t.isEmpty) return t;
  final first = t[0].toUpperCase() + t.substring(1);
  return RegExp(r'[.!?]$').hasMatch(first) ? first : '$first.';
}

bool _isReadable(String raw) {
  final t = raw.trim().toLowerCase();
  if (t.isEmpty || t.length > 160) return false;
  // Internal plumbing is never helpful to a user.
  const internal = ['rpc error', 'grpc', 'desc =', 'code =', 'sql', 'panic',
      'exception', 'request failed', 'internal', 'stack', 'nil pointer'];
  return !internal.any(t.contains);
}

/// What to show the user for any caught [error]: service errors carry a
/// message written for users; network failures get the connection
/// message; anything else (a parse error, "Instance of ..." text) gets
/// [fallback] instead of its raw `toString()`.
String userMessageFor(Object error, {String? fallback, AppLocalizations? l10n}) {
  final l = l10n ?? currentL10n();
  if (error is WorkspaceServiceException) return error.message;
  // Messages written in the app for users (never server text).
  if (error is UserServiceException) return error.message;
  if (error is ChatServiceException) {
    final status = error.statusCode;
    return status != null && status >= 400
        ? friendlyHttpError(status, error.message, l)
        : error.message;
  }
  if (error is SocketException ||
      error is TimeoutException ||
      error is http.ClientException) {
    return l.errorNetwork;
  }
  return fallback ?? l.somethingWentWrongTryAgain;
}
