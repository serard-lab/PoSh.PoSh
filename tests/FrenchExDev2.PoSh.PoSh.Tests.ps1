#requires -Version 7.6
#requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '6.0' }

BeforeAll {
    $script:ModuleName = 'FrenchExDev2.PoSh.PoSh'
    Import-Module (Join-Path $PSScriptRoot "../$script:ModuleName/$script:ModuleName.psd1") -Force

    function New-TestModule {
        param([string]$Directory, [string]$Name, [string]$Version = '1.0.0', [switch]$ScriptOnly)
        New-Item -ItemType Directory -Path $Directory -Force | Out-Null
        if ($ScriptOnly) {
            Set-Content -LiteralPath (Join-Path $Directory "$Name.psm1") -Value 'function Get-Nothing {}'
            return
        }
        Set-Content -LiteralPath (Join-Path $Directory "$Name.psd1") -Value "@{ ModuleVersion = '$Version'; GUID = '$([guid]::NewGuid())' }"
    }

    $script:Root = Join-Path $TestDrive 'code'
    $script:ContainerA = Join-Path $Root 'RepoA'
    $script:ContainerB = Join-Path $Root 'RepoB/src/Core/src'
    $script:ContainerV = Join-Path $Root 'RepoV'
    $script:ContainerS = Join-Path $Root 'RepoS'
    New-TestModule (Join-Path $ContainerA 'Test.A.PoSh') 'Test.A.PoSh' '1.2.0'
    New-TestModule (Join-Path $ContainerB 'Test.B.PoSh') 'Test.B.PoSh' '0.2.0'
    New-TestModule (Join-Path $ContainerV 'Test.V.PoSh/2.0.0') 'Test.V.PoSh' '2.0.0'
    New-TestModule (Join-Path $ContainerS 'Test.S.PoSh') 'Test.S.PoSh' -ScriptOnly
    New-TestModule (Join-Path $Root 'RepoB/.cache/Test.Hidden.PoSh') 'Test.Hidden.PoSh'
    New-TestModule (Join-Path $ContainerA 'artifacts/Test.A.PoSh') 'Test.A.PoSh' '9.9.9'
    New-TestModule (Join-Path $ContainerA 'Test.A.PoSh/fixtures/Test.Nested.PoSh') 'Test.Nested.PoSh'
    New-Item -ItemType Directory -Path (Join-Path $Root 'Empty/docs') -Force | Out-Null
    $script:Outside = Join-Path $TestDrive 'outside'
    New-TestModule (Join-Path $Outside 'Test.Out.PoSh') 'Test.Out.PoSh'

    $script:SavedConfig = $env:POSH_POSH_CONFIG
    $env:POSH_POSH_CONFIG = Join-Path $TestDrive 'config/config.json'
    $script:SavedModulePath = $env:PSModulePath
}

AfterAll {
    $env:POSH_POSH_CONFIG = $script:SavedConfig
    $env:PSModulePath = $script:SavedModulePath
    Remove-Module $script:ModuleName -Force -ErrorAction SilentlyContinue
}

Describe 'Development roots' {
    BeforeEach { Remove-Item -LiteralPath $env:POSH_POSH_CONFIG -ErrorAction SilentlyContinue }

    It 'registers a normalized root once and persists it' {
        Add-DevModuleRoot "$Root/"
        Add-DevModuleRoot $Root
        $roots = @(Get-DevModuleRoot)
        $roots.Count | Should -Be 1
        $roots[0].Path | Should -Be ([IO.Path]::GetFullPath($Root))
        $roots[0].Exists | Should -BeTrue
        (Get-Content -Raw $env:POSH_POSH_CONFIG | ConvertFrom-Json).Roots | Should -Be @([IO.Path]::GetFullPath($Root))
    }

    It 'rejects a missing directory' {
        { Add-DevModuleRoot (Join-Path $TestDrive 'missing') -ErrorAction Stop } | Should -Throw '*Directory not found*'
        @(Get-DevModuleRoot).Count | Should -Be 0
    }

    It 'honours WhatIf and unregisters roots' {
        Add-DevModuleRoot $Root -WhatIf
        @(Get-DevModuleRoot).Count | Should -Be 0
        Add-DevModuleRoot $Root, $Outside
        Remove-DevModuleRoot $Outside
        @(Get-DevModuleRoot).Path | Should -Be @([IO.Path]::GetFullPath($Root))
    }
}

Describe 'Get-DevModule' {
    BeforeAll {
        Remove-Item -LiteralPath $env:POSH_POSH_CONFIG -ErrorAction SilentlyContinue
        Add-DevModuleRoot $Root
        $script:Found = @(Get-DevModule)
    }

    It 'finds plain, nested, versioned and script modules' {
        $Found.Name | Should -Be @('Test.A.PoSh', 'Test.B.PoSh', 'Test.S.PoSh', 'Test.V.PoSh')
    }

    It 'reports the container PSModulePath needs and the manifest version' {
        $a = $Found | Where-Object Name -EQ 'Test.A.PoSh'
        $a.ContainerPath | Should -Be ([IO.Path]::GetFullPath($ContainerA))
        $a.Version | Should -Be ([version]'1.2.0')
        ($Found | Where-Object Name -EQ 'Test.B.PoSh').ContainerPath | Should -Be ([IO.Path]::GetFullPath($ContainerB))
        ($Found | Where-Object Name -EQ 'Test.V.PoSh').ContainerPath | Should -Be ([IO.Path]::GetFullPath($ContainerV))
        ($Found | Where-Object Name -EQ 'Test.S.PoSh').Version | Should -BeNullOrEmpty
    }

    It 'skips excluded directories and never descends into a module folder' {
        $Found.Name | Should -Not -Contain 'Test.Hidden.PoSh'
        $Found.Name | Should -Not -Contain 'Test.Nested.PoSh'
        @($Found | Where-Object Name -EQ 'Test.A.PoSh').Count | Should -Be 1
    }

    It 'filters by name and accepts an explicit root' {
        (Get-DevModule 'Test.B*').Name | Should -Be 'Test.B.PoSh'
        (Get-DevModule -Root $Outside).Name | Should -Be 'Test.Out.PoSh'
        @(Get-DevModule -Exclude @() -Root $ContainerA).Name | Should -Contain 'Test.A.PoSh'
    }
}

Describe 'Process scope' {
    BeforeAll {
        Remove-Item -LiteralPath $env:POSH_POSH_CONFIG -ErrorAction SilentlyContinue
        Add-DevModuleRoot $Root
    }
    BeforeEach { $env:PSModulePath = $script:SavedModulePath }

    It 'adds the container of a module folder once and makes the module importable by name' {
        $first = Add-DevModulePath (Join-Path $ContainerA 'Test.A.PoSh') -PassThru
        $second = Add-DevModulePath $ContainerA -PassThru
        $first.Action | Should -Be 'Added'
        $second.Action | Should -Be 'Present'
        @(Get-DevModulePath | Where-Object Path -EQ ([IO.Path]::GetFullPath($ContainerA))).Count | Should -Be 1
        (Get-Module -ListAvailable Test.A.PoSh).ModuleBase | Should -Contain ([IO.Path]::GetFullPath((Join-Path $ContainerA 'Test.A.PoSh')))
    }

    It 'appends by default and prepends on request' {
        Add-DevModulePath $ContainerA
        Add-DevModulePath $ContainerB -Prepend
        $entries = @(Get-DevModulePath)
        $entries[0].Path | Should -Be ([IO.Path]::GetFullPath($ContainerB))
        $entries[-1].Path | Should -Be ([IO.Path]::GetFullPath($ContainerA))
        $entries[0].DevRoot | Should -Be ([IO.Path]::GetFullPath($Root))
    }

    It 'leaves PSModulePath unchanged with WhatIf' {
        Add-DevModulePath $ContainerA -WhatIf
        $env:PSModulePath | Should -Be $script:SavedModulePath
    }

    It 'warns when a directory holds no module' {
        Add-DevModulePath (Join-Path $Root 'Empty') -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings | Should -BeLike '*contains no PowerShell module folder*'
    }

    It 'accepts Get-DevModule output from the pipeline' {
        $changes = Get-DevModule | Add-DevModulePath -PassThru
        $changes.Action | Should -Be @('Added', 'Added', 'Added', 'Added')
    }

    It 'removes entries, including missing directories' {
        $ghost = Join-Path $TestDrive 'ghost'
        $env:PSModulePath = $script:SavedModulePath + [IO.Path]::PathSeparator + $ghost
        Add-DevModulePath $ContainerA
        Remove-DevModulePath $ContainerA, $ghost
        $env:PSModulePath | Should -Be $script:SavedModulePath
    }

    It 'syncs every container, then prunes stale entries below the roots only' {
        $stale = Join-Path $Root 'Empty'
        $env:PSModulePath = ($script:SavedModulePath, $stale, $Outside) -join [IO.Path]::PathSeparator
        $changes = @(Sync-DevModulePath -Prune)
        @($changes | Where-Object Action -EQ 'Added').Count | Should -Be 4
        ($changes | Where-Object Action -EQ 'Removed').Path | Should -Be ([IO.Path]::GetFullPath($stale))
        $paths = @(Get-DevModulePath).Path
        $paths | Should -Not -Contain ([IO.Path]::GetFullPath($stale))
        $paths | Should -Contain ([IO.Path]::GetFullPath($Outside))
        @(Sync-DevModulePath).Action | Should -Be @('Present', 'Present', 'Present', 'Present')
    }

    It 'warns about a module present in several containers' {
        $copy = Join-Path $Root 'RepoCopy'
        New-TestModule (Join-Path $copy 'Test.A.PoSh') 'Test.A.PoSh'
        try {
            $null = Sync-DevModulePath -WarningVariable warnings -WarningAction SilentlyContinue
            $warnings | Should -BeLike "*'Test.A.PoSh' exists in several containers*"
        }
        finally { Remove-Item -LiteralPath $copy -Recurse -Force }
    }
}

Describe 'User scope' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:TestKey = 'Software\FrenchExDev2.PoSh.PoSh.Tests\Environment'
        InModuleScope $ModuleName -Parameters @{ Key = $TestKey } { param($Key) $script:UserEnvironmentKey = $Key }
        function Get-TestValue {
            $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($TestKey)
            if (-not $key) { return $null }
            try {
                if ($key.GetValueNames() -notcontains 'PSModulePath') { return $null }
                [pscustomobject]@{
                    Value = $key.GetValue('PSModulePath', $null, 'DoNotExpandEnvironmentNames')
                    Kind = $key.GetValueKind('PSModulePath')
                }
            }
            finally { $key.Dispose() }
        }
    }
    BeforeEach {
        $env:PSModulePath = $script:SavedModulePath
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree('Software\FrenchExDev2.PoSh.PoSh.Tests', $false)
    }
    AfterAll {
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree('Software\FrenchExDev2.PoSh.PoSh.Tests', $false)
        InModuleScope $ModuleName { $script:UserEnvironmentKey = 'Environment' }
    }

    It 'persists the entry and mirrors it into the current process' {
        Add-DevModulePath $ContainerA -Scope User
        (Get-TestValue).Value | Should -Be ([IO.Path]::GetFullPath($ContainerA))
        @(Get-DevModulePath).Path | Should -Contain ([IO.Path]::GetFullPath($ContainerA))
        @(Get-DevModulePath -Scope User).Path | Should -Be @([IO.Path]::GetFullPath($ContainerA))
    }

    It 'keeps REG_EXPAND_SZ and unexpanded entries' {
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($TestKey)
        $key.SetValue('PSModulePath', '%USERPROFILE%\Modules', 'ExpandString')
        $key.Dispose()
        Add-DevModulePath $ContainerB -Scope User
        $stored = Get-TestValue
        $stored.Kind | Should -Be 'ExpandString'
        $stored.Value | Should -Be ('%USERPROFILE%\Modules;' + [IO.Path]::GetFullPath($ContainerB))
        $entry = @(Get-DevModulePath -Scope User)[0]
        $entry.Value | Should -Be '%USERPROFILE%\Modules'
        $entry.Path | Should -Be (Join-Path $env:USERPROFILE 'Modules')
    }

    It 'removes the value when the last entry goes away' {
        Add-DevModulePath $ContainerA -Scope User
        Remove-DevModulePath $ContainerA -Scope User
        Get-TestValue | Should -BeNullOrEmpty
        @(Get-DevModulePath).Path | Should -Not -Contain ([IO.Path]::GetFullPath($ContainerA))
    }

    It 'syncs and prunes the user scope' {
        Remove-Item -LiteralPath $env:POSH_POSH_CONFIG -ErrorAction SilentlyContinue
        Add-DevModuleRoot $Root
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($TestKey)
        $key.SetValue('PSModulePath', (Join-Path $Root 'Empty'), 'String')
        $key.Dispose()
        $changes = @(Sync-DevModulePath -Scope User -Prune)
        @($changes | Where-Object Action -EQ 'Added').Count | Should -Be 4
        @($changes | Where-Object Action -EQ 'Removed').Count | Should -Be 1
        @(Get-DevModulePath -Scope User).Count | Should -Be 4
    }
}
