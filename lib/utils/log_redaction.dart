/// Masks personal and secret data before text goes to the device log.
///
/// Response bodies and WebSocket frames used to be logged as is: e-mail
/// addresses, message text, presigned storage URLs and, in profile builds,
/// every outgoing chat frame. What stays is what diagnosing needs: the
/// shape of the data, ids, statuses and lengths.
String redactForLog(String input) {
  var s = input;
  // JSON Web Tokens and bearer credentials.
  s = s.replaceAll(
    RegExp(r'eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+'),
    '[jwt]',
  );
  s = s.replaceAllMapped(
    RegExp(r'(Bearer\s+)[A-Za-z0-9._\-]+'),
    (m) => '${m[1]}[redacted]',
  );
  // Secret fields in JSON.
  s = s.replaceAllMapped(
    RegExp(
      r'"(access_token|refresh_token|accessToken|refreshToken|token|'
      r'otp|code|password|fcm_token|device_token)"\s*:\s*"[^"]*"',
    ),
    (m) => '"${m[1]}":"[redacted]"',
  );
  // Presigned URLs: keep the path, drop the signature query.
  s = s.replaceAllMapped(
    RegExp(r'(https?://[^\s"?]+)\?[^\s"]*X-Amz-[^\s"]*'),
    (m) => '${m[1]}?[signed]',
  );
  // What people wrote: messages, captions, bios, announcement bodies.
  s = s.replaceAllMapped(
    RegExp(r'"(text|content|body|caption|bio|description)"\s*:\s*"((?:[^"\\]|\\.)*)"'),
    (m) => '"${m[1]}":"[${m[2]!.length} chars]"',
  );
  // E-mail addresses: first letter and domain only.
  s = s.replaceAllMapped(
    RegExp(r'\b([A-Za-z0-9])[A-Za-z0-9._%+\-]*@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})\b'),
    (m) => '${m[1]}***@${m[2]}',
  );
  return s;
}
