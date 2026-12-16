import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The kinds of chat media that can be fetched without a tap. Voice notes
/// are not one: like on WhatsApp they always download, so they play at once.
enum AutoDownloadMedia { photos, audio, videos, documents }

/// The connection the phone is on, as far as auto-download cares.
enum ChatNetwork { wifi, mobile, none }

/// Which media download on their own, for each kind of connection.
@immutable
class AutoDownloadSettings {
  const AutoDownloadSettings({required this.wifi, required this.mobile});

  /// Wi-Fi: everything. Mobile data: photos only (WhatsApp's defaults).
  static const AutoDownloadSettings defaults = AutoDownloadSettings(
    wifi: {
      AutoDownloadMedia.photos,
      AutoDownloadMedia.audio,
      AutoDownloadMedia.videos,
      AutoDownloadMedia.documents,
    },
    mobile: {AutoDownloadMedia.photos},
  );

  final Set<AutoDownloadMedia> wifi;
  final Set<AutoDownloadMedia> mobile;

  bool allows(AutoDownloadMedia media, ChatNetwork network) =>
      switch (network) {
        ChatNetwork.wifi => wifi.contains(media),
        ChatNetwork.mobile => mobile.contains(media),
        ChatNetwork.none => false,
      };

  Set<AutoDownloadMedia> on(ChatNetwork network) => switch (network) {
    ChatNetwork.wifi => wifi,
    ChatNetwork.mobile => mobile,
    ChatNetwork.none => const {},
  };

  AutoDownloadSettings toggled(
    ChatNetwork network,
    AutoDownloadMedia media,
    bool enabled,
  ) {
    Set<AutoDownloadMedia> edit(Set<AutoDownloadMedia> set) =>
        enabled ? {...set, media} : ({...set}..remove(media));
    return switch (network) {
      ChatNetwork.wifi => AutoDownloadSettings(
        wifi: edit(wifi),
        mobile: mobile,
      ),
      ChatNetwork.mobile => AutoDownloadSettings(
        wifi: wifi,
        mobile: edit(mobile),
      ),
      ChatNetwork.none => this,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is AutoDownloadSettings &&
      setEquals(other.wifi, wifi) &&
      setEquals(other.mobile, mobile);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(wifi),
    Object.hashAllUnordered(mobile),
  );
}

/// Maps a connectivity_plus answer to the network auto-download goes by.
/// Wi-Fi or a cable counts as Wi-Fi even when mobile data is also on;
/// a VPN alone or "other" says nothing about cost, so it counts as mobile.
ChatNetwork chatNetworkFrom(List<ConnectivityResult> results) {
  if (results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet)) {
    return ChatNetwork.wifi;
  }
  if (results.isEmpty || results.every((r) => r == ConnectivityResult.none)) {
    return ChatNetwork.none;
  }
  return ChatNetwork.mobile;
}

/// This phone's auto-download choices (per device, like WhatsApp) and the
/// connection it is on now. Chat screens read [allows]; the settings
/// screen writes through [update].
class MediaAutoDownload {
  MediaAutoDownload._();

  static const String _wifiKey = 'media_auto_download_wifi_v1';
  static const String _mobileKey = 'media_auto_download_mobile_v1';

  static final ValueNotifier<AutoDownloadSettings> settings = ValueNotifier(
    AutoDownloadSettings.defaults,
  );

  /// Starts as mobile until the first check answers, so nothing large
  /// is fetched on an unknown (possibly paid) connection.
  static final ValueNotifier<ChatNetwork> network = ValueNotifier(
    ChatNetwork.mobile,
  );

  static bool _started = false;
  static StreamSubscription<List<ConnectivityResult>>? _subscription;

  /// Loads the saved choices and starts following the connection. Safe to
  /// call more than once.
  static Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      settings.value = await _load();
    } catch (e) {
      debugPrint('AUTO_DOWNLOAD: could not read settings: $e');
    }
    try {
      final connectivity = Connectivity();
      network.value = chatNetworkFrom(await connectivity.checkConnectivity());
      _subscription = connectivity.onConnectivityChanged.listen(
        (results) => network.value = chatNetworkFrom(results),
      );
    } catch (e) {
      debugPrint('AUTO_DOWNLOAD: no connectivity info: $e');
    }
  }

  static bool allows(AutoDownloadMedia media) =>
      settings.value.allows(media, network.value);

  static Future<void> update(AutoDownloadSettings next) async {
    settings.value = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_wifiKey, _names(next.wifi));
    await prefs.setStringList(_mobileKey, _names(next.mobile));
  }

  static Future<AutoDownloadSettings> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final wifi = prefs.getStringList(_wifiKey);
    final mobile = prefs.getStringList(_mobileKey);
    const d = AutoDownloadSettings.defaults;
    return AutoDownloadSettings(
      wifi: wifi == null ? d.wifi : _parse(wifi),
      mobile: mobile == null ? d.mobile : _parse(mobile),
    );
  }

  static List<String> _names(Set<AutoDownloadMedia> set) => [
    for (final m in AutoDownloadMedia.values)
      if (set.contains(m)) m.name,
  ];

  static Set<AutoDownloadMedia> _parse(List<String> names) => {
    for (final m in AutoDownloadMedia.values)
      if (names.contains(m.name)) m,
  };

  /// Back to a fresh start, for tests.
  @visibleForTesting
  static Future<void> resetForTest() async {
    await _subscription?.cancel();
    _subscription = null;
    _started = false;
    settings.value = AutoDownloadSettings.defaults;
    network.value = ChatNetwork.mobile;
  }

  /// Loads the saved choices without touching the connection, for tests.
  @visibleForTesting
  static Future<void> loadForTest() async => settings.value = await _load();
}
