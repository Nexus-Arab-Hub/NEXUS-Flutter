import 'package:flutter/material.dart';

import '../models/workspace_model.dart';
import 'classroom_theme.dart';
import 'nexus_ui/nexus_ui.dart';
import 'workspace_cover_image.dart';
import '../l10n/l10n.dart';
import '../core/theme/app_typography.dart';
import '../utils/date_formatting.dart';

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

  /// Height of a class card's banner; the grid sizes cards from it.
  static const double classCardBannerHeight = 108;

  /// Fixed height of a class card (the grid uses it as the item extent).
  static const double classCardHeight = 268;

  const DetailedWorkspaceCard({
    super.key,
    required this.workspace,
    this.onTap,
    this.compact = false,
    this.classCard = false,
    this.latestTitle,
    this.latestTime,
  });

  /// Class-card layout for the Workspaces grid: a cover banner in the
  /// class colour with the name on it, the class tile overlapping the
  /// banner's edge (the same identity as the workspace header), then
  /// description, the latest announcement, member count and "Open".
  Widget _buildClassCard(BuildContext context) {
    const classCardBannerHeight = DetailedWorkspaceCard.classCardBannerHeight;
    final p = NexusScope.of(context);
    final l10n = context.l10n;
    final classTheme = classroomThemeFor(workspace);
    final archived = workspace.status == TaskStatus.archived;
    final subline = [
      workspace.department.trim(),
      workspace.instructor.name.trim(),
    ].where((s) => s.isNotEmpty).join(' · ');
    final description = workspace.description.trim();
    final latest = latestTitle?.trim() ?? '';
    final latestMeta = [
      if (latest.isNotEmpty) l10n.latestPrefix(latest),
      if (latestTime != null) formatActivityTime(latestTime!.toLocal(), l10n),
    ].join(' · ');

    return Semantics(
      container: true,
      button: true,
      label: l10n.openWorkspaceNamed(workspace.title),
      child: GlassSurface(
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: ValueKey('workspace-card-${workspace.id}'),
              onTap: onTap,
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Banner.
                      SizedBox(
                        height: classCardBannerHeight,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(color: classTheme.deep),
                            ClassroomArt(
                              theme: classTheme,
                              showIcon: false,
                              shine: false,
                            ),
                            if (workspace.imageUrl.trim().isNotEmpty)
                              Opacity(
                                opacity: .5,
                                child: WorkspaceCoverImage(
                                  workspace: workspace,
                                  fallback: const SizedBox.shrink(),
                                ),
                              ),
                            // Scrim so white text reads on any cover.
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0x00000000), Color(0x66000000)],
                                ),
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsetsDirectional.fromSTEB(16, 12, 80, 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      if (workspace.myRole.isStaff)
                                        _bannerChip(l10n.teachingRole),
                                      if (archived) ...[
                                        const SizedBox(width: 6),
                                        _bannerChip(l10n.archived),
                                      ],
                                    ],
                                  ),
                                  const Spacer(),
                                  Text(
                                    workspace.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.asSerif(const TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                      height: 1.2,
                                      color: Colors.white,
                                    )),
                                  ),
                                  if (subline.isNotEmpty)
                                    Text(
                                      subline,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white.withValues(alpha: .9),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Body.
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (description.isNotEmpty)
                                Padding(
                                  padding:
                                      const EdgeInsetsDirectional.only(end: 56),
                                  child: Text(
                                    description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: NexusText.body(p),
                                  ),
                                ),
                              const Spacer(),
                              if (latestMeta.isNotEmpty)
                                Row(
                                  children: [
                                    Icon(Icons.campaign_outlined,
                                        size: 16, color: p.ink3),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        latestMeta,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NexusText.small(p),
                                      ),
                                    ),
                                  ],
                                ),
                              const SizedBox(height: 10),
                            ],
                          ),
                        ),
                      ),
                      Divider(height: 1, color: p.glassBorder),
                      // Footer.
                      Padding(
                        padding:
                            const EdgeInsetsDirectional.fromSTEB(16, 4, 6, 4),
                        child: Row(
                          children: [
                            Icon(Icons.group_outlined, size: 18, color: p.ink3),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                workspace.studentsCount > 0
                                    ? l10n.membersTotal(workspace.studentsCount)
                                    : '',
                                style: NexusText.small(p),
                              ),
                            ),
                            ExcludeSemantics(
                              child: TextButton(
                                onPressed: onTap,
                                style: TextButton.styleFrom(
                                  foregroundColor: p.primary,
                                  minimumSize: const Size(48, 44),
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(l10n.openWorkspace),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.arrow_forward_rounded,
                                        size: 18),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  // Class tile on the banner's lower edge.
                  PositionedDirectional(
                    end: 16,
                    top: classCardBannerHeight - 28,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.glassTop, width: 3),
                      ),
                      child: ClassroomTile(
                        workspace: workspace,
                        size: 52,
                        radius: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bannerChip(String label) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .28),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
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
          radius: 24,
          padding: EdgeInsets.zero,
          interactive: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(24),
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
                          Text(
                            workspace.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                              color: p.ink,
                            ),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: NexusText.cap(p),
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
                                    accent: const Color(0xFF4F6D8F),
                                  ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.person_outline_rounded,
                                        size: 14, color: p.ink3),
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
    final size = compact ? 52.0 : 60.0;
    final radius = compact ? 18.0 : 20.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: WorkspaceCoverImage(
          workspace: workspace,
          fallback: ClassroomTile(workspace: workspace, size: size, radius: radius),
        ),
      ),
    );
  }
}

class WorkspaceAccent {
  final Color badge;
  final Color iconColor;
  final IconData icon;

  const WorkspaceAccent({
    required this.badge,
    required this.iconColor,
    required this.icon,
  });
}

// Palette derived from the app's actual design tokens matching NEXUS theme
const _accentPalette = [
  // Architecture / Design / Studio
  WorkspaceAccent(
    badge: Color(0xFFDAE3EE),
    iconColor: Color(0xFF2C3E50),
    icon: Icons.architecture_rounded,
  ),
  // Chemistry / Laboratory
  WorkspaceAccent(
    badge: Color(0xFFD8E4EB),
    iconColor: Color(0xFF3E6472),
    icon: Icons.science_rounded,
  ),
  // Brand Maroon / Literature / Humanities
  WorkspaceAccent(
    badge: Color(0xFFFFDAD6),
    iconColor: Color(0xFF7D0418),
    icon: Icons.menu_book_rounded,
  ),
  // Biology / Medicine / Life Sciences
  WorkspaceAccent(
    badge: Color(0xFFE4EEDC),
    iconColor: Color(0xFF2E6B34),
    icon: Icons.biotech_rounded,
  ),
  // Mathematics / Statistics
  WorkspaceAccent(
    badge: Color(0xFFE8DFF3),
    iconColor: Color(0xFF5B4570),
    icon: Icons.calculate_rounded,
  ),
  // Business / Finance / Economics
  WorkspaceAccent(
    badge: Color(0xFFFFE6D5),
    iconColor: Color(0xFF9E4E10),
    icon: Icons.trending_up_rounded,
  ),
  // Languages / Linguistics
  WorkspaceAccent(
    badge: Color(0xFFEDE8E3),
    iconColor: Color(0xFF584140),
    icon: Icons.translate_rounded,
  ),
  // History / Law / Social Sciences
  WorkspaceAccent(
    badge: Color(0xFFE3E2E5),
    iconColor: Color(0xFF343D46),
    icon: Icons.account_balance_rounded,
  ),
  // Computer Science / AI / Programming
  WorkspaceAccent(
    badge: Color(0xFFD8E4EB),
    iconColor: Color(0xFF1E4C7A),
    icon: Icons.code_rounded,
  ),
  // Engineering / Robotics / Electronics
  WorkspaceAccent(
    badge: Color(0xFFE2EAF4),
    iconColor: Color(0xFF2B5B84),
    icon: Icons.precision_manufacturing_rounded,
  ),
  // Cybersecurity / Networks
  WorkspaceAccent(
    badge: Color(0xFFE1ECE6),
    iconColor: Color(0xFF1C6348),
    icon: Icons.security_rounded,
  ),
];

const _computerScienceAccent = WorkspaceAccent(
  badge: Color(0xFFD8E4EB),
  iconColor: Color(0xFF1E4C7A),
  icon: Icons.code_rounded,
);

const _cybersecurityAccent = WorkspaceAccent(
  badge: Color(0xFFE1ECE6),
  iconColor: Color(0xFF1C6348),
  icon: Icons.security_rounded,
);

const _physicsAccent = WorkspaceAccent(
  badge: Color(0xFFFFDAD6),
  iconColor: Color(0xFF7D0418),
  icon: Icons.bolt_rounded,
);

const _artAccent = WorkspaceAccent(
  badge: Color(0xFFE8DFF3),
  iconColor: Color(0xFF5B4570),
  icon: Icons.palette_rounded,
);

const _musicAccent = WorkspaceAccent(
  badge: Color(0xFFDAE3EE),
  iconColor: Color(0xFF2C3E50),
  icon: Icons.music_note_rounded,
);

const _engineeringAccent = WorkspaceAccent(
  badge: Color(0xFFE2EAF4),
  iconColor: Color(0xFF2B5B84),
  icon: Icons.precision_manufacturing_rounded,
);

const _aiAccent = WorkspaceAccent(
  badge: Color(0xFFDCEAF7),
  iconColor: Color(0xFF194A7A),
  icon: Icons.psychology_rounded,
);

const _dataScienceAccent = WorkspaceAccent(
  badge: Color(0xFFE4EFF2),
  iconColor: Color(0xFF2E6375),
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
  if (_matches(haystack, const ['physics', 'mechanic', 'thermo', 'quantum', 'optics', 'astro'])) {
    return _physicsAccent;
  }

  // Art & Design
  if (_matches(haystack, const ['art', 'sculpture', 'photograph', 'drawing', 'graphic'])) {
    return _artAccent;
  }

  // Music & Audio
  if (_matches(haystack, const ['music', 'band', 'orchestra', 'sound', 'audio'])) {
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