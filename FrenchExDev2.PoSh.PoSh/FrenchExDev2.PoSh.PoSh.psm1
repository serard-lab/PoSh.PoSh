#requires -Version 7.6
Set-StrictMode -Version Latest
foreach ($source in @('Paths', 'Config', 'Discovery', 'ModulePath')) {
    . (Join-Path $PSScriptRoot "src/$source.ps1")
}

Update-TypeData -TypeName 'FrenchExDev2.PoSh.DevModule' -DefaultDisplayPropertySet Name, Version, OnPSModulePath, ContainerPath -Force
Update-TypeData -TypeName 'FrenchExDev2.PoSh.ModulePathEntry' -DefaultDisplayPropertySet Exists, DevRoot, Path -Force
$ExecutionContext.SessionState.Module.OnRemove = {
    foreach ($type in @('FrenchExDev2.PoSh.DevModule', 'FrenchExDev2.PoSh.ModulePathEntry')) {
        Remove-TypeData -TypeName $type -ErrorAction SilentlyContinue
    }
}

Export-ModuleMember -Function @(
    'Get-DevModuleRoot', 'Add-DevModuleRoot', 'Remove-DevModuleRoot',
    'Get-DevModule',
    'Get-DevModulePath', 'Add-DevModulePath', 'Remove-DevModulePath', 'Sync-DevModulePath'
)
