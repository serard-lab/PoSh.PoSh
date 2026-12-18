#requires -Version 7.6
<#
.SYNOPSIS
Runs the Pester suite of FrenchExDev2.PoSh.PoSh.
.DESCRIPTION
Tests use a temporary directory tree, a temporary configuration file and, on Windows, a scratch
registry key under HKCU\Software\FrenchExDev2.PoSh.PoSh.Tests. The real user environment is never
written. The process exits with the number of failed tests.
.PARAMETER PesterVersion
Exact Pester version to load (CI pins it); by default the newest installed version >= 6.0.
.PARAMETER ResultPath
Optional JUnit XML report path.
#>
[CmdletBinding()]
param(
    [ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')][string]$Verbosity = 'Detailed',
    [version]$PesterVersion,
    [string]$ResultPath
)
$ErrorActionPreference = 'Stop'
$pester = @{ Name = 'Pester'; ErrorAction = 'Stop' }
if ($PesterVersion) { $pester.RequiredVersion = $PesterVersion } else { $pester.MinimumVersion = '6.0' }
Import-Module @pester
$configuration = New-PesterConfiguration
$configuration.Run.Path = Join-Path (Split-Path $PSScriptRoot -Parent) 'tests'
$configuration.Run.Exit = $true
$configuration.Output.Verbosity = $Verbosity
if ($ResultPath) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($ResultPath)))
    $configuration.TestResult.Enabled = $true
    $configuration.TestResult.OutputFormat = 'JUnitXml'
    $configuration.TestResult.OutputPath = $ResultPath
}
Invoke-Pester -Configuration $configuration
