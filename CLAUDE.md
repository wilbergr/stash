# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Stash is a native Windows clipboard manager: WPF on .NET 10 (`net10.0-windows`, win-x64), a single project at `src/Stash/Stash.csproj`, with **no NuGet dependencies**. Keep it that way. WinForms is referenced only for `NotifyIcon` and GDI+ in the tray. The `System.Windows.Forms` and `System.Drawing` implicit usings are removed in the csproj because they clash with WPF types (`Color`, `Size`, `IDataObject`…), so qualify WinForms types explicitly.

## Commands

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1                  # publish single-file dist\Stash.exe (Release, framework-dependent)
powershell -ExecutionPolicy Bypass -File build.ps1 -Installer       # ...plus dist\Stash-<version>.msi (needs WiX 5.0.2)
powershell -ExecutionPolicy Bypass -File build.ps1 -SelfContained   # bundle the runtime
powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1        # Debug build + all integration suites
powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1 -NoBuild -KeepProfile
```

- The .NET 10 SDK may live in `%LOCALAPPDATA%\dotnet` and not be on `PATH` (the system `dotnet` can be runtime-only). `build.ps1` and `Run-Tests.ps1` find it by probing `--list-sdks`. Use the same approach when calling `dotnet` directly.
- Both scripts kill any running `Stash.exe` first, because the exe is locked while it runs.
- **Run a single suite:** build (`dotnet build src\Stash\Stash.csproj`), start `src\Stash\bin\Debug\net10.0-windows\win-x64\Stash.exe`, then run `powershell.exe -STA -ExecutionPolicy Bypass -NoProfile -File tests\Test-<Name>.ps1`. `-STA` is required. The suites assume Stash is already running, except `Test-Macros`, which restarts it.

## Tests: read before running

The tests are integration tests that drive the real app with synthesized keystrokes on the live desktop. They are not unit tests and there is no unit-test project.

- They need an interactive desktop, take over the keyboard and foreground, and can't run headless or in CI.
- **`Run-Tests.ps1` deletes the live `%LOCALAPPDATA%\Stash\history.json`, `settings.json` and `stash.log`** so card positions are deterministic. It has wiped a real history before. On a machine where Stash is really used, back up those files and the `images` folder first, or pass `-KeepProfile`. With `-KeepProfile`, `Test-Paste` and `Test-QuickSlots` will likely fail.
- `Test-Macros` writes its own `macros.json` and restores the original afterwards.
- The suites are focus-sensitive. A suite can lose the race for the foreground and fail during a full run, then pass on its own. Re-run the suite by itself before treating a failure as a regression.
- Drag-to-dock (WPF `DragMove`) has no automated coverage. Cursor-driven harnesses were tried and dropped.
- Diagnostics go to `%LOCALAPPDATA%\Stash\stash.log` through `AppPaths.Log`. Placement corrections and macro or hotkey problems are logged there on purpose.

## Architecture

`App.xaml.cs` is the composition root. There is no DI container: every service is constructed and wired there by hand, including event handlers between windows. New services and windows get wired in the same place. Other responsibilities that live there:
- Single instance, using the `Local\Stash.SingleInstance` mutex. A second launch signals the `Local\Stash.ShowPanel` event, which tells the running copy to show its panel.
- `ApplyHotkeys()`, which re-registers every global hotkey: the open-panel chord, quick slots 1–9 and macros. Stash's own chords are passed to `MacroStore.Reserved`, so a macro that clashes with them is rejected with a reason instead of failing silently. Call `ApplyHotkeys()` after any settings, macro or hotkey change. Changes take effect live, with no restart.
- Theme swapping: `Resources.MergedDictionaries[0]` is replaced with `Palette.Dark.xaml` or `Palette.Light.xaml`, and the system accent brushes are set on top.
- Unhandled exceptions are fatal during startup and only logged after it.

Layers under `src/Stash/`:
- `Interop/`: P/Invoke (`NativeMethods`), a hidden `MessageWindow` that receives `WM_HOTKEY` and clipboard notifications, `HotkeyService` and `HotkeyChord` parsing, `InputSimulator` (`SendInput` with `KEYEVENTF_UNICODE`, which is layout-independent), and `KeyboardRecorder`. The recorder is a low-level keyboard hook that is installed only while a recording runs.
- `Services/`: `ClipboardMonitor` and `ClipboardCapture` (they honour the `ExcludeClipboardContentFromMonitorProcessing` and `CanIncludeInClipboardHistory` opt-out formats plus a per-app blocklist), `HistoryStore` (a JSON index plus PNG files, with debounced writes that are flushed on `SessionEnding`), `PasteService`, `MacroStore` and `MacroRunner`, `StashPlacement`, and `SettingsStore`.
- `ViewModels/`: hand-rolled MVVM (`ObservableObject`, `RelayCommand`). `StashViewModel` is rebuilt whenever `HistoryStore.Changed` fires.
- `Views/`: `StashWindow` (the sliding panel) plus Settings, Help, Recorder, Cleanup and Hotkeys windows and the tray icon.

User data is stored in `%LOCALAPPDATA%\Stash`: `history.json`, `images/`, `settings.json`, `macros.json` and `stash.log`. Stash makes no network calls, and none should be added.

### Load-bearing decisions; don't "simplify" these away
- **The panel window is bigger than the panel.** The extra space hangs off-screen on the docked side, so the slide is a GPU transform rather than per-frame window moves. The window is clipped to its own monitor, so a left-docked window that spans two monitors is expected.
- **Placement uses `SetWindowPos` in physical pixels, never `Window.Left`/`Top`.** The development machine mixes DPI scales (200% + 100% + 100%), and there is no single WPF DIP space across those monitors. Most of the project's hard bugs were DPI bugs, so be suspicious of anything verified on one display only. `Test-Placement` guards this.
- **No DWM acrylic on the panel.** Acrylic and the slide are mutually exclusive in WPF, so the panel paints its own translucent material. Settings and the other static windows do use DWM dark title bars and rounded corners.
- **Icons are hand-authored vector geometry** (`Theme/Icons.xaml`, `IconKeyToGeometryConverter`), not Segoe Fluent Icons codepoints, which move between Windows releases.
- **Card actions use Ctrl/Alt chords**, because the search box always has focus and plain keys must stay free for typing.
- **`InvariantGlobalization` must stay `false`.** WPF bindings throw without ICU.
- If you change a user-facing chord or behaviour, update `HelpWindow`, which reads the actual configured chords, and the README.

## Installer and releases

- `installer/Stash.wxs` builds a **per-user** MSI into `%LOCALAPPDATA%\Programs\Stash`, with no UAC prompt and no machine-wide changes. That is deliberate for managed desktops. Uninstalling keeps the user's history.
- **WiX is pinned to 5.0.2.** WiX 6 and later require a paid licence (the Open Source Maintenance Fee), so moving off 5.0.2 is a procurement decision. Don't bump it as a routine dependency update.
- The version lives only in `<Version>` in `src/Stash/Stash.csproj`, and the MSI upgrade path keys off it. To release, bump it, add a `## [<version>]` section to `CHANGELOG.md`, merge to `main`, then tag `v<Version>` and push the tag. `.github/workflows/release.yml` rejects a tag that doesn't match `<Version>` or has no changelog section, and it never overwrites a published release.
- **Deploy:** `deploy.ps1` copies a published release to `%OneDriveCommercial%\Mission Control\Stash`, which is a different folder from this repo. The setup MSI, `SHA256SUMS.txt`, `CHANGELOG.md` and `README.md` (plus `docs\*.png`) must **always be deployed together and at the same version**. Never copy one of them to OneDrive on its own. The MSI and SHA file come from the GitHub release rather than a local build, so the hash matches what was published. The readme and changelog come from the release tag. Test changes to the script with `-Destination <scratch folder>` before running it against the real folder.

`HANDOFF.md` is an old snapshot from v1.2.0. Its environment and test-safety notes still apply, but its branch and status details are out of date.
