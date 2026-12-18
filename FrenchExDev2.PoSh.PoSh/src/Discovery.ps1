# Discovery of module folders below the development roots.

function Test-PoShExcluded {
    param([string]$Name, [string[]]$Exclude)
    foreach ($pattern in $Exclude) {
        if ($Name -like $pattern) { return $true }
    }
    $false
}

# Depth-first walk that stops at module folders and never follows junctions or symbolic links.
function Find-PoShModuleFolder {
    param(
        [Parameter(Mandatory)][string]$Root,
        [string[]]$Exclude = @(),
        [int]$MaxDepth = 6
    )
    # Hot loop: thousands of directories, so no per-directory cmdlet or function call unless it may be a module.
    $patterns = @($Exclude | ForEach-Object { [WildcardPattern]::new($_, [Management.Automation.WildcardOptions]::IgnoreCase) })
    $pending = [Collections.Generic.Stack[object]]::new()
    $pending.Push(@($Root, 0))
    while ($pending.Count -gt 0) {
        $directory, $depth = $pending.Pop()
        $leaf = [IO.Path]::GetFileName($directory)
        $version = $null
        if ([IO.File]::Exists([IO.Path]::Combine($directory, "$leaf.psd1")) -or
            [IO.File]::Exists([IO.Path]::Combine($directory, "$leaf.psm1")) -or
            [version]::TryParse($leaf, [ref]$version)) {
            $module = Get-PoShModuleFolder -Directory $directory
            if ($module) {
                $module
                continue
            }
        }
        if ($depth -ge $MaxDepth) { continue }
        try { $children = [IO.DirectoryInfo]::new($directory).GetDirectories() }
        catch {
            Write-Verbose "Skipping '$directory': $($_.Exception.Message)"
            continue
        }
        foreach ($child in $children) {
            if ($child.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) { continue }
            $excluded = $false
            foreach ($pattern in $patterns) {
                if ($pattern.IsMatch($child.Name)) { $excluded = $true; break }
            }
            if (-not $excluded) { $pending.Push(@($child.FullName, ($depth + 1))) }
        }
    }
}

function Read-PoShModuleVersion {
    param([Parameter(Mandatory)][string]$ModuleFile)
    $result = @{ Version = $null; Prerelease = $null }
    if (-not $ModuleFile.EndsWith('.psd1', [StringComparison]::OrdinalIgnoreCase)) { return $result }
    try {
        $data = Import-PowerShellDataFile -LiteralPath $ModuleFile -ErrorAction Stop
        if ($data.ContainsKey('ModuleVersion')) { $result.Version = [version]$data['ModuleVersion'] }
        $private = $data['PrivateData']
        if ($private -is [hashtable] -and $private['PSData'] -is [hashtable]) {
            $result.Prerelease = $private['PSData']['Prerelease']
        }
    }
    catch { Write-Verbose "Cannot read '$ModuleFile': $($_.Exception.Message)" }
    $result
}

function Get-DevModule {
    <#
    .SYNOPSIS
    Discovers the modules under the registered development roots (or -Root).
    .DESCRIPTION
    A module folder is a directory <Name> that contains <Name>.psd1 or <Name>.psm1, or a versioned
    <Name>/<Version> directory. Its ContainerPath is the directory that PSModulePath must contain.
    Directory names matching -Exclude are skipped; the walk never descends into a module folder.
    .EXAMPLE
    Get-DevModule FrenchExDev2.*
    .EXAMPLE
    Get-DevModule | Add-DevModulePath -Scope User
    #>
    [CmdletBinding()]
    [OutputType('FrenchExDev2.PoSh.DevModule')]
    param(
        [Parameter(Position = 0)]
        [SupportsWildcards()]
        [string[]]$Name = @('*'),
        [string[]]$Root,
        [string[]]$Exclude,
        [ValidateRange(0, 64)]
        [int]$MaxDepth
    )
    $config = Read-PoShConfig
    if (-not $PSBoundParameters.ContainsKey('Root')) { $Root = $config.Roots }
    if (-not $PSBoundParameters.ContainsKey('Exclude')) { $Exclude = $config.Exclude }
    if (-not $PSBoundParameters.ContainsKey('MaxDepth')) { $MaxDepth = $config.MaxDepth }
    if (-not $Root) {
        Write-Warning 'No development root is registered. Use Add-DevModuleRoot or pass -Root.'
        return
    }
    $onPath = @(Get-DevModulePath -Scope Process | ForEach-Object { $_.Path })
    $loaded = @(Get-Module)
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::FromComparison($script:PathComparison))
    $modules = foreach ($item in $Root) {
        $rootPath = ConvertTo-PoShFullPath -Path $item
        if (-not [IO.Directory]::Exists($rootPath)) {
            Write-Warning "Development root not found: '$rootPath'."
            continue
        }
        foreach ($folder in @(Find-PoShModuleFolder -Root $rootPath -Exclude $Exclude -MaxDepth $MaxDepth)) {
            if (-not $seen.Add($folder.ModuleFile)) { continue }
            if (-not (Test-PoShExcluded -Name $folder.Name -Exclude $Name)) { continue }
            $version = Read-PoShModuleVersion -ModuleFile $folder.ModuleFile
            [pscustomobject]@{
                PSTypeName = 'FrenchExDev2.PoSh.DevModule'
                Name = $folder.Name
                Version = $version.Version
                Prerelease = $version.Prerelease
                OnPSModulePath = Test-PoShPathIn $folder.ContainerPath $onPath
                Loaded = [bool]($loaded | Where-Object { Test-PoShSamePath $_.ModuleBase $folder.ModuleBase })
                ContainerPath = $folder.ContainerPath
                ModuleBase = $folder.ModuleBase
                ModuleFile = $folder.ModuleFile
                Root = $rootPath
            }
        }
    }
    $modules | Sort-Object Name, Version
}
