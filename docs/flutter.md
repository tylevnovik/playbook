# Playbook for Android and web

[Windows desktop](../README.md) · [Windows 桌面版](../README.zh-CN.md)

Android and web retain the Flutter application under `lib/`. Shared Dart features include character and lore management, branching conversations, prompt construction, model settings and Playbook backups. The clients use separate build systems and databases. Version 2.0.0 ships under a shared release tag. Move a library using a [full JSON export](native-guide.md#migration-and-recovery). No account or automatic sync is involved.

## Build

Use Flutter stable 3.44.0 (Dart 3.12.0) to match the release workflow. The application checks in [pubspec.lock](../pubspec.lock) so that checks, Android and web builds resolve the same packages. For Android, install the Android SDK and Java 17. From the repository root run the following.

```sh
flutter pub get --enforce-lockfile
dart run build_runner build
flutter analyze
flutter test
```

With a connected Android device, use `flutter devices` and `flutter run -d <device-id>`. For the web client, use Python 3 to run `python scripts/prepare-web.py` before `flutter run -d chrome` or a release build. This compiles the SQLite worker and verifies the SHA-256 of the matching WebAssembly module. Both files must be served alongside `index.html`.

```sh
flutter build apk --release
python scripts/prepare-web.py
flutter build web --release --no-web-resources-cdn
```

The APK is written under `build/app/outputs/flutter-apk/` and the web bundle under `build/web/`. The previous Flutter Windows runner remains in `windows/` for maintaining old installations. The Windows release job builds the Rust workspace.

## Check exchanges with Windows

On a Windows development machine with Flutter, Rust and the Windows build tools installed, run this additional test from the repository root.

```powershell
flutter test --no-test-assets test/interop/native_exchange.dart
```

The [interop test](../test/interop/native_exchange.dart) creates a temporary Flutter database and exports, runs the [Rust exchange example](../crates/playbook-core/examples/interop.rs), then imports the resulting files in Dart. It checks branch selection, group metadata, the exclusion of credentials from portable exports and the handling of rows left behind by a deletion without foreign-key cascades. Its filename keeps this two-toolchain test separate from the regular Flutter suite.

## Where to work

| Path | Responsibility |
| --- | --- |
| [lib/main.dart](../lib/main.dart) | Flutter startup |
| [lib/core](../lib/core) | Localization, themes, service registration and shared utilities |
| [lib/data](../lib/data) | SQLite, preferences, local files and networking |
| [lib/domain](../lib/domain) | Entities, repository interfaces and use cases |
| [lib/presentation](../lib/presentation) | Routes, BLoCs, screens and controls |
| [test](../test) | Dart and widget tests |
| [CI workflow](../.github/workflows/flutter-ci.yml) | Flutter checks, Android, web and the independent Rust Windows job |

## 中文说明

Android 与 Web 仍使用现有 Flutter 工程。先安装 Flutter 3.44.0 稳定版，保留仓库中的 `pubspec.lock`，按上面顺序获取依赖、运行代码生成和测试。Android 构建另需 Java 17 与 Android SDK。Web 调试或构建前，用 Python 3 运行 `python scripts/prepare-web.py` 生成数据库组件，部署时保留 `sqflite_sw.js` 和 `sqlite3.wasm`。旧版 Windows 工程保留用于维护存量安装，Windows 新版从仓库根目录运行 `.\run-playbook.ps1`。两种客户端的数据目录相互独立，迁移前请保留原件并参阅[中文迁移指南](native-guide.zh-CN.md)。
