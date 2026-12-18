# PoSh.PoSh

Tooling for developing PowerShell modules locally.

- [`FrenchExDev2.PoSh.PoSh`](FrenchExDev2.PoSh.PoSh/README.md): discovers the modules under
  development (for example everything below `C:\code`) and adds their containers to `PSModulePath`.
- `tests/`: Pester 6+ suite. Run `scripts/Invoke-Tests.ps1`. The `Pester tests` workflow runs it on
  Windows and Ubuntu with a pinned Pester version and uploads JUnit results.

```powershell
Import-Module C:\code\PoSh.PoSh\FrenchExDev2.PoSh.PoSh
Add-DevModuleRoot C:\code
Sync-DevModulePath -Scope User -Prune
```
