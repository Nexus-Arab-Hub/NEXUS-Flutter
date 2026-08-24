# NEXUS

A Flutter mobile application.

---

## 📱 About the Project

NEXUS is a Flutter mobile application developed as a team project.

The application communicates with the backend using REST APIs.

---

# 🛠 Technologies

This project uses:

- Flutter
- Dart
- REST API
- HTTP
- Android Emulator

🚀 First Time Setup
1. Clone the Repository
git clone <YOUR_FLUTTER_REPOSITORY_URL>

Move into the project:

cd NEXUS
2. Install Dependencies

Run:

flutter pub get
3. Check Flutter Installation

Run:

flutter doctor

Make sure there are no critical errors.

4. Connect a Device or Start an Emulator

Check available devices:

flutter devices
5. Run the Application
flutter run
🔄 Getting the Latest Changes

Before starting work:

git checkout main
git pull origin main

Always make sure you have the latest version before creating a new branch.

🌿 Working With Git
Create a New Branch

Do not work directly on main.

First:

git checkout main
git pull origin main

Then create your branch:

git checkout -b feature/feature-name

Example:

git checkout -b feature/profile
💾 Saving Your Work

Check changed files:

git status

Add your changes:

git add .

Create a commit:

git commit -m "feat: add profile screen"

Push your branch:

git push origin feature/profile

Then create a Pull Request.

🔀 Before Starting a New Task

Always run:

git checkout main
git pull origin main

Then create a new branch.

This helps avoid merge conflicts.

📡 Backend Connection

The Flutter application communicates with the backend through API services.

Example service:

lib/services/user_service.dart

API calls should generally be placed inside the services folder.

Example:

final response = await http.get(
  Uri.parse('$baseUrl/api/v1/users/$userId'),
);
🌐 Backend URL

When using an Android Emulator:

http://10.0.2.2:8080

⚠️ Do not use:

http://localhost:8080

inside the Android Emulator.

10.0.2.2 allows the emulator to access the backend running on your computer.

🧹 If the Project Has Problems

Try:

flutter clean

Then:

flutter pub get

Then run again:

flutter run
