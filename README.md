# NEXUS

A Flutter mobile application developed as a team project.

NEXUS communicates with the backend through REST APIs and provides a mobile interface for interacting with the system.

## Planned AI assistant tools

The assistant will use your phone for personal Gmail and Calendar tasks. You'll control each action in **Profile > Agent permissions**. Company chat and workspace tools will work without your phone.

Flutter will exchange JSON directly with the AI agent first. The Go backend will relay those messages later.

---

## 📱 About the Project

NEXUS is a Flutter-based mobile application developed collaboratively as a team project.

The application communicates with the backend using REST APIs to retrieve and manage application data.

---

## 🛠 Technologies

This project uses:

- Flutter
- Dart
- REST API
- HTTP
- Android Emulator
- Git & GitHub

---

## 🚀 First Time Setup

### 1. Clone the Repository

```bash
git clone https://github.com/Nexus-Arab-Hub/NEXUS-Flutter.git
2. Move into the Project Directory
cd .\NEXUS  
3. Install Dependencies
flutter pub get
4. Check Flutter Installation
flutter doctor

Use Flutter 3.47.2 (stable, Dart 3.13.2), the version the team and CI build
with. `flutter --version` must show 3.47.2; if not, run
`git fetch --tags && git checkout 3.47.2` inside your Flutter SDK folder,
then `flutter --version`. Other versions change pubspec.lock on every
`flutter pub get`.

Make sure there are no critical errors.

5. Connect a Device or Start an Emulator

Check available devices:

flutter devices

Start your Android Emulator or connect a physical device.

6. Run the Application
flutter run
