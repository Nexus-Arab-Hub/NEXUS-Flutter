import 'dart:io';

import 'package:flutter/material.dart';

import '../models/workspace_model.dart';

class DetailedWorkspaceCard extends StatelessWidget {
  final WorkspaceModel workspace;
  final VoidCallback? onTap;

  const DetailedWorkspaceCard({
    super.key,
    required this.workspace,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = workspaceAccentFor(workspace);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: const Color(0xFFF4F3F6),
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 148,
                    width: double.infinity,
                    child: IgnorePointer(child: _buildCover(accent)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          workspace.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1A1C1E),
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD8E4EB),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.groups_rounded,
                                    size: 14,
                                    color: Color(0xFF556066),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${workspace.studentsCount} '
                                    '${workspace.studentsCount == 1 ? 'Member' : 'Members'}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF556066),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Positioned(
                left: 16,
                top: 126,
                child: IgnorePointer(
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: accent.badge,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white, width: 2.5),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF1D262E).withValues(alpha: 0.12),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Icon(
                      accent.icon,
                      size: 22,
                      color: accent.iconColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCover(_WorkspaceAccent accent) {
    final url = workspace.imageUrl.trim();

    Widget fallback() {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.badge,
              accent.badge.withValues(alpha: 0.55),
            ],
          ),
        ),
        child: Center(
          child: Icon(
            accent.icon,
            size: 52,
            color: accent.iconColor.withValues(alpha: 0.28),
          ),
        ),
      );
    }

    if (url.isEmpty) {
      return fallback();
    }

    if (url.startsWith('http://') || url.startsWith('https://')) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: 148,
        errorBuilder: (_, _, _) => fallback(),
      );
    }

    if (url.startsWith('assets/')) {
      return Image.asset(
        url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: 148,
        errorBuilder: (_, _, _) => fallback(),
      );
    }

    return Image.file(
      File(url),
      fit: BoxFit.cover,
      width: double.infinity,
      height: 148,
      errorBuilder: (_, _, _) => fallback(),
    );
  }
}

class _WorkspaceAccent {
  final Color badge;
  final Color iconColor;
  final IconData icon;

  const _WorkspaceAccent({
    required this.badge,
    required this.iconColor,
    required this.icon,
  });
}

// Palette derived from the app's actual design tokens (secondary/tertiary
// containers, error container, primary-fixed) instead of arbitrary grays —
// every badge color here has a real counterpart in the design system.
const _accentPalette = [
  // Architecture / Design
  _WorkspaceAccent(
    badge: Color(0xFFDAE3EE), // tertiary-fixed
    iconColor: Color(0xFF3F4851), // on-tertiary-fixed-variant
    icon: Icons.architecture_rounded,
  ),
  // Chemistry / Lab sciences
  _WorkspaceAccent(
    badge: Color(0xFFD8E4EB), // secondary-container
    iconColor: Color(0xFF3E6472),
    icon: Icons.science_rounded,
  ),
  // Literature / Humanities
  _WorkspaceAccent(
    badge: Color(0xFFFFDAD6), // error-container (also brand accent-adjacent)
    iconColor: Color(0xFF7D0418), // primary
    icon: Icons.menu_book_rounded,
  ),
  // Biology / Medicine
  _WorkspaceAccent(
    badge: Color(0xFFE4EEDC),
    iconColor: Color(0xFF3D5A3A),
    icon: Icons.biotech_rounded,
  ),
  // Math
  _WorkspaceAccent(
    badge: Color(0xFFE8DFF3),
    iconColor: Color(0xFF5B4570),
    icon: Icons.calculate_rounded,
  ),
  // Business / Economics
  _WorkspaceAccent(
    badge: Color(0xFFFFDAD8), // primary-fixed
    iconColor: Color(0xFF8D1421), // on-primary-fixed-variant
    icon: Icons.trending_up_rounded,
  ),
  // Language
  _WorkspaceAccent(
    badge: Color(0xFFEEEDF0), // surface-container
    iconColor: Color(0xFF584140), // on-surface-variant
    icon: Icons.translate_rounded,
  ),
  // History / Social studies
  _WorkspaceAccent(
    badge: Color(0xFFE3E2E5), // surface-container-highest
    iconColor: Color(0xFF343D46), // tertiary
    icon: Icons.account_balance_rounded,
  ),
];

const _computerScienceAccent = _WorkspaceAccent(
  badge: Color(0xFFD8E4EB),
  iconColor: Color(0xFF2F4A6E),
  icon: Icons.terminal_rounded,
);

const _physicsAccent = _WorkspaceAccent(
  badge: Color(0xFFFFDAD6),
  iconColor: Color(0xFF93000A), // on-error-container
  icon: Icons.bolt_rounded,
);

const _artAccent = _WorkspaceAccent(
  badge: Color(0xFFE8DFF3),
  iconColor: Color(0xFF5B4570),
  icon: Icons.palette_rounded,
);

const _musicAccent = _WorkspaceAccent(
  badge: Color(0xFFDAE3EE),
  iconColor: Color(0xFF3F4851),
  icon: Icons.music_note_rounded,
);

_WorkspaceAccent workspaceAccentFor(WorkspaceModel workspace) {
  final haystack =
      '${workspace.title} ${workspace.department} ${workspace.badge.text}'
          .toLowerCase();

  if (_matches(haystack, const [
    'architect',
    'design studio',
    'draft',
    'urban',
  ])) {
    return _accentPalette[0];
  }

  if (_matches(haystack, const [
    'chem',
    'organic',
    'lab',
    'molecule',
  ])) {
    return _accentPalette[1];
  }

  if (_matches(haystack, const [
    'lit',
    'english',
    'reading',
    'writing',
    'poetry',
  ])) {
    return _accentPalette[2];
  }

  if (_matches(haystack, const ['bio', 'anatomy', 'med', 'genetic'])) {
    return _accentPalette[3];
  }

  if (_matches(haystack, const [
    'math',
    'calculus',
    'algebra',
    'statistic',
    'geometry',
  ])) {
    return _accentPalette[4];
  }

  if (_matches(haystack, const [
    'business',
    'econ',
    'finance',
    'market',
    'account',
  ])) {
    return _accentPalette[5];
  }

  if (_matches(haystack, const [
    'language',
    'linguistic',
    'french',
    'spanish',
    'arabic',
    'german',
  ])) {
    return _accentPalette[6];
  }

  if (_matches(haystack, const [
    'history',
    'social',
    'politic',
    'geography',
    'philosoph',
  ])) {
    return _accentPalette[7];
  }

  if (_matches(haystack, const [
    'cs',
    'computer',
    'code',
    'program',
    'ai',
    'software',
    'data structur',
    'algorithm',
  ])) {
    return _computerScienceAccent;
  }

  if (_matches(haystack, const ['physics', 'mechanic', 'thermo', 'quantum'])) {
    return _physicsAccent;
  }

  if (_matches(haystack, const ['art', 'sculpture', 'photograph', 'drawing'])) {
    return _artAccent;
  }

  if (_matches(haystack, const ['music', 'band', 'orchestra', 'sound'])) {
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