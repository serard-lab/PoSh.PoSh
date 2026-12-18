# Path normalization, module-folder recognition and PSModulePath storage.

$script:PathComparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
# Registry sub-keys are script variables so tests can redirect the User scope to a scratch key.
$script:UserEnvironmentKey = 'Environment'
$script:MachineEnvironmentKey = 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'

function ConvertTo-PoShFullPath {
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)
    $expanded = [Environment]::ExpandEnvironmentVariables($Path.Trim())
    $provider = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($expanded)
    [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($provider))
}

# Comparable form of a raw PSModulePath entry; malformed entries are kept verbatim.
function Get-PoShEntryKey {
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Entry)
    try { ConvertTo-PoShFullPath -Path $Entry } catch { $Entry }
}

function Test-PoShSamePath {
    param([string]$Left, [string]$Right)
    [string]::Equals($Left, $Right, $script:PathComparison)
}

function Test-PoShPathIn {
    param([string]$Path, [string[]]$Set)
    foreach ($item in $Set) {
        if (Test-PoShSamePath $Path $item) { return $true }
    }
    $false
}

function Test-PoShPathUnder {
    param([string]$Path, [string]$Root)
    if (Test-PoShSamePath $Path $Root) { return $true }
    $prefix = $Root.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $Path.StartsWith($prefix, $script:PathComparison)
}

# Recognizes <Name>/<Name>.psd1|.psm1 and the versioned <Name>/<Version>/<Name>.psd1|.psm1 layout.
function Get-PoShModuleFolder {
    param([Parameter(Mandatory)][string]$Directory)
    $leaf = [IO.Path]::GetFileName($Directory)
    $parent = [IO.Path]::GetDirectoryName($Directory)
    if (-not $leaf -or -not $parent) { return }
    $candidates = @(@{ Name = $leaf; Container = $parent })
    $version = $null
    if ([version]::TryParse($leaf, [ref]$version)) {
        $candidates += @{ Name = [IO.Path]::GetFileName($parent); Container = [IO.Path]::GetDirectoryName($parent) }
    }
    foreach ($candidate in $candidates) {
        if (-not $candidate.Name -or -not $candidate.Container) { continue }
        foreach ($extension in @('.psd1', '.psm1')) {
            $file = [IO.Path]::Combine($Directory, $candidate.Name + $extension)
            if ([IO.File]::Exists($file)) {
                return [pscustomobject]@{
                    Name = $candidate.Name
                    ModuleBase = $Directory
                    ModuleFile = $file
                    ContainerPath = $candidate.Container
                }
            }
        }
    }
}

# Turns a module folder, a module file or a container into the directory PSModulePath needs.
function Resolve-PoShModuleContainer {
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path, [switch]$AllowMissing)
    $full = ConvertTo-PoShFullPath -Path $Path
    if ([IO.File]::Exists($full)) { $full = [IO.Path]::GetDirectoryName($full) }
    if (-not [IO.Directory]::Exists($full)) {
        if ($AllowMissing) { return $full }
        Write-Error -Message "Directory not found: '$full'." -Category ObjectNotFound -TargetObject $Path
        return
    }
    $module = Get-PoShModuleFolder -Directory $full
    if ($module) { return $module.ContainerPath }
    $full
}

function Test-PoShContainerHasModule {
    param([Parameter(Mandatory)][string]$Container)
    foreach ($module in @(Find-PoShModuleFolder -Root $Container -MaxDepth 2)) {
        if (Test-PoShSamePath $module.ContainerPath $Container) { return $true }
    }
    $false
}

function Split-PoShModulePath {
    [OutputType([string])]
    param([AllowEmptyString()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return }
    foreach ($part in $Value.Split([IO.Path]::PathSeparator)) {
        $trimmed = $part.Trim()
        if ($trimmed) { $trimmed }
    }
}

function Assert-PoShPersistentScope {
    param([Parameter(Mandatory)][string]$Scope)
    if (-not $IsWindows) {
        throw [PlatformNotSupportedException]::new("The $Scope PSModulePath scope is only supported on Windows. Call Sync-DevModulePath from your profile instead.")
    }
}

function Open-PoShEnvironmentKey {
    param([Parameter(Mandatory)][ValidateSet('User', 'Machine')][string]$Scope, [switch]$Writable)
    if ($Scope -eq 'Machine') {
        return [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($script:MachineEnvironmentKey, [bool]$Writable)
    }
    if ($Writable) { return [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($script:UserEnvironmentKey, $true) }
    [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:UserEnvironmentKey)
}

# Raw value: persistent scopes keep %VARIABLE% references unexpanded.
function Get-PoShModulePathValue {
    [OutputType([string])]
    param([Parameter(Mandatory)][ValidateSet('Process', 'User', 'Machine')][string]$Scope)
    if ($Scope -eq 'Process') { return [string]$env:PSModulePath }
    Assert-PoShPersistentScope -Scope $Scope
    $key = Open-PoShEnvironmentKey -Scope $Scope
    if (-not $key) { return '' }
    try {
        [string]$key.GetValue('PSModulePath', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    }
    finally { $key.Dispose() }
}

function Set-PoShModulePathValue {
    param(
        [Parameter(Mandatory)][ValidateSet('Process', 'User')][string]$Scope,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Value
    )
    if ($Scope -eq 'Process') {
        $env:PSModulePath = $Value
        return
    }
    Assert-PoShPersistentScope -Scope $Scope
    $key = Open-PoShEnvironmentKey -Scope $Scope -Writable
    try {
        if ([string]::IsNullOrEmpty($Value)) {
            $key.DeleteValue('PSModulePath', $false)
        }
        else {
            # Preserve REG_EXPAND_SZ so existing %USERPROFILE%-style entries keep expanding.
            $kind = [Microsoft.Win32.RegistryValueKind]::String
            if ($key.GetValueNames() -contains 'PSModulePath') { $kind = $key.GetValueKind('PSModulePath') }
            elseif ($Value.Contains('%')) { $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString }
            $key.SetValue('PSModulePath', $Value, $kind)
        }
    }
    finally { $key.Dispose() }
    if ($script:UserEnvironmentKey -eq 'Environment') { Send-PoShEnvironmentChange }
}

# Tells Explorer (and the processes it starts later) that the user environment changed.
function Send-PoShEnvironmentChange {
    if (-not ('FrenchExDev2.PoSh.NativeMethods' -as [type])) {
        Add-Type -Namespace FrenchExDev2.PoSh -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
    }
    $result = [UIntPtr]::Zero
    # HWND_BROADCAST, WM_SETTINGCHANGE, SMTO_ABORTIFHUNG, 5 s.
    [void][FrenchExDev2.PoSh.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)
}

# Applies additions and removals; the User scope is mirrored into the current process.
function Update-PoShModulePath {
    param(
        [Parameter(Mandatory)][ValidateSet('Process', 'User')][string]$Scope,
        [string[]]$Add = @(),
        [string[]]$Remove = @(),
        [switch]$Prepend
    )
    $targets = if ($Scope -eq 'User') { @('User', 'Process') } else { @('Process') }
    foreach ($target in $targets) {
        $kept = [Collections.Generic.List[string]]::new()
        $keys = [Collections.Generic.List[string]]::new()
        $changed = $false
        foreach ($entry in @(Split-PoShModulePath (Get-PoShModulePathValue -Scope $target))) {
            $key = Get-PoShEntryKey -Entry $entry
            if (Test-PoShPathIn $key $Remove) { $changed = $true; continue }
            $kept.Add($entry)
            $keys.Add($key)
        }
        $missing = [Collections.Generic.List[string]]::new()
        foreach ($path in $Add) {
            if ((Test-PoShPathIn $path $keys) -or (Test-PoShPathIn $path $missing)) { continue }
            $missing.Add($path)
        }
        if ($missing.Count -gt 0) {
            $changed = $true
            if ($Prepend) { $kept.InsertRange(0, $missing) } else { $kept.AddRange($missing) }
        }
        if ($changed) {
            Set-PoShModulePathValue -Scope $target -Value ($kept -join [IO.Path]::PathSeparator)
        }
    }
}

function New-PoShModulePathChange {
    param([string]$Scope, [string]$Path, [string]$Action)
    [pscustomobject]@{
        PSTypeName = 'FrenchExDev2.PoSh.ModulePathChange'
        Action = $Action
        Scope = $Scope
        Path = $Path
    }
}
