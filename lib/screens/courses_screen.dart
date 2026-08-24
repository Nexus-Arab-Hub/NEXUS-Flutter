import 'package:flutter/material.dart';
import '../models/course_model.dart';
import '../widgets/detailed_course_card.dart';
import '../services/courses_service.dart';
import '../search/course_search_delegate.dart';
import 'profile_screen.dart';

class CoursesScreen extends StatefulWidget {
  const CoursesScreen({super.key});

  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends State<CoursesScreen> {
  int _selectedFilter = 0;

  final List<String> _filters = [
    'All Courses',
    'Active',
    'Archived',
  ];

  late final LocalCoursesService _service;
  late Future<CourseData> _futureCourses;

  final TextEditingController _searchController = TextEditingController();

  String _searchText = '';

  @override
  void initState() {
    super.initState();
    _service = LocalCoursesService();
    _futureCourses = _service.loadCourses();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF9FC),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 17.0, top: 12, bottom: 12),
          child: Image.asset('assets/images/logo.jpeg', fit: BoxFit.contain),
        ),
        title: const Text(
          'Workspace',
          style: TextStyle(
            color: Color(0xFF1A1C1E),
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
        actions: [
IconButton(
          icon: const Icon(Icons.search_rounded, color: Color(0xFF1A1C1E)),
          onPressed: () async {
            final data = await _futureCourses; // make sure courses are loaded first
            if (!context.mounted) return;
            showSearch(
              context: context,
              delegate: CourseSearchDelegate(
                courses: data.courses,
                onSearch: (value) {
                  setState(() {
                    _searchText = value;
                  });
                },
              ),
            );
          },
        ),
          IconButton(
            icon: const Icon(Icons.notifications_none_rounded,
                color: Color(0xFF1A1C1E)),
            onPressed: () {},
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16.0, left: 4.0),
            child: ClipOval(
              child: InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ProfileScreen(),
                    ),
                  );
                },
                child: const CircleAvatar(
                  radius: 18,
                  backgroundImage: AssetImage(
                    'assets/images/avatar.jpg',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 12),
          // Horizontal Filter Chips
          SizedBox(
            height: 38,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _filters.length,
              itemBuilder: (context, index) {
                final isSelected = _selectedFilter == index;
                return GestureDetector(
                  onTap: () => setState(() => _selectedFilter = index),
                  child: Container(
                    margin: const EdgeInsets.only(right: 40),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF7D0418)
                          : const Color(0xFFD8E4EB),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _filters[index],
                      style: TextStyle(
                        color:
                            isSelected ? Colors.white : const Color(0xFF556066),
                        fontWeight:
                            isSelected ? FontWeight.bold : FontWeight.w500,
                        fontSize: 13,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),

          // Course List
          Expanded(
            child: FutureBuilder<CourseData>(
              future: _futureCourses,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Text(snapshot.error.toString()),
                  );
                }

                if (!snapshot.hasData) {
                  return const Center(
                    child: Text('No courses found'),
                  );
                }

                List<CourseModel> courses = snapshot.data!.courses;

                if (_searchText.isNotEmpty) {
                  courses = courses.where((course) {
                    return course.title
                            .toLowerCase()
                            .contains(_searchText.toLowerCase()) ||
                        course.code
                            .toLowerCase()
                            .contains(_searchText.toLowerCase()) ||
                        course.instructor.name
                            .toLowerCase()
                            .contains(_searchText.toLowerCase());
                  }).toList();
                }

                // Filter
                if (_selectedFilter == 1) {
                  courses = courses
                      .where((course) => course.status == TaskStatus.active)
                      .toList();
                }

                if (_selectedFilter == 2) {
                  courses = courses
                      .where((course) => course.status == TaskStatus.archived)
                      .toList();
                }

                return ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: courses.length,
                  itemBuilder: (context, index) {
                    return DetailedCourseCard(
                      course: courses[index],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),

      // Floating Plus Button
      floatingActionButton: FloatingActionButton(
        onPressed: () {},
        backgroundColor: const Color(0xFF7D0418),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
      ),
    );
  }
}