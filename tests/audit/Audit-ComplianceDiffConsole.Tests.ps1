#Requires -Version 5.1
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 Ousman Dorley. See LICENSE at the repository root.
<#
    FieldOps Pro - Phase 7, Stream 7.2 (7.2-D1, 7.2-D2 for the compliance diff)

    Audit: the compliance-diff console speaks the operator's language, and the
    bundle carries nothing it does not use.

    WHY THIS EXISTS

    Running v0.6.0 from a stick showed a French launcher handing over to an
    English compliance-diff engine. The bundle already held 90 translated
    complianceDiff keys; nothing read them. Parity tests passed throughout,
    because two files agreeing with each other says nothing about whether
    either is read.

    Both directions are asserted, deliberately:

      ORPHANS    a complianceDiff key that Invoke-ComplianceDiff.ps1 never
                 reads is translation paid for and never delivered.
      UNROUTED   a console string in Invoke-ComplianceDiff.ps1 that does not
                 come from the bundle is what a French technician sees in
                 English.

    Fixing one direction lets the gap reopen from the other.

    Two further checks keep the routing honest:

      - every key the script asks for exists in BOTH bundles, so a typo cannot
        fall back silently to the English default in a French run;
      - every English default in the script equals en.json, so the text a
        broken bundle falls back to is the text the bundle would have given.

    HOW "UNROUTED" IS DECIDED

    From the AST, not by regex over lines. For every Write-Host, Write-Step,
    Write-Section, Write-Category and Read-Host call, each string literal
    inside it is examined unless it sits inside an L call. A literal holding
    two consecutive words of four or more letters is prose a person reads.

    Allowed, by name rather than by pattern:
      - the locale-load failure warning, which is English because the bundle
        could not be loaded;
      - command lines the operator is told to type, which are syntax.
#>

BeforeAll {
    # tests/audit/<file> -> tests/audit -> tests -> <repo>
    $script:RepoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $script:Script   = Join-Path $script:RepoRoot 'SCRIPTS\Core\Invoke-ComplianceDiff.ps1'
    $script:LangDir  = Join-Path $script:RepoRoot 'CONFIG\lang'
    $script:Prefix   = 'complianceDiff.'

    function Get-SectionMap {
        param([string]$Locale)
        $path = Join-Path $script:LangDir "$Locale.json"
        $json = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        $map  = @{}
        foreach ($p in $json.complianceDiff.PSObject.Properties) {
            $map[$script:Prefix + $p.Name] = [string]$p.Value
        }
        return $map
    }

    $script:En = Get-SectionMap -Locale 'en'
    $script:Fr = Get-SectionMap -Locale 'fr'

    $tokens = $null; $errors = $null
    $script:Ast = [System.Management.Automation.Language.Parser]::ParseFile(
        $script:Script, [ref]$tokens, [ref]$errors)
    $script:ParseErrors = @($errors)

    # Every L call: key and English default, both string literals by convention.
    $script:Calls = @()
    $lAsts = $script:Ast.FindAll({
        param($n)
        $n -is [System.Management.Automation.Language.CommandAst] -and
        $n.GetCommandName() -eq 'L'
    }, $true)
    foreach ($c in $lAsts) {
        $el = $c.CommandElements
        $key = if ($el.Count -ge 2 -and $el[1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $el[1].Value } else { $null }
        $def = if ($el.Count -ge 3 -and $el[2] -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $el[2].Value } else { $null }
        $script:Calls += [PSCustomObject]@{
            Key = $key; Default = $def; Line = $c.Extent.StartLineNumber
        }
    }

    function Test-InsideL {
        param($Node)
        $p = $Node.Parent
        while ($p) {
            if ($p -is [System.Management.Automation.Language.CommandAst] -and $p.GetCommandName() -eq 'L') { return $true }
            $p = $p.Parent
        }
        return $false
    }
}

Describe 'Compliance-diff console routes through the bundle (7.2-D1, 7.2-D2)' -Tag 'Slow' {

    It 'the script parses' {
        $script:ParseErrors.Count | Should -Be 0
    }

    It 'reads its text through L, with a literal key and default on every call' {
        $script:Calls.Count | Should -BeGreaterThan 100
        $bad = @($script:Calls | Where-Object { -not $_.Key -or $null -eq $_.Default } |
                 ForEach-Object { "line $($_.Line)" })
        $bad | Should -BeNullOrEmpty -Because "a computed key cannot be audited: $($bad -join ', ')"
    }

    It 'asks only for complianceDiff keys' {
        $foreign = @($script:Calls | Where-Object { $_.Key -notlike "$($script:Prefix)*" } |
                     ForEach-Object { "$($_.Key) (line $($_.Line))" })
        $foreign | Should -BeNullOrEmpty
    }

    It 'every key it asks for exists in both bundles' {
        $missing = @()
        foreach ($k in ($script:Calls.Key | Sort-Object -Unique)) {
            if (-not $script:En.ContainsKey($k)) { $missing += "en:$k" }
            if (-not $script:Fr.ContainsKey($k)) { $missing += "fr:$k" }
        }
        $missing | Should -BeNullOrEmpty -Because "a missing key falls back to English in a French run: $($missing -join ', ')"
    }

    It 'every English default equals en.json, so a broken bundle changes nothing' {
        $drift = @($script:Calls | Where-Object { $script:En.ContainsKey($_.Key) -and $script:En[$_.Key] -cne $_.Default } |
                   ForEach-Object { "$($_.Key) (line $($_.Line))" })
        $drift | Should -BeNullOrEmpty -Because "default and en.json disagree: $($drift -join ', ')"
    }

    It 'no complianceDiff key is orphaned' {
        $read    = @($script:Calls.Key | Sort-Object -Unique)
        $orphans = @($script:En.Keys | Where-Object { $read -notcontains $_ } | Sort-Object)
        $orphans | Should -BeNullOrEmpty -Because "translated and never displayed: $($orphans -join ', ')"
    }

    It 'no console string bypasses the bundle' {
        $outputCommands = @('Write-Host', 'Write-Step', 'Write-Section', 'Write-Category', 'Read-Host')
        $allowed = @(
            '  [WARN] Locale module unavailable, using English: $_'
        )
        $prose = '\b[A-Za-z]{4,}\s+[A-Za-z]{4,}\b'

        $cmds = $script:Ast.FindAll({
            param($n)
            $n -is [System.Management.Automation.Language.CommandAst] -and
            $outputCommands -contains $n.GetCommandName()
        }, $true)

        $unrouted = @()
        foreach ($cmd in $cmds) {
            # Skip the helper definitions' own bodies: Write-Step passes $M on.
            $strings = $cmd.FindAll({
                param($n)
                $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -or
                $n -is [System.Management.Automation.Language.ExpandableStringExpressionAst]
            }, $true)
            foreach ($s in $strings) {
                if (Test-InsideL $s) { continue }
                $text = $s.Value
                if ($allowed -contains $text) { continue }
                if ($text -match 'Invoke-ComplianceDiff\.ps1') { continue }   # a command to type
                # Expanded subexpressions are data, not prose.
                $static = $text -replace '\$\([^)]*\)', '' -replace '\$[A-Za-z_:]+', ''
                if ($static -match $prose) {
                    $unrouted += ("line {0}: {1}" -f $s.Extent.StartLineNumber, $text)
                }
            }
        }

        if ($unrouted.Count -gt 0) {
            Write-Host '  Console text not routed through the bundle:'
            $unrouted | Sort-Object -Unique | ForEach-Object { Write-Host "    $_" }
        }
        $unrouted.Count | Should -Be 0
    }

    It 'the French bundle is actually French for this tool' {
        # The keys shipped in v0.6.0 were ASCII French with every accent
        # stripped. A bundle that says "Instantane enregistre" passes parity
        # and still reads as broken. At least half the values carry an accent.
        $accented = @($script:Fr.Values | Where-Object { $_ -match '[\u00C0-\u00FF]' }).Count
        $accented | Should -BeGreaterThan ([int]($script:Fr.Count / 2))
    }
}
