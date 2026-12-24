import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../services/auth_service.dart' show AuthServiceException;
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

/// What to show for a failed sign-in, code, delete or restore request.
/// Known server texts get their own sentence; anything else is worded from
/// the HTTP status. The server's raw text is never shown.
String authErrorMessage(AuthServiceException error, [AppLocalizations? l10n]) {
  final l = l10n ?? currentL10n();
  if (error.isConnectionError) return l.errorNetwork;
  final text = error.message.toLowerCase();
  if (text.contains('max attempts')) return l.tooManyIncorrectAttemptsRequestA;
  if (text.contains('resend cooldown')) {
    return l.pleaseWaitALittleBeforeRequesting;
  }
  if (text.contains('otp expired')) return l.thisCodeHasExpiredRequestA;
  if (text.contains('otp transaction not found') ||
      text.contains('invalid otp')) {
    return l.errorWrongCode;
  }
  if (text.contains('soft deleted')) return l.errorAccountDeleted;
  if (text.contains('user not found')) return l.errorAccountNotFound;
  if (text.contains('invalid email') || text.contains('invalid phone')) {
    return l.errorInvalidEmailOrPhone;
  }
  final status = error.statusCode;
  if (status == 429) return l.tooManyAttemptsPleaseWaitA;
  if (status != null && status >= 500) return l.otpServerError;
  if (status == 401 || text.contains('please login again')) {
    return l.errorSessionExpired;
  }
  return l.somethingWentWrongTryAgain;
}

/// What to show when the server refuses a profile or privacy request. Its
/// known refusals ([raw]) get their own sentence. The lengths are left out:
/// the server counts bytes, so its numbers do not match what the user typed.
String profileErrorMessage(int status, String raw, [AppLocalizations? l10n]) {
  final l = l10n ?? currentL10n();
  final text = raw.toLowerCase();
  // The username is the only unique thing a profile edit can change.
  if (text.contains('user already exists')) return l.errorUsernameTaken;
  if (text.contains('username can only contain')) {
    return l.errorUsernameCharacters;
  }
  if (text.contains('username cannot exceed')) return l.errorUsernameTooLong;
  if (text.contains('display name cannot exceed')) {
    return l.errorDisplayNameTooLong;
  }
  if (text.contains('bio cannot exceed')) return l.errorBioTooLong;
  if (text.contains('birth date')) return l.errorBirthDateFuture;
  if (text.contains('invalid email') || text.contains('invalid phone number')) {
    return l.errorInvalidEmailOrPhone;
  }
  // Any other refusal is about something the user cannot see or fix (an id,
  // a page number): its English text would not help.
  if (status == 400 || status == 422) return l.somethingWentWrongTryAgain;
  return friendlyHttpError(status, raw, l);
}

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
  if (error is AuthServiceException) return authErrorMessage(error, l);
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
