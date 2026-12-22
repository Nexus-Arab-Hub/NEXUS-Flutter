import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import 'classroom_theme.dart';
import 'nexus_ui/nexus_ui.dart';
import 'workspace_cover_image.dart';
import '../l10n/l10n.dart';
import '../utils/date_formatting.dart';
import '../utils/text_direction.dart';

class DetailedWorkspaceCard extends StatelessWidget {
  final WorkspaceModel workspace;
  final VoidCallback? onTap;

  /// Search-result style: subtitle shows "instructor · department".
  final bool compact;

  /// Grid card for the Workspaces page (cover banner, description,
  /// latest announcement, members, Open). The row style stays for search.
  final bool classCard;

  /// Latest announcement shown on a class card (optional).
  final String? latestTitle;
  final DateTime? latestTime;

  /// Height of a class card at the default text size (the grid uses
  /// [classCardHeightFor] as the item extent). Compact, so four or five fit
  /// on a phone screen.
  static const double classCardHeight = 120;

  /// [classCardHeight] grown with the phone's text size, so the three
  /// lines are never cut off when the user picks larger text.
  static double classCardHeightFor(TextScaler scaler) {
    final title = math.max(28.0, scaler.scale(15) * 1.47);
    final about = scaler.scale(14) * 1.5;
    final meta = math.max(16.0, scaler.scale(13) * 1.4);
    // Padding, gaps between the lines, and breathing room.
    final height = 32 + title + 2 + about + 4 + meta + 10;
    return math.max(classCardHeight, height);
  }

  const DetailedWorkspaceCard({
    super.key,
    required this.workspace,
    this.onTap,
    this.compact = false,
    this.classCard = false,
    this.latestTitle,
    this.latestTime,
  });

  /// Class-card layout for the Workspaces list (round 7): the workspace's
  /// cover or monogram on its muted tint, the name with its role, one line
  /// about the class (description, or department and instructor) and one
  /// meta line (members, latest announcement). The whole card opens it.
  Widget _buildClassCard(BuildContext context) {
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final archived = workspace.status == TaskStatus.archived;
    final subline = [
      workspace.department.trim(),
      workspace.instructor.name.trim(),
    ].where((s) => s.isNotEmpty).join(' · ');
    final description = workspace.description.trim();
    final about = description.isNotEmpty ? description : subline;
    final latest = latestTitle?.trim() ?? '';
    final latestMeta = [
      if (latest.isNotEmpty) l10n.latestPrefix(latest),
      if (latestTime != null) formatActivityTime(latestTime!.toLocal(), l10n),
    ].join(' · ');
    final members = workspace.studentsCount > 0
        ? l10n.membersTotal(workspace.studentsCount)
        : '';

    return Semantics(
      container: true,
      button: true,
      label: l10n.openWorkspaceNamed(workspace.title),
      child: GlassSurface(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('workspace-card-${workspace.id}'),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 8, 16),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NexusRadius.lg),
                    child: SizedBox.square(
                      dimension: 52,
                      child: WorkspaceCoverImage(
                        workspace: workspace,
                        fallback: ClassroomTile(
                          workspace: workspace,
                          size: 52,
                          radius: 16,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: ContentText(
                                workspace.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NexusText.titleS(p),
                              ),
                            ),
                            if (workspace.myRole.isStaff) ...[
                              const SizedBox(width: 8),
                              NexusToneChip(
                                label: l10n.teachingRole,
                                tone: NexusTone.maroon,
                                small: true,
                              ),
                            ],
                            if (archived) ...[
                              const SizedBox(width: 6),
                              NexusToneChip(
                                label: l10n.archived,
                                tone: NexusTone.neutral,
                                small: true,
                              ),
                            ],
                          ],
                        ),
                        if (about.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            about,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NexusText.bodyM(p),
                          ),
                        ],
                        const SizedBox(height: 4),
                        _metaLine(p, members, latestMeta),
                      ],
                    ),
                  ),
                  // Mirrors itself in right-to-left (matchTextDirection).
                  Icon(Icons.chevron_right_rounded, color: p.ink3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "5 members · 📣 Latest: Next lab quiz · Nov 22" on one line.
  Widget _metaLine(NexusPalette p, String members, String latestMeta) {
    final style = NexusText.labelM(p);
    return Row(
      children: [
        if (members.isNotEmpty) ...[
          Icon(Icons.group_outlined, size: 16, color: p.ink3),
          const SizedBox(width: 4),
          Text(members, maxLines: 1, style: style),
        ],
        if (members.isNotEmpty && latestMeta.isNotEmpty)
          Text('  ·  ', style: style),
        if (latestMeta.isNotEmpty) ...[
          Icon(Icons.campaign_outlined, size: 16, color: p.ink3),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              latestMeta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (classCard) return _buildClassCard(context);
    final p = NexusScope.of(context);
    final accent = classroomThemeFor(workspace).main;
    final members = workspace.studentsCount;
    final department = workspace.department.trim();
    final badge = workspace.badge.text.trim();
    final instructor = workspace.instructor.name.trim();
    final archived = workspace.status == TaskStatus.archived;

    final subtitle = compact
        ? [instructor, department].where((s) => s.isNotEmpty).join(' · ')
        : department;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PressScale(
        enabled: onTap != null,
        pressedScale: .97,
        child: GlassSurface(
          backdropEnabled: false,
          shadow: false,
          padding: EdgeInsets.zero,
          interactive: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(NexusRadius.lg),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    _buildTile(),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ContentText(
                            workspace.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: NexusText.titleS(p),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.labelM(p),
                            ),
                          ],
                          if (!compact) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (badge.isNotEmpty)
                                  NexusChip(label: badge, accent: accent),
                                if (archived)
                                  NexusChip(
                                    label: context.l10n.archived,
                                    accent: NexusScope.of(context).ink2,
                                  ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.person_outline_rounded,
                                      size: 14,
                                      color: p.ink3,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      context.l10n.membersCount(members),
                                      style: NexusText.cap(p),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, color: p.ink3, size: 22),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Initials on the accent colour; the workspace's own cover image is used
  /// instead when it has one.
  Widget _buildTile() {
    final size = compact ? 48.0 : 52.0;
    const radius = 16.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: WorkspaceCoverImage(
          workspace: workspace,
          fallback: ClassroomTile(
            workspace: workspace,
            size: size,
            radius: radius,
          ),
        ),
      ),
    );
  }
}

class WorkspaceAccent {
  final IconData icon;

  const WorkspaceAccent({required this.icon});
}

// Subject icon per workspace (the colours now come from workspaceTintFor).
const _accentPalette = [
  // Architecture / Design / Studio
  WorkspaceAccent(
    icon: Icons.architecture_rounded,
  ),
  // Chemistry / Laboratory
  WorkspaceAccent(
    icon: Icons.science_rounded,
  ),
  // Brand Maroon / Literature / Humanities
  WorkspaceAccent(
    icon: Icons.menu_book_rounded,
  ),
  // Biology / Medicine / Life Sciences
  WorkspaceAccent(
    icon: Icons.biotech_rounded,
  ),
  // Mathematics / Statistics
  WorkspaceAccent(
    icon: Icons.calculate_rounded,
  ),
  // Business / Finance / Economics
  WorkspaceAccent(
    icon: Icons.trending_up_rounded,
  ),
  // Languages / Linguistics
  WorkspaceAccent(
    icon: Icons.translate_rounded,
  ),
  // History / Law / Social Sciences
  WorkspaceAccent(
    icon: Icons.account_balance_rounded,
  ),
  // Computer Science / AI / Programming
  WorkspaceAccent(
    icon: Icons.code_rounded,
  ),
  // Engineering / Robotics / Electronics
  WorkspaceAccent(
    icon: Icons.precision_manufacturing_rounded,
  ),
  // Cybersecurity / Networks
  WorkspaceAccent(
    icon: Icons.security_rounded,
  ),
];

const _computerScienceAccent = WorkspaceAccent(
  icon: Icons.code_rounded,
);

const _cybersecurityAccent = WorkspaceAccent(
  icon: Icons.security_rounded,
);

const _physicsAccent = WorkspaceAccent(
  icon: Icons.bolt_rounded,
);

const _artAccent = WorkspaceAccent(
  icon: Icons.palette_rounded,
);

const _musicAccent = WorkspaceAccent(
  icon: Icons.music_note_rounded,
);

const _engineeringAccent = WorkspaceAccent(
  icon: Icons.precision_manufacturing_rounded,
);

const _aiAccent = WorkspaceAccent(
  icon: Icons.psychology_rounded,
);

const _dataScienceAccent = WorkspaceAccent(
  icon: Icons.analytics_rounded,
);

WorkspaceAccent workspaceAccentFor(WorkspaceModel workspace) {
  final haystack =
      '${workspace.title} ${workspace.department} ${workspace.badge.text}'
          .toLowerCase();

  // Artificial Intelligence & Data Science
  if (_matches(haystack, const [
    'ai',
    'intelligence',
    'machine learning',
    'deep learning',
    'neural',
    'nlp',
    'vision',
  ])) {
    return _aiAccent;
  }

  if (_matches(haystack, const [
    'data science',
    'big data',
    'data mining',
    'analytics',
    'database',
    'sql',
  ])) {
    return _dataScienceAccent;
  }

  // Cybersecurity & Networking
  if (_matches(haystack, const [
    'cyber',
    'security',
    'cryptograph',
    'network',
    'hack',
    'cisco',
    'protocol',
  ])) {
    return _cybersecurityAccent;
  }

  // Computer Science & Programming
  if (_matches(haystack, const [
    'cs',
    'computer',
    'code',
    'program',
    'software',
    'data structur',
    'algorithm',
    'flutter',
    'android',
    'ios',
    'mobile',
    'web',
    'frontend',
    'backend',
    'java',
    'python',
    'c++',
    'cloud',
    'dev',
  ])) {
    return _computerScienceAccent;
  }

  // Engineering & Robotics
  if (_matches(haystack, const [
    'engineer',
    'robot',
    'circuit',
    'hardware',
    'electronic',
    'mechatron',
    'cad',
    'mechanical',
    'civil',
  ])) {
    return _engineeringAccent;
  }

  // Architecture & Design
  if (_matches(haystack, const [
    'architect',
    'design studio',
    'draft',
    'urban',
    'interior',
  ])) {
    return _accentPalette[0];
  }

  // Chemistry & Lab
  if (_matches(haystack, const [
    'chem',
    'organic',
    'lab',
    'molecule',
    'polymer',
    'biochem',
  ])) {
    return _accentPalette[1];
  }

  // Literature & Writing
  if (_matches(haystack, const [
    'lit',
    'english',
    'reading',
    'writing',
    'poetry',
    'essay',
  ])) {
    return _accentPalette[2];
  }

  // Biology & Medicine
  if (_matches(haystack, const [
    'bio',
    'anatomy',
    'med',
    'genetic',
    'health',
    'clinic',
    'pharm',
    'physio',
    'doctor',
    'hospital',
  ])) {
    return _accentPalette[3];
  }

  // Mathematics & Statistics
  if (_matches(haystack, const [
    'math',
    'calculus',
    'algebra',
    'statistic',
    'geometry',
    'discrete',
    'linear',
    'matrix',
  ])) {
    return _accentPalette[4];
  }

  // Business & Economics
  if (_matches(haystack, const [
    'business',
    'econ',
    'finance',
    'market',
    'account',
    'commerce',
    'management',
    'startup',
  ])) {
    return _accentPalette[5];
  }

  // Languages & Linguistics
  if (_matches(haystack, const [
    'language',
    'linguistic',
    'french',
    'spanish',
    'arabic',
    'german',
    'translation',
  ])) {
    return _accentPalette[6];
  }

  // History & Social Sciences & Law
  if (_matches(haystack, const [
    'history',
    'social',
    'politic',
    'geography',
    'philosoph',
    'law',
    'legal',
    'justice',
    'ethics',
  ])) {
    return _accentPalette[7];
  }

  // Physics
  if (_matches(haystack, const [
    'physics',
    'mechanic',
    'thermo',
    'quantum',
    'optics',
    'astro',
  ])) {
    return _physicsAccent;
  }

  // Art & Design
  if (_matches(haystack, const [
    'art',
    'sculpture',
    'photograph',
    'drawing',
    'graphic',
  ])) {
    return _artAccent;
  }

  // Music & Audio
  if (_matches(haystack, const [
    'music',
    'band',
    'orchestra',
    'sound',
    'audio',
  ])) {
    return _musicAccent;
  }

  final index = workspace.id.hashCode.abs() % _accentPalette.length;
  return _accentPalette[index];
}

bool _matches(String haystack, List<String> needles) {
  for (final needle in needles) {
    if (haystack.contains(needle)) {
      return true;
    }
  }
  return false;
}
