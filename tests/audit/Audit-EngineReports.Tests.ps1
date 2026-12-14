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

Describe 'Every report prints the product version, not a number of its own (7.0-D2)' -Tag 'Slow' -ForEach @(
    @{ Rel = 'SCRIPTS\Security\Invoke-SecurityScan.ps1' }
    @{ Rel = 'SCRIPTS\Core\Invoke-FieldOps.ps1' }
    @{ Rel = 'SCRIPTS\Deployment\Invoke-AzureADJoin.ps1' }
    @{ Rel = 'SCRIPTS\Deployment\Invoke-SoftwareDeploy.ps1' }
    @{ Rel = 'SCRIPTS\Diagnostics\Invoke-DiskAnalysis.ps1' }
    @{ Rel = 'SCRIPTS\Core\Invoke-AutoFix.ps1' }
    @{ Rel = 'SCRIPTS\Reporting\New-IncidentReport.ps1' }
    @{ Rel = 'SCRIPTS\Core\Invoke-Dashboard.ps1' }
    @{ Rel = 'SCRIPTS\Core\Invoke-Playbook.ps1' }
    @{ Rel = 'SCRIPTS\Core\Invoke-FleetReport.ps1' }
    @{ Rel = 'SCRIPTS\Core\Invoke-ComplianceDiff.ps1' }
) {
    # v0.10.0 still printed v1.0, v2.0, v2.1, v3.0, v3.2 and v4.0 across these
    # reports while the product was 0.10.0: a reader could not tell which
    # build had produced the page.
    BeforeAll {
        $script:Src  = Get-Src $Rel
        $script:Html = [regex]::Match($script:Src, '(?s)<!DOCTYPE html>.*?</html>').Value
    }
    It '<Rel> reads CONFIG\version.json' {
        $script:Src | Should -Match 'version\.json'
    }
    It '<Rel> prints no version literal in its report' {
        $script:Html | Should -Not -BeNullOrEmpty
        $script:Html | Should -Not -Match '\bv\d+\.\d+'
    }
    It '<Rel> assigns no version literal to a displayed version' {
        $script:Src | Should -Not -Match "(?m)^\`$VERSION\s*=\s*'\d"
    }
}

Describe 'The master report claims no AI it does not use' -Tag 'Slow' {
    # Invoke-FieldOps calls no AI provider: its insights are fixed rules on
    # each engine's score. v0.10.0 titled the page "AI-powered" anyway.
    BeforeAll { $script:Src = Get-Src 'SCRIPTS\Core\Invoke-FieldOps.ps1' }
    It 'does not call the AI client' {
        $script:Src | Should -Not -Match 'FieldOps-AIClient|Invoke-AI'
    }
    It 'does not call itself AI-powered or show AI insights' {
        $script:Src | Should -Not -Match 'AI-POWERED|AI Insights'
    }
}
