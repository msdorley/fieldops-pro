#Requires -Version 5.1
<#
    FieldOps Pro - continuous validation

    Audit: what the v0.7.0 stick run found in the engine reports and the
    NetRepair fix menu stays fixed.

    - A fix ran after an answer that looked empty: keys typed while the
      previous fix was running were read as the next choice. The menu now
      empties the console buffer before every prompt, and a fix runs only on
      an explicit yes (Y, YES, O, OUI).
    - The reports showed three different versions (v1.0, v2.0, and the
      product's). The product version has one source, CONFIG\version.json
      (Phase 7, 7.0-D2), and the reports read it.
    - The reports were English whatever the operator's language: the page
      now declares and uses the console language.
#>

BeforeAll {
    $script:RepoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    function Get-Src([string]$Rel) { Get-Content -LiteralPath (Join-Path $script:RepoRoot $Rel) -Raw }
}

Describe 'NetRepair runs a fix only on what is typed at the prompt' -Tag 'Slow' {

    BeforeAll { $script:Nr = Get-Src 'SCRIPTS\Network\Invoke-NetRepair.ps1' }

    It 'empties the console input buffer before reading an answer' {
        $script:Nr | Should -Match ([regex]::Escape('$Host.UI.RawUI.FlushInputBuffer()'))
    }

    It 'reads the choice and the confirmation through that helper, not Read-Host directly' {
        $script:Nr | Should -Match ([regex]::Escape("`$choice = Read-MenuAnswer"))
        $script:Nr | Should -Match ([regex]::Escape("`$cf=Read-MenuAnswer"))
    }

    It 'treats an empty answer as leaving the menu' {
        $script:Nr | Should -Match ([regex]::Escape("`$ct -eq ''"))
    }

    It 'runs a fix only on an explicit yes' {
        $script:Nr | Should -Match ([regex]::Escape("@('Y','YES','O','OUI') -contains `$cf.ToUpper()"))
        $script:Nr | Should -Not -Match ([regex]::Escape("-match '^[YyOo]'"))
    }
}

Describe 'Engine reports show the product version from version.json (7.0-D2)' -Tag 'Slow' -ForEach @(
    @{ Rel = 'SCRIPTS\Diagnostics\Invoke-PCHealth.ps1' }
    @{ Rel = 'SCRIPTS\Network\Invoke-NetRepair.ps1' }
) {
    BeforeAll {
        $script:Src  = Get-Src $Rel
        $script:Html = [regex]::Match($script:Src, '(?s)<!DOCTYPE html>.*?</html>').Value
    }

    It '<Rel> has an HTML report' {
        $script:Html | Should -Not -BeNullOrEmpty
    }

    It '<Rel> reads CONFIG\version.json' {
        $script:Src | Should -Match 'version\.json'
    }

    It '<Rel> prints no version literal in its report' {
        $script:Html | Should -Not -Match '\bv\d+\.\d+'
    }

    It '<Rel> declares the report language instead of lang="en"' {
        $script:Html | Should -Not -Match 'lang="en"'
    }
}
