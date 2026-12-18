# FrenchExDev2.PoSh.PoSh

Discovers the PowerShell modules under development and manages their `PSModulePath` entries, so that
`Import-Module <Name>` resolves to the working copy. Requires PowerShell Core 7.6+. Import is inert:
it only defines functions and display type data.

## Commands

| Command | Purpose |
| --- | --- |
| `Add-DevModuleRoot`, `Get-DevModuleRoot`, `Remove-DevModuleRoot` | Register the directories that are scanned, for example `C:\code`. |
| `Get-DevModule [-Name] [-Root] [-Exclude] [-MaxDepth]` | List the modules found below the roots, with version, container and status. |
| `Get-DevModulePath [-Scope Process\|User\|Machine]` | List `PSModulePath` entries; `DevRoot` flags those below a registered root. |
| `Add-DevModulePath`, `Remove-DevModulePath` | Add or remove entries. `-Path` accepts a container, a module folder or a module file. |
| `Sync-DevModulePath [-Scope] [-Prune] [-Prepend]` | Put every discovered container on `PSModulePath` and report `Added`, `Present` or `Removed`. |

All changing commands support `-WhatIf` and `-Confirm`.

## Module layout

A module folder is a directory `<Name>` containing `<Name>.psd1` or `<Name>.psm1`, or a versioned
`<Name>/<Version>` directory. `PSModulePath` must contain its parent, the *container*: for
`C:\code\GitHub.PoSh\FrenchExDev2.GitHub.PoSh`, the entry is `C:\code\GitHub.PoSh`. The scan stops at
module folders, never follows junctions or symbolic links, and skips directory names matching the
exclusion patterns (default `.*`, `artifacts`, `bin`, `obj`, `node_modules`, `packages`, `TestResults`)
up to `MaxDepth` (default 6) levels below each root.

## Scopes

- `Process` (default) changes `$env:PSModulePath` of the current session only.
- `User` (Windows) writes `HKCU\Environment\PSModulePath`, keeps its value kind (`REG_EXPAND_SZ`
  entries such as `%USERPROFILE%\...` stay unexpanded), broadcasts the change, and applies it to the
  current session as well. Processes already running, including a VS Code window and its terminals,
  keep their old environment until restarted.
- `Machine` is read-only here.

`-Prepend` puts new entries first so working copies win over installed copies of the same module.
`-Prune` removes only entries below a registered root that no longer hold a discovered module.

## Configuration

`%APPDATA%\FrenchExDev2\PoSh.PoSh\config.json` (`$XDG_CONFIG_HOME` or `~/.config` elsewhere), or the
file named by `$env:POSH_POSH_CONFIG`:

```json
{
  "Roots": ["C:\\code"],
  "Exclude": [".*", "artifacts", "bin", "obj", "node_modules", "packages", "TestResults"],
  "MaxDepth": 6
}
```

Edit `Exclude` and `MaxDepth` directly in the file; roots are managed by the `*-DevModuleRoot` commands.

## Typical use

```powershell
Import-Module C:\code\PoSh.PoSh\FrenchExDev2.PoSh.PoSh
Add-DevModuleRoot C:\code
Sync-DevModulePath -Scope User -Prune   # persistent; also adds C:\code\PoSh.PoSh itself
Get-DevModule
```

Alternative without persistent changes, in `$PROFILE`:

```powershell
Import-Module C:\code\PoSh.PoSh\FrenchExDev2.PoSh.PoSh
Sync-DevModulePath | Out-Null
```
