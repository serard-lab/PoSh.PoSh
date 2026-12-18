# Public commands that read and change PSModulePath.

function Get-DevModulePath {
    <#
    .SYNOPSIS
    Lists PSModulePath entries of a scope, flagging those below a registered development root.
    .EXAMPLE
    Get-DevModulePath -Scope User
    #>
    [CmdletBinding()]
    [OutputType('FrenchExDev2.PoSh.ModulePathEntry')]
    param(
        [Parameter(Position = 0)]
        [ValidateSet('Process', 'User', 'Machine')]
        [string]$Scope = 'Process'
    )
    $roots = @(Get-PoShRootPath)
    foreach ($entry in @(Split-PoShModulePath (Get-PoShModulePathValue -Scope $Scope))) {
        $path = Get-PoShEntryKey -Entry $entry
        $devRoot = $null
        foreach ($root in $roots) {
            if (Test-PoShPathUnder $path $root) { $devRoot = $root; break }
        }
        [pscustomobject]@{
            PSTypeName = 'FrenchExDev2.PoSh.ModulePathEntry'
            Scope = $Scope
            Path = $path
            Exists = [IO.Directory]::Exists($path)
            DevRoot = $devRoot
            Value = $entry
        }
    }
}

function Add-DevModulePath {
    <#
    .SYNOPSIS
    Adds module containers to PSModulePath.
    .DESCRIPTION
    -Path accepts the container itself, a module folder or a module file: a module folder resolves to
    its parent, which is what PSModulePath needs. Process changes the current session only; User also
    persists the entry in the Windows user environment, for processes started afterwards.
    .EXAMPLE
    Add-DevModulePath C:\code\GitHub.PoSh
    .EXAMPLE
    Get-DevModule FrenchExDev2.QuietCli.* | Add-DevModulePath -Scope User -Prepend
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('FrenchExDev2.PoSh.ModulePathChange')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('ContainerPath', 'FullName')]
        [string[]]$Path,
        [ValidateSet('Process', 'User')]
        [string]$Scope = 'Process',
        # Put new entries first so they win over installed copies of the same modules.
        [switch]$Prepend,
        [switch]$PassThru
    )
    begin {
        if ($Scope -ne 'Process') { Assert-PoShPersistentScope -Scope $Scope }
        $present = @(Get-DevModulePath -Scope $Scope | ForEach-Object { $_.Path })
        $add = [Collections.Generic.List[string]]::new()
        $changes = [Collections.Generic.List[object]]::new()
    }
    process {
        foreach ($item in $Path) {
            $container = Resolve-PoShModuleContainer -Path $item
            if (-not $container -or (Test-PoShPathIn $container $add)) { continue }
            if (Test-PoShPathIn $container $present) {
                Write-Verbose "'$container' is already on PSModulePath ($Scope)."
                $changes.Add((New-PoShModulePathChange -Scope $Scope -Path $container -Action 'Present'))
                continue
            }
            if (-not (Test-PoShContainerHasModule -Container $container)) {
                Write-Warning "'$container' contains no PowerShell module folder."
            }
            if ($PSCmdlet.ShouldProcess($container, "Add to PSModulePath ($Scope)")) {
                $add.Add($container)
                $changes.Add((New-PoShModulePathChange -Scope $Scope -Path $container -Action 'Added'))
            }
        }
    }
    end {
        if ($add.Count -gt 0) { Update-PoShModulePath -Scope $Scope -Add $add -Prepend:$Prepend }
        if ($PassThru) { $changes }
    }
}

function Remove-DevModulePath {
    <#
    .SYNOPSIS
    Removes entries from PSModulePath (the User scope also updates the current session).
    .EXAMPLE
    Get-DevModulePath -Scope User | Where-Object { -not $_.Exists } | Remove-DevModulePath -Scope User
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('FrenchExDev2.PoSh.ModulePathChange')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('ContainerPath', 'FullName')]
        [string[]]$Path,
        [ValidateSet('Process', 'User')]
        [string]$Scope = 'Process',
        [switch]$PassThru
    )
    begin {
        if ($Scope -ne 'Process') { Assert-PoShPersistentScope -Scope $Scope }
        $present = @(Get-DevModulePath -Scope $Scope | ForEach-Object { $_.Path })
        $remove = [Collections.Generic.List[string]]::new()
        $changes = [Collections.Generic.List[object]]::new()
    }
    process {
        foreach ($item in $Path) {
            $container = Resolve-PoShModuleContainer -Path $item -AllowMissing
            if (Test-PoShPathIn $container $remove) { continue }
            if (-not (Test-PoShPathIn $container $present)) {
                Write-Verbose "'$container' is not on PSModulePath ($Scope)."
                $changes.Add((New-PoShModulePathChange -Scope $Scope -Path $container -Action 'Absent'))
                continue
            }
            if ($PSCmdlet.ShouldProcess($container, "Remove from PSModulePath ($Scope)")) {
                $remove.Add($container)
                $changes.Add((New-PoShModulePathChange -Scope $Scope -Path $container -Action 'Removed'))
            }
        }
    }
    end {
        if ($remove.Count -gt 0) { Update-PoShModulePath -Scope $Scope -Remove $remove }
        if ($PassThru) { $changes }
    }
}

function Sync-DevModulePath {
    <#
    .SYNOPSIS
    Puts the container of every module found under the registered roots on PSModulePath.
    .DESCRIPTION
    Reports one change per container: Added, Present or, with -Prune, Removed. -Prune removes the
    entries below a registered root that no longer hold a discovered module; entries outside the roots
    are never touched. A module found in several containers raises a warning: the first container on
    PSModulePath wins at Import-Module time.
    .EXAMPLE
    Sync-DevModulePath -Scope User -Prune
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType('FrenchExDev2.PoSh.ModulePathChange')]
    param(
        [ValidateSet('Process', 'User')]
        [string]$Scope = 'Process',
        [switch]$Prune,
        [switch]$Prepend
    )
    if ($Scope -ne 'Process') { Assert-PoShPersistentScope -Scope $Scope }
    if (-not (Read-PoShConfig).Roots) {
        Write-Warning 'No development root is registered. Use Add-DevModuleRoot first.'
        return
    }
    $modules = @(Get-DevModule)
    foreach ($group in @($modules | Group-Object Name)) {
        $locations = @($group.Group | ForEach-Object { $_.ContainerPath } | Sort-Object -Unique)
        if ($locations.Count -gt 1) {
            Write-Warning "Module '$($group.Name)' exists in several containers: $($locations -join ', ')."
        }
    }
    $containers = [Collections.Generic.List[string]]::new()
    foreach ($module in $modules) {
        if (-not (Test-PoShPathIn $module.ContainerPath $containers)) { $containers.Add($module.ContainerPath) }
    }
    $entries = @(Get-DevModulePath -Scope $Scope)
    $present = @($entries | ForEach-Object { $_.Path })
    $add = [Collections.Generic.List[string]]::new()
    $remove = [Collections.Generic.List[string]]::new()
    $changes = [Collections.Generic.List[object]]::new()
    foreach ($container in $containers) {
        if (Test-PoShPathIn $container $present) {
            $changes.Add((New-PoShModulePathChange -Scope $Scope -Path $container -Action 'Present'))
        }
        elseif ($PSCmdlet.ShouldProcess($container, "Add to PSModulePath ($Scope)")) {
            $add.Add($container)
            $changes.Add((New-PoShModulePathChange -Scope $Scope -Path $container -Action 'Added'))
        }
    }
    if ($Prune) {
        foreach ($entry in $entries) {
            if (-not $entry.DevRoot -or (Test-PoShPathIn $entry.Path $containers) -or (Test-PoShPathIn $entry.Path $remove)) { continue }
            if ($PSCmdlet.ShouldProcess($entry.Path, "Remove from PSModulePath ($Scope)")) {
                $remove.Add($entry.Path)
                $changes.Add((New-PoShModulePathChange -Scope $Scope -Path $entry.Path -Action 'Removed'))
            }
        }
    }
    if ($add.Count -gt 0 -or $remove.Count -gt 0) {
        Update-PoShModulePath -Scope $Scope -Add $add -Remove $remove -Prepend:$Prepend
    }
    $changes
}
