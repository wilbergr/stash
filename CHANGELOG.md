# Changelog

Notable changes to Stash, newest first. Every version in
`src/Stash/Stash.csproj` needs a section here before it can be released or
deployed: the release workflow and `deploy.ps1` both refuse a version without one.

GitHub Releases start at 1.6.0. Earlier versions were built and installed by hand.

## [1.7.0] - 2026-10-28

### Added
- Macros can open a program before typing, or instead of it. *Add program…* in
  the recorder picks an application, shortcut (`.lnk`) or document. Used on its
  own, a launch step turns the hotkey into a launcher. Followed by typing, Stash
  waits up to 15 seconds for the program's window to come to the front, then
  types into it.
- Launch steps take **Arguments**, a **Start in** folder and a **Window** style
  (Normal, Minimized or Maximized), all editable in the recorder. Environment
  variables are expanded.
- `macros.json` is checked when it loads. It rejects a missing program, a start
  folder that doesn't exist, an unknown window style, and a minimised launch
  that is followed by typing.

## [1.6.0] - 2026-09-29

### Added
- A Hotkeys window that lists every hotkey in one place and lets you edit the
  configurable ones.
- Installers are published as GitHub Releases from a version tag: a
  self-contained `-setup.msi`, a small `-framework-dependent.msi`, and
  `SHA256SUMS.txt`.

### Fixed
- A macro could lose its hotkey to a quick slot that used the same chord.
  Stash's own chords now take priority, and a clashing macro is rejected with a
  reason.
- Disabled buttons are dimmed.
- The starter sign-off macro uses a placeholder name.

## [1.5.0] - 2026-09-17

### Added
- **Clean up…** removes clips selectively by age, kind or never-pasted, with an
  option to include favourites. It previews how much it will remove and asks
  before deleting.

## [1.4.0] - 2026-09-17

### Added
- Macro steps are editable. Each step can be removed, pause lengths can be
  changed in place, and *Add pause* and *Remove pauses* are available.

## [1.3.0] - 2026-09-17

### Added
- Macros can be enabled, disabled, edited and deleted from Settings, including
  broken ones, so they can be fixed. Changes take effect immediately.

## [1.2.2] - 2026-09-17

### Changed
- Launching Stash while it is already running opens the panel.
- The recorder no longer records pauses by default.

## [1.2.0] - 2026-09-17

### Added
- Macros: hotkeys that type text and press keys instead of pasting, with a
  recorder and a hand-editable `macros.json`.

## [1.1.1] - 2026-09-11

### Fixed
- Drag-to-dock: the panel was sliced mid-drag, snapped to the wrong monitor, and
  re-docked on the original monitor.
- A crash and repeated flashing when dragging the panel across monitors with
  different DPI.

## [1.1.0] - 2026-09-11

### Added
- A built-in help window, opened with `F1` or the **?** button.

### Fixed
- The search box no longer resizes as you type.

### Changed
- The app icon was simplified.

## [1.0.1] - 2026-09-11

### Fixed
- The Open action is hidden on clips that have nothing to open.

## [1.0.0] - 2026-09-11

### Added
- First release: a clipboard manager that docks to any screen edge and opens on
  a hotkey. It has views, favourites, quick slots, type-to-filter, a privacy
  blocklist, and a per-user MSI installer.
