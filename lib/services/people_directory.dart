import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/chat_models.dart';
import '../models/workspace_model.dart';
import '../utils/bounded_concurrency.dart';
import 'workspace_service.dart';

/// The people you share a workspace with: the suggestions shown by "New
/// chat", "New group", "Add people" and Chats search before anything is
/// typed (recognition over recall). Built from the existing endpoints
/// (GET /workspaces, GET /workspaces/{id}/members, GET /users/{id}), kept
/// for a few minutes, best effort: any failure just means fewer
/// suggestions, never an error on screen.
class PeopleDirectory {
  PeopleDirectory({WorkspaceService Function()? service})
      : _makeService = service ?? WorkspaceService.new;

  static final PeopleDirectory instance = PeopleDirectory();

  final WorkspaceService Function() _makeService;

  static const Duration _fresh = Duration(minutes: 5);

  List<ChatUserSummary>? _cached;
  DateTime? _cachedAt;
  Future<List<ChatUserSummary>>? _inFlight;

  /// Classmates, one entry per person, sorted by name. `roleHint` carries
  /// the shared workspace names ("Computer Networks · Linear Algebra").
  Future<List<ChatUserSummary>> people() {
    final at = _cachedAt;
    if (_cached != null && at != null && DateTime.now().difference(at) < _fresh) {
      return Future.value(_cached);
    }
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  /// People already loaded (no network), for instant local filtering.
  List<ChatUserSummary> get cached => _cached ?? const [];

  @visibleForTesting
  void seed(List<ChatUserSummary> people) {
    _cached = people;
    _cachedAt = DateTime.now();
  }

  void clear() {
    _cached = null;
    _cachedAt = null;
  }

  Future<List<ChatUserSummary>> _load() async {
    final service = _makeService();
    try {
      final me = await service.getCurrentUserId();
      final workspaces = (await service.loadWorkspaces(pageSize: 50)).workspaces;

      final byId = <String, ({WorkspaceMember member, List<String> spaces})>{};
      await mapWithConcurrency(workspaces, (WorkspaceModel w) async {
        try {
          final listed = await service.listMembers(w.id, pageSize: 100);
          for (final m in listed.members) {
            final id = m.userId.trim();
            if (id.isEmpty || id == me) continue;
            final entry = byId[id];
            if (entry == null) {
              byId[id] = (member: m, spaces: [w.title]);
            } else if (!entry.spaces.contains(w.title)) {
              entry.spaces.add(w.title);
            }
          }
        } catch (_) {}
        return null;
      });

      final people = await mapWithConcurrency(
        byId.values.toList(),
        (({WorkspaceMember member, List<String> spaces}) e) async {
          var name = e.member.name.trim();
          if (name.isEmpty) {
            try {
              name = (await service.getUserPublicInfo(e.member.userId)).name ??
                  '';
            } catch (_) {}
          }
          return ChatUserSummary(
            id: e.member.userId.trim(),
            displayName: name,
            roleHint: e.spaces.where((s) => s.trim().isNotEmpty).join(' · '),
          );
        },
      );
      final named = people.where((p) => p.displayName.trim().isNotEmpty).toList()
        ..sort((a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
      _cached = named;
      _cachedAt = DateTime.now();
      return named;
    } catch (e) {
      debugPrint('PeopleDirectory: could not load people: $e');
      return _cached ?? const [];
    } finally {
      service.dispose();
    }
  }

  /// Local, instant filter over [people] by name or shared workspace.
  static List<ChatUserSummary> filter(
    List<ChatUserSummary> people,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return people;
    return people
        .where((p) =>
            p.displayName.toLowerCase().contains(q) ||
            p.username.toLowerCase().contains(q) ||
            p.roleHint.toLowerCase().contains(q))
        .toList();
  }
}
