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
        color: const Color(0xFFE5E7EB),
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
                            const Icon(
                              Icons.groups_rounded,
                              size: 16,
                              color: Color(0xFF7D0418),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${workspace.studentsCount} '
                              '${workspace.studentsCount == 1 ? 'Member' : 'Members'}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF7D0418),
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
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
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
        color: accent.badge,
        child: Icon(
          accent.icon,
          size: 48,
          color: accent.iconColor.withValues(alpha: 0.35),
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
        errorBuilder: (_, __, ___) => fallback(),
      );
    }

    if (url.startsWith('assets/')) {
      return Image.asset(
        url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: 148,
        errorBuilder: (_, __, ___) => fallback(),
      );
    }

    return Image.file(
      File(url),
      fit: BoxFit.cover,
      width: double.infinity,
      height: 148,
      errorBuilder: (_, __, ___) => fallback(),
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

const _accentPalette = [
  _WorkspaceAccent(
    badge: Color(0xFFE4E4E7),
    iconColor: Color(0xFF3F3F46),
    icon: Icons.architecture,
  ),
  _WorkspaceAccent(
    badge: Color(0xFFD4E8EF),
    iconColor: Color(0xFF3E6472),
    icon: Icons.science_outlined,
  ),
  _WorkspaceAccent(
    badge: Color(0xFFFFDAD6),
    iconColor: Color(0xFF7D0418),
    icon: Icons.menu_book_rounded,
  ),
  _WorkspaceAccent(
    badge: Color(0xFFE4EEDC),
    iconColor: Color(0xFF3D5A3A),
    icon: Icons.biotech_outlined,
  ),
  _WorkspaceAccent(
    badge: Color(0xFFE8DFF3),
    iconColor: Color(0xFF5B4570),
    icon: Icons.functions,
  ),
];

_WorkspaceAccent workspaceAccentFor(WorkspaceModel workspace) {
  final haystack =
      '${workspace.title} ${workspace.department} ${workspace.badge.text}'
          .toLowerCase();

  if (_matches(haystack, const [
    'architect',
    'design studio',
    'draft',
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

  if (_matches(haystack, const ['physics', 'exam', 'reading'])) {
    return _accentPalette[2];
  }

  if (_matches(haystack, const ['bio', 'anatomy', 'med'])) {
    return _accentPalette[3];
  }

  if (_matches(haystack, const ['math', 'calculus', 'algebra'])) {
    return _accentPalette[4];
  }

  if (_matches(haystack, const ['cs', 'computer', 'code', 'program'])) {
    return const _WorkspaceAccent(
      badge: Color(0xFFDDE7F5),
      iconColor: Color(0xFF2F4A6E),
      icon: Icons.computer_rounded,
    );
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
