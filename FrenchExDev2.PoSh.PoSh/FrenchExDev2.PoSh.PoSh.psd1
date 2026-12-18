@{
    RootModule = 'FrenchExDev2.PoSh.PoSh.psm1'
    ModuleVersion = '0.1.0'
    GUID = '3f6c2a8e-9b41-4d7e-a5c3-71e0d2b94f18'
    Author = 'Stéphane Erard'
    Description = 'Discover the PowerShell modules under development and manage their PSModulePath entries.'
    PowerShellVersion = '7.6'
    CompatiblePSEditions = @('Core')
    FunctionsToExport = @(
        'Get-DevModuleRoot', 'Add-DevModuleRoot', 'Remove-DevModuleRoot',
        'Get-DevModule',
        'Get-DevModulePath', 'Add-DevModulePath', 'Remove-DevModulePath', 'Sync-DevModulePath'
    )
    CmdletsToExport = @()
    AliasesToExport = @()
    VariablesToExport = @()
    PrivateData = @{ PSData = @{ Prerelease = 'preview'; Tags = @('PSModulePath', 'Development', 'Modules') } }
}
