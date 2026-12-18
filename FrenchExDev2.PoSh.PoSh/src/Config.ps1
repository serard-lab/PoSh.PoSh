# Persistent configuration: the development roots that are scanned for modules.

$script:DefaultExclude = @('.*', 'artifacts', 'bin', 'obj', 'node_modules', 'packages', 'TestResults')
$script:DefaultMaxDepth = 6

function Get-PoShConfigPath {
    [OutputType([string])]
    param()
    if ($env:POSH_POSH_CONFIG) { return $env:POSH_POSH_CONFIG }
    $base = if ($IsWindows) { [Environment]::GetFolderPath('ApplicationData') }
    elseif ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME }
    else { Join-Path $HOME '.config' }
    Join-Path $base 'FrenchExDev2/PoSh.PoSh/config.json'
}

function Read-PoShConfig {
    $config = [ordered]@{ Roots = @(); Exclude = $script:DefaultExclude; MaxDepth = $script:DefaultMaxDepth }
    $path = Get-PoShConfigPath
    if ([IO.File]::Exists($path)) {
        $text = [IO.File]::ReadAllText($path)
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            $data = $text | ConvertFrom-Json -AsHashtable -ErrorAction Stop
            foreach ($name in @($config.Keys)) {
                if ($data.ContainsKey($name) -and $null -ne $data[$name]) { $config[$name] = $data[$name] }
            }
        }
    }
    $config.Roots = @($config.Roots | ForEach-Object { [string]$_ })
    $config.Exclude = @($config.Exclude | ForEach-Object { [string]$_ })
    $config.MaxDepth = [int]$config.MaxDepth
    $config
}

function Write-PoShConfig {
    param([Parameter(Mandatory)][Collections.IDictionary]$Config)
    $path = Get-PoShConfigPath
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    $json = [ordered]@{
        Roots = @($Config.Roots)
        Exclude = @($Config.Exclude)
        MaxDepth = [int]$Config.MaxDepth
    } | ConvertTo-Json -Depth 3
    [IO.File]::WriteAllText($path, ($json -replace "`r`n", "`n") + "`n", [Text.UTF8Encoding]::new($false))
}

function Get-PoShRootPath {
    [OutputType([string])]
    param()
    foreach ($root in (Read-PoShConfig).Roots) { Get-PoShEntryKey -Entry $root }
}

function Get-DevModuleRoot {
    <#
    .SYNOPSIS
    Lists the registered development roots scanned for modules.
    #>
    [CmdletBinding()]
    [OutputType('FrenchExDev2.PoSh.DevModuleRoot')]
    param()
    foreach ($root in @(Get-PoShRootPath)) {
        [pscustomobject]@{
            PSTypeName = 'FrenchExDev2.PoSh.DevModuleRoot'
            Path = $root
            Exists = [IO.Directory]::Exists($root)
        }
    }
}

function Add-DevModuleRoot {
    <#
    .SYNOPSIS
    Registers directories (for example C:\code) under which development modules are discovered.
    .EXAMPLE
    Add-DevModuleRoot C:\code
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$Path
    )
    begin {
        $config = Read-PoShConfig
        $roots = @($config.Roots | ForEach-Object { Get-PoShEntryKey -Entry $_ })
        $changed = $false
    }
    process {
        foreach ($item in $Path) {
            $full = ConvertTo-PoShFullPath -Path $item
            if (-not [IO.Directory]::Exists($full)) {
                Write-Error -Message "Directory not found: '$full'." -Category ObjectNotFound -TargetObject $item
                continue
            }
            if (Test-PoShPathIn $full $roots) {
                Write-Verbose "'$full' is already a registered root."
                continue
            }
            if ($PSCmdlet.ShouldProcess($full, 'Register development module root')) {
                $config.Roots = @($config.Roots) + $full
                $roots += $full
                $changed = $true
            }
        }
    }
    end {
        if ($changed) { Write-PoShConfig -Config $config }
    }
}

function Remove-DevModuleRoot {
    <#
    .SYNOPSIS
    Unregisters development roots. PSModulePath entries are left untouched: remove them first with
    Get-DevModulePath | Where-Object DevRoot -eq <root> | Remove-DevModulePath.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$Path
    )
    begin {
        $config = Read-PoShConfig
        $changed = $false
    }
    process {
        foreach ($item in $Path) {
            $full = ConvertTo-PoShFullPath -Path $item
            $matching = @($config.Roots | Where-Object { Test-PoShSamePath (Get-PoShEntryKey -Entry $_) $full })
            if ($matching.Count -eq 0) {
                Write-Verbose "'$full' is not a registered root."
                continue
            }
            if ($PSCmdlet.ShouldProcess($full, 'Unregister development module root')) {
                $config.Roots = @($config.Roots | Where-Object { -not (Test-PoShSamePath (Get-PoShEntryKey -Entry $_) $full) })
                $changed = $true
            }
        }
    }
    end {
        if ($changed) { Write-PoShConfig -Config $config }
    }
}
