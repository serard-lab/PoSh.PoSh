# PoSh.PoSh

- `FrenchExDev2.PoSh.PoSh` manages the PSModulePath entries of modules under development. No dependency.
- Use PowerShell Core 7.6+. All text is UTF-8/LF. Code, comments and documentation are English.
- Import must remain inert. Only Add/Remove/Sync commands and `*-DevModuleRoot` write, always through ShouldProcess and .NET APIs (no nested cmdlets that would re-prompt under `-Confirm`).
- Run `scripts/Invoke-Tests.ps1`. Tests use `$TestDrive`, `$env:POSH_POSH_CONFIG` and the scratch key `HKCU\Software\FrenchExDev2.PoSh.PoSh.Tests`; they never write the real user environment or configuration.
- `src/Discovery.ps1` walks thousands of directories: keep its loop free of per-directory cmdlet or function calls.
