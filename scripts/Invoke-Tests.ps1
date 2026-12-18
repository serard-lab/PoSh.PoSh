#requires -Version 7.6
<#
.SYNOPSIS
Runs the Pester suite of FrenchExDev2.PoSh.PoSh.
.DESCRIPTION
Tests use a temporary directory tree, a temporary configuration file and, on Windows, a scratch
registry key under HKCU\Software\FrenchExDev2.PoSh.PoSh.Tests. The real user environment is never
written.
#>
[CmdletBinding()]
param([ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic')][string]$Verbosity = 'Detailed')
$ErrorActionPreference = 'Stop'
Import-Module Pester -MinimumVersion 5.5 -ErrorAction Stop
$configuration = New-PesterConfiguration
$configuration.Run.Path = Join-Path (Split-Path $PSScriptRoot -Parent) 'tests'
$configuration.Run.Exit = $true
$configuration.Output.Verbosity = $Verbosity
Invoke-Pester -Configuration $configuration
