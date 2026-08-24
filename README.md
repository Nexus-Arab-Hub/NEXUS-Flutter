NEXUS

A Flutter mobile application developed as a team project.

NEXUS communicates with the backend through REST APIs and provides a mobile interface for interacting with the system.

📱 About the Project

NEXUS is a Flutter-based mobile application developed collaboratively as a team project.

The application communicates with the backend using REST APIs to retrieve and manage application data.

🛠 Technologies

This project uses:

Flutter
Dart
REST API
HTTP
Android Emulator
Git & GitHub
🚀 First Time Setup
1. Clone the Repository
git clone https://github.com/Nexus-Arab-Hub/NEXUS-Flutter.git

Move into the project directory:

cd NEXUS-Flutter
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

Start your Android Emulator or connect a physical device.

5. Run the Application
flutter run
🔄 Getting the Latest Changes

Before starting any new task, make sure you have the latest version of the project.

git checkout main
git pull origin main

Always make sure you have the latest version before creating a new branch.

🌿 Working With Git
Do Not Work Directly on main

Each developer should create a separate branch for their work.

First, update the main branch:

git checkout main
git pull origin main

Then create a new branch:

git checkout -b feature/feature-name
Example
git checkout -b feature/profile
💾 Saving Your Work
1. Check Changed Files
git status
2. Add Your Changes
git add .
3. Create a Commit

Use a clear commit message:

git commit -m "feat: add profile screen"
4. Push Your Branch
git push origin feature/profile
5. Create a Pull Request

After pushing your branch:

Go to the GitHub repository.
Open a Pull Request.
Select your feature branch as the source branch.
Select main as the target branch.
Add a clear description of your changes.
Request a review from the team.
🔀 Before Starting a New Task

Always update your local main branch:

git checkout main
git pull origin main

Then create a new feature branch:

git checkout -b feature/feature-name

This helps keep the project organized and reduces merge conflicts.

📡 Backend Connection

The Flutter application communicates with the backend through API services.

API-related code should generally be placed inside:

lib/services/
Example Service
lib/services/user_service.dart

Example API request:

final response = await http.get(
  Uri.parse('$baseUrl/api/v1/users/$userId'),
);
 Backend URL

When using an Android Emulator, use:

http://10.0.2.2:8080
 Important

Do not use:

http://localhost:8080

inside the Android Emulator.

10.0.2.2 allows the Android Emulator to access the backend running on your computer.

 Troubleshooting

If the project has build or dependency-related problems, try:

1. Clean the Project
flutter clean
2. Install Dependencies Again
flutter pub get
3. Run the Application
flutter run
 Project Structure

A simplified project structure:

NEXUS/
│
├── android/
├── ios/
├── lib/
│   ├── models/
│   ├── screens/
│   ├── services/
│   ├── utils/
│   ├── widgets/
│   └── main.dart
│
├── assets/
├── test/
├── .gitignore
├── pubspec.yaml
└── README.md
 Team Development Guidelines
Do not push directly to main.
Create a separate branch for each feature or task.
Pull the latest changes before starting new work.
Use clear and descriptive commit messages.
Keep API calls inside the services folder.
Test your changes before creating a Pull Request.
Resolve merge conflicts before requesting a review.
Keep the main branch stable.
 Branch Naming Convention

Use descriptive branch names:

feature/profile
feature/login
feature/home-screen
feature/courses
feature/notifications
bugfix/login-error
bugfix/api-connection
refactor/home-service
 Commit Message Convention

Use the following format:

type: short description
Examples
feat: add profile screen
feat: implement login API
fix: resolve login error
fix: fix course scrolling issue
refactor: improve home service
docs: update README
style: update course card UI
Commit Types
feat — New feature
fix — Bug fix
refactor — Code restructuring
style — UI or formatting changes
docs — Documentation changes
test — Tests
chore — Maintenance tasks
 License

This project is developed as a team project.
