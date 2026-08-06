import 'dart:convert';
import 'package:flutter/services.dart';

import '../models/course_model.dart';

class CoursesServiceException implements Exception {
  final String message;

  CoursesServiceException(this.message);

  @override
  String toString() => message;
}

abstract class CoursesService {
  Future<CourseData> loadCourses();
}

class LocalCoursesService implements CoursesService {
  @override
  Future<CourseData> loadCourses() async {
    final jsonString =
        await rootBundle.loadString('assets/data/courses.json');

    final jsonData = json.decode(jsonString);

    return CourseData.fromJson(jsonData);
  }
}