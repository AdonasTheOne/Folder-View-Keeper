# Folder View Keeper

Folder View Keeper is a free, open-source Windows 11 tray utility that makes File Explorer obey a consistent folder-view policy.

Windows can forget or reinterpret a folder's layout after navigation, renaming, or automatic folder-type detection. Folder View Keeper watches open filesystem folders and restores the view chosen by the user.

> **Current status:** v0.1 is a working PowerShell/WinForms prototype. It proves the Explorer-control engine and path-rule model. A compiled application and redesigned interface are planned.

## What it controls

- View mode and icon size
- Sort column and direction
- Grouping
- One global default profile
- More-specific profiles for selected folder trees
- Optional inheritance through subfolders

The most-specific matching path wins. For example, a rule for:

```text
C:\Creative Work\Models\Reference
```

overrides a broader rule for:

```text
C:\Creative Work\Models
```

## Privacy by construction

**Folder View Keeper does not transmit anything because Folder View Keeper does not communicate with anything.**

The prototype:

- contains no networking code;
- does not require an account;
- does not scan or index folder contents;
- does not modify, move, rename, or delete files;
- does not upload paths, settings, or activity;
- stores settings locally at `%LOCALAPPDATA%\FolderViewKeeper\settings.json`.

It inspects open File Explorer windows, matches their filesystem paths against local rules, and adjusts Explorer's presentation through Windows automation interfaces.

## Requirements

- Windows 11
- Windows PowerShell 5.1
- Standard user account; administrator rights are not required

## Run the prototype

1. Download or clone this repository.
2. Double-click **Start Folder View Keeper.cmd**.
3. Choose the global view profile and add any path-specific rules.
4. Select **Save settings**.

Closing the settings window leaves Folder View Keeper running in the notification area. Right-click the tray icon to apply the policy, pause enforcement, reopen settings, or exit.

The default profile is deliberately conservative:

- Details view
- Name, ascending
- No grouping

To launch directly into the notification area, use **Start Hidden.cmd**.

## Start with Windows

The **Start with Windows** option creates this per-user startup entry:

```text
HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run\FolderViewKeeper
```

No administrator rights are required.

## Remove it

1. Exit Folder View Keeper from its tray menu.
2. If startup was enabled, clear **Start with Windows** first.
3. Delete the program folder.
4. Optionally delete `%LOCALAPPDATA%\FolderViewKeeper` to remove local settings.

Folder View Keeper does not install a service or alter Explorer's saved-view database.

## Command-line options

```powershell
# Open the settings window
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\FolderViewKeeper.ps1

# Start in the notification area
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\FolderViewKeeper.ps1 -Tray

# Apply the current policy once and exit
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\FolderViewKeeper.ps1 -ApplyOnce

# Run internal path-matching checks and inspect open Explorer views
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\FolderViewKeeper.ps1 -SelfTest
```

For isolated testing, pass `-SettingsPath` with a temporary JSON location.

## How it works

The prototype uses Explorer's Windows automation interfaces, including `IShellWindows`, `IShellFolderViewDual2`, and `IShellFolderViewDual3`, to set the current view mode, icon size, sort columns, and grouping.

It polls open ordinary filesystem Explorer windows because Windows may select a persisted folder view, folder-template default, global default, or previous view whenever navigation occurs. It does not scan the folders themselves.

## Roadmap

- Compiled, lightweight Windows application
- Contemporary dark interface inspired by instrument-panel software
- **Capture Current View** workflow
- Clear inherited-rule visualization
- Local-only Flight Recorder for corrections
- Distinct tray status states
- Portable and installed releases
- Reproducible builds and expanded automated tests

## Contributing

Bug reports, testing notes, and focused pull requests are welcome. When reporting a problem, include the Windows version, Explorer view involved, expected behavior, and whether the path is local, removable, network-mounted, or cloud-mounted. Do not include private folder names unless they are necessary and intentionally shared.

## License

Folder View Keeper is released under the [MIT License](LICENSE).
