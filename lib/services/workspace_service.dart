import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/workspace_model.dart';

class WorkspaceServiceException implements Exception {
  final String message;

  WorkspaceServiceException(this.message);

  @override
  String toString() => message;
}

abstract class WorkspaceService {
  Future<WorkspaceData> loadWorkspaces();
}

class LocalWorkspaceService implements WorkspaceService {
  @override
  Future<WorkspaceData> loadWorkspaces() async {
    final jsonString =
        await rootBundle.loadString('assets/data/courses.json');

    final jsonData = json.decode(jsonString);

    return WorkspaceData.fromJson(jsonData);
  }
}