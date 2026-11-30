# Repository Instructions

## Shipping

- `main` is the single integration and primary branch.
- Create a short-lived branch from `origin/main`, open a pull request into `main`, merge with a merge commit, then delete the short-lived branch.
- Do not use a separate `develop` branch for this repository.
- Pull request titles and descriptions may be written in Vietnamese.

## Production Deploy

- Merging source code does not publish a mobile build to either store.
- Build and store-release steps are documented in `docs/PHAT_HANH.md` and `.github/workflows/release.yml`.
- Store uploads and review submissions are deliberate release actions and must use a new build number.

## Testing (Scoped Only — Prevent System Freeze)

- Do **not** run the full test suite (`flutter test` or `flutter analyze` without path arguments) locally before committing or pushing; full regression runs on GitHub Actions CI.
- Only run tests and static analysis on the specific files or module modified in the current task, capped at 2 concurrent workers:
  - `flutter test --concurrency=2 <path/to/specific_test.dart>`
  - `flutter analyze <path/to/changed_file_or_module_dir>`
