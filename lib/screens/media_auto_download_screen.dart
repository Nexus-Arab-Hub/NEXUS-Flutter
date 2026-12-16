import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/media_auto_download.dart';
import '../widgets/nexus_ui/nexus_ui.dart';

/// Which chat media download without a tap, on Wi-Fi and on mobile data.
/// Saved on this phone at once; open chats follow the change right away.
class MediaAutoDownloadScreen extends StatelessWidget {
  const MediaAutoDownloadScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: NexusBackdrop(
        child: SafeArea(
          child: Builder(
            builder: (context) {
              final p = NexusScope.of(context);
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                    child: Row(
                      children: [
                        NexusBackButton(
                          onPressed: () => Navigator.pop(context),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            context.l10n.mediaAutoDownload,
                            style: NexusText.title(p),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ValueListenableBuilder<AutoDownloadSettings>(
                      valueListenable: MediaAutoDownload.settings,
                      builder: (context, settings, _) => ListView(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                        children: [
                          _section(
                            context,
                            settings,
                            ChatNetwork.mobile,
                            Icons.signal_cellular_alt_rounded,
                            context.l10n.whenUsingMobileData,
                          ),
                          const SizedBox(height: 22),
                          _section(
                            context,
                            settings,
                            ChatNetwork.wifi,
                            Icons.wifi_rounded,
                            context.l10n.whenOnWifi,
                          ),
                          const SizedBox(height: 18),
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 4),
                            child: Text(
                              context.l10n.voiceMessagesAlwaysDownload,
                              style: NexusText.cap(p),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _section(
    BuildContext context,
    AutoDownloadSettings settings,
    ChatNetwork network,
    IconData icon,
    String title,
  ) {
    final p = NexusScope.of(context);
    final on = settings.on(network);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 2, bottom: 10),
          child: Row(
            children: [
              Icon(icon, size: 16, color: p.ink2),
              const SizedBox(width: 6),
              Expanded(
                child: Text(title.toUpperCase(), style: NexusText.over(p)),
              ),
            ],
          ),
        ),
        for (final media in AutoDownloadMedia.values) ...[
          NexusActionRow(
            key: ValueKey('auto-download-${network.name}-${media.name}'),
            icon: mediaIcon(media),
            title: mediaLabel(context.l10n, media),
            trailing: NexusSwitch(
              value: on.contains(media),
              semanticLabel: '${mediaLabel(context.l10n, media)} · $title',
              onChanged: (v) =>
                  MediaAutoDownload.update(settings.toggled(network, media, v)),
            ),
            onTap: () => MediaAutoDownload.update(
              settings.toggled(network, media, !on.contains(media)),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  static IconData mediaIcon(AutoDownloadMedia media) => switch (media) {
    AutoDownloadMedia.photos => Icons.image_outlined,
    AutoDownloadMedia.audio => Icons.headphones_outlined,
    AutoDownloadMedia.videos => Icons.videocam_outlined,
    AutoDownloadMedia.documents => Icons.description_outlined,
  };

  static String mediaLabel(AppLocalizations l10n, AutoDownloadMedia media) =>
      switch (media) {
        AutoDownloadMedia.photos => l10n.autoDownloadPhotos,
        AutoDownloadMedia.audio => l10n.autoDownloadAudio,
        AutoDownloadMedia.videos => l10n.autoDownloadVideos,
        AutoDownloadMedia.documents => l10n.autoDownloadDocuments,
      };
}
