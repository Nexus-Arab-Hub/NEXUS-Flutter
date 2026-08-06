import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../models/home_models.dart';

/// Thrown by HomeService implementations on any failure so the UI
/// can show a friendly error message.
class HomeServiceException implements Exception {
  final String message;

  HomeServiceException(this.message);

  @override
  String toString() => message;
}

abstract class HomeService {
  Future<HomeData> fetchHomeData();
}

/// ------------------------------------------------------------
/// LOCAL SERVICE (Used while backend is NOT ready)
/// Reads data from assets/data/home.json
/// ------------------------------------------------------------
class LocalHomeService implements HomeService {
  @override
  Future<HomeData> fetchHomeData() async {
    try {
      // Simulate network delay
      await Future.delayed(const Duration(seconds: 1));

      final jsonString =
          await rootBundle.loadString('assets/data/home.json');

      final Map<String, dynamic> json =
          jsonDecode(jsonString) as Map<String, dynamic>;

      return HomeData.fromJson(json);
    } catch (e) {
      throw HomeServiceException(
        'Failed to load local mock data.\n$e',
      );
    }
  }
}

/// ------------------------------------------------------------
/// REAL API SERVICE
/// Use this later when the backend is ready.
/// ------------------------------------------------------------
class ApiHomeService implements HomeService {
  static const String baseUrl = 'https://your-api.example.com/api';

  final http.Client _client;
  final String? authToken;

  ApiHomeService({
    http.Client? client,
    this.authToken,
  }) : _client = client ?? http.Client();

  @override
  Future<HomeData> fetchHomeData() async {
    try {
      final response = await _client.get(
        Uri.parse('$baseUrl/home'),
        headers: {
          'Content-Type': 'application/json',
          if (authToken != null)
            'Authorization': 'Bearer $authToken',
        },
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final Map<String, dynamic> body =
            jsonDecode(response.body) as Map<String, dynamic>;

        return HomeData.fromJson(body);
      }

      throw HomeServiceException(
        'Failed to load home data (Status: ${response.statusCode})',
      );
    } on HomeServiceException {
      rethrow;
    } catch (_) {
      throw HomeServiceException(
        'Could not reach the server.',
      );
    }
  }
}