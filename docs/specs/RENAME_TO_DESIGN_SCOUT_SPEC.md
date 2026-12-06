# Specification: Full Clean Rename — `Net-Design` $\rightarrow$ `Design-Scout` (Option 2)

> **Prerequisites:**
> 1. Ensure `Net-App-Launcher` has dual legacy/new support (`legacyId: 'net-design'`, `legacyRepoName: 'Net-Design'`, `legacyExecutableName: 'net_design'`).
> 2. Rename the GitHub repository in GitHub Settings (`Settings -> General -> Repository name`) from `Net-Design` to `Design-Scout`, and update the local git remote:
> ```bash
> git remote set-url origin git@github.com:Tom-McGuire/Design-Scout.git
> ```

---

## 1. Naming Mapping

| Item | Old Value | New Value |
| :--- | :--- | :--- |
| **Display Name** | `Net Design` | `Design Scout` |
| **Top Bar Title** | `NET DESIGN` | `DESIGN SCOUT` |
| **GitHub Repo** | `Tom-McGuire/Net-Design` | `Tom-McGuire/Design-Scout` |
| **Dart Package (`pubspec.yaml`)** | `net_design` | `design_scout` |
| **Executable / Binary Name** | `net_design` | `design_scout` |
| **App / Bundle ID** | `com.tommcguire.net_design` (or existing) | `com.tommcguire.design_scout` |
| **Project File Extension** | `.netdesign` / `.json` | Save as `.designscout` (or `.netdesign`), **keep opening `.netdesign` AND `.designscout` AND `.json`** for backwards compatibility! |
| **User Manual URL** | `.../Net-Design/blob/main/USER_MANUAL.pdf` | `.../Design-Scout/blob/main/USER_MANUAL.pdf` |

---

## 2. Implementation Checklist

1. **Dart Package & Imports**:
   - Update `name: design_scout` and `description` in `pubspec.yaml`.
   - Replace all `package:net_design/` imports across `lib/` and `test/` with `package:design_scout/`.
   - Run `flutter pub get`.
2. **UI Branding & Documentation**:
   - Update `MaterialApp.title`, Top Control Bar title/subtitle (`DESIGN SCOUT`), Startup Advisory dialog, Demo/Scenarios copy, Help/About dialogs, and `_userManualUri` (`https://github.com/Tom-McGuire/Design-Scout/blob/main/USER_MANUAL.pdf`).
   - Preserve backwards compatibility in `FilePicker` allowed extensions (`['designscout', 'netdesign', 'json']`) so all existing saved `.netdesign` project files continue to open seamlessly.
   - Update `README.md` and regenerate `USER_MANUAL.pdf` (matching `/home/tom-code/projects/flutter/USER_MANUAL_SPECIFICATION.md` with updated `Design Scout` branding).
3. **Desktop Platform Packaging**:
   - **Linux**: `linux/CMakeLists.txt` (`BINARY_NAME`, `APPLICATION_ID`), `linux/my_application.cc` (window title), and any `.desktop` packaging scripts.
   - **Windows**: `windows/CMakeLists.txt`, `windows/runner/main.cpp` (window title), `windows/runner/Runner.rc` (`FileDescription`, `ProductName`, `InternalName`, `OriginalFilename`), and `windows/installer/*.iss` (Inno Setup app name, output filename, executable name).
   - **macOS**: `macos/Runner/Configs/AppInfo.xcconfig` (`PRODUCT_NAME`, `PRODUCT_BUNDLE_IDENTIFIER`).
4. **CI / Release Workflows**:
   - Update `.github/workflows/release.yml` (and `ci.yml`) so built Windows/Linux/macOS zip, `.deb`, and Inno Setup installer filenames use `design_scout` / `Design-Scout`.
5. **Verification**:
   - Search codebase for remaining `net_design` / `Net Design` / `NET DESIGN` references (preserving intentional `.netdesign` file-format backwards compatibility).
   - Run `flutter analyze` and `flutter test` with zero errors.
