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
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFE5E7EB),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: const Color(0xFFE5E7EB),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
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
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFBE7E9),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.groups_rounded,
                                      size: 14,
                                      color: Color(0xFF7D0418),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      '${workspace.studentsCount} '
                                      '${workspace.studentsCount == 1 ? 'Member' : 'Members'}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF7D0418),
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
      ),
    );
  }

  Widget _buildCover(WorkspaceAccent accent) {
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