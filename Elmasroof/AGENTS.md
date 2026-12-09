# AGENTS.md

## Project summary

Elmasroof is a private Flutter application for managing children's balances, daily allowances, spending history, rewards, and punishment periods. The UI is RTL and the app is designed primarily for Android, but the Flutter project also contains Windows, iOS, macOS, Linux, and web runners.

- App package: `elmasroof`
- Flutter/Dart: SDK constraint in `pubspec.yaml` is Dart `^3.5.3`
- State management: `flutter_bloc` / `Cubit`
- Primary local child data: Hive
- Transaction history: SQLite (`sqflite`)
- Settings and authentication values: `SharedPreferences`
- Online data and parent linking: Firebase Authentication and Cloud Firestore
- Ads: Google Mobile Ads
- Authentication: app password plus local biometrics

## Read these first

- `lib/main.dart`: dependency initialization and global Cubit providers
- `lib/modules/splash_screen.dart`: startup sequence, password routing, daily increments, rewards, and date scheduling
- `lib/modules/home_screen.dart`: primary child-management UI
- `lib/cubit/home_cubit/home_cubit.dart`: central child state and local/remote synchronization
- `lib/shared/network/local/hive/hive_storage.dart`: Hive boxes
- `lib/shared/network/local/sqflite/sqflite_db.dart`: transaction persistence
- `lib/shared/network/remote/firebase/firebase_handler.dart`: Firestore and parent-linking behavior
- `lib/models/child_model.dart`: principal child data model
- `analysis_options.yaml`: lint configuration

## Setup

Run from the repository root:

```powershell
flutter pub get
flutter pub run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

For Android, ensure `android/local.properties` and Firebase Android configuration are available locally. Do not commit credentials or signing keys.

The app loads `.env` in `main()` and declares `.env` as a Flutter asset. This file is not currently present in the repository. Add a local `.env` before startup if configuration is expected there, and verify that required keys are supplied without logging their values.

Firebase initialization uses `lib/firebase_options.dart`. Platform Firebase files such as `android/app/google-services.json` may contain project-specific configuration and must be kept consistent with it.

## Architecture

### Startup

`main()` initializes Flutter bindings, Hive, SQLite, SharedPreferences, environment variables, Mobile Ads, device information, and Firebase. It then installs an RTL `Directionality` around the app and registers these providers:

- `AuthCubit`
- `HomeCubit`
- `HistoryCubit`
- `DailyExpensesCubit`

The splash screen performs biometric capability detection, computes missed daily increments, retrieves Firestore state, then routes to create-password or enter-password UI.

### Data ownership

`ChildModel` is the principal state object. Its fields include:

- child name
- balances by `Currency`
- daily increments by `Currency`
- sticker path
- punishment end date
- rewards
- linked parent ID

Hive is the fast local source of truth for child records:

- `Elmasroof`: local child records
- `ElmasroofOnline`: secondary/online-oriented records

SQLite stores immutable-style transaction/history records. Each transaction contains child name, currency, amount, date, description, running total, and transaction type.

`SharedPreferences` stores app-level values such as password, biometric preference, parent type, last processed date, Firebase UID, and reward defaults.

Firestore mirrors child records under:

```text
users/{uid}/children/{childName}
users/{uid}/rewards/{rewardId}
```

Linked parent IDs are stored on child records. Updates can be pushed to the linked parent's child document when `otherParentId` is set.

### State management

Follow the existing `Cubit` and `BlocConsumer` pattern. Cubits emit state classes for UI reactions, and widgets are usually responsible for dialogs, navigation, and asset playback.

Keep these concerns separate:

- Cubits coordinate state and persistence
- `modules/` owns routes and large screens
- `layouts/` owns reusable widgets, dialogs, and ads
- `shared/network/` owns storage and remote integrations
- `models/` owns serialized data structures
- `shared/enums/` owns domain enums and Hive adapters

## Data-change rules

When a child balance or child model changes, preserve all existing synchronization behavior:

1. Update Hive.
2. Update or create the Firestore child document for the current UID.
3. If the child has `otherParentId`, mirror the relevant change to the linked parent.
4. Insert a transaction row in SQLite when the change is a real custom or daily transaction.
5. Emit the matching Cubit state after persistence.

When changing a model serialized by Hive or Firestore:

- Update `toMap()` and `fromJson()` for Firestore compatibility.
- Update the Hive fields and type IDs consistently.
- Regenerate `.g.dart` files with `build_runner`.
- Do not edit generated `.g.dart` files manually.

When changing transaction schema:

- Update `transaction_constants.dart`, `SqfliteDB`, and the database migration strategy together.
- Preserve `version` increments in `openDatabase`.
- Prefer parameterized queries for new SQLite operations.
- Verify that currency names and `Currency.id` values remain compatible with existing stored data.

When changing daily expenses:

- Check the date math in `splash_screen.dart`, especially punishment periods and missed days.
- Store historical increments using the existing `TransactionType.dailyTransaction` path.
- Update `LAST_DATE` only after processing succeeds.
- Keep Firestore synchronization and reward state in mind.

## Generated code

Files ending in `.g.dart` are generated Hive adapters or other generated artifacts. Regenerate instead of hand-editing:

```powershell
flutter pub run build_runner build --delete-conflicting-outputs
```

Use `--delete-conflicting-outputs` when changing annotations or enum/model adapters.

## Validation

Before completing a change, run the narrowest relevant checks first:

```powershell
flutter analyze
flutter test
flutter build apk
```

Use `flutter build apk` only when Android compilation and a complete local environment are available. For UI changes, also inspect RTL layout on a mobile viewport or emulator.

The existing test file has legacy Counter-widget assertions that do not match this app; it should be treated as incomplete rather than assumed to be a reliable smoke test. Do not remove or rewrite unrelated tests merely to make the suite pass.

## Editing guidelines

- Preserve RTL direction and Arabic text conventions.
- Preserve names and enum IDs used as Firestore and Hive keys.
- Do not expose passwords, Firebase credentials, API keys, ads IDs, or signing secrets in logs or source files.
- Use existing `SharedManager`, `HiveStorage`, `SqfliteDB`, and `FirebaseHandler` abstractions instead of creating parallel persistence paths.
- Keep model serialization and local/database representations synchronized.
- Be careful with null safety and optional linked-parent IDs.
- Prefer small, focused changes; this codebase has several direct cross-layer data operations.
- Avoid unrelated package upgrades and generated build-output churn.

## Known risks

- Startup performs several Firebase and storage operations behind splash delays and Future chains.
- Daily increment logic changes balances and writes both SQLite and Firestore.
- Firestore snapshots can reinsert remote changes into Hive, so avoid recursive or ambiguous local/remote update loops.
- Child names are used as Hive keys and Firestore document IDs; renaming or deleting a child must clear or migrate related SQLite history consistently.
- Some database inserts currently construct SQL with string interpolation. New code should use parameters instead of extending that pattern.
- The repository contains build artifacts; do not treat `build/` or generated platform build folders as source.
