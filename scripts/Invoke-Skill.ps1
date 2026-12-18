<#
.SYNOPSIS
PowerShell runner for standalone skill repository sql-zero-downtime-schema-migrations.
#>
[CmdletBinding()]
param(
    [ValidateSet('Info', 'Checklist', 'Template', 'Validate', 'InstallLocal')]
    [string]$Mode = 'Info',
    [string]$Path = '',
    [string]$TargetDir = '.agents/skills/sql-zero-downtime-schema-migrations'
)

$ErrorActionPreference = 'Stop'
$SkillId = '054'
$SkillSlug = 'sql-zero-downtime-schema-migrations'
$RepoUrl = 'https://github.com/vbc-official/sql-zero-downtime-schema-migrations.git'

$RequiredInputs = @(
    @{ Field = 'Target Schema Change'; Detail = 'Current DDL and desired final DDL (column add/drop/rename/type change).' },
    @{ Field = 'Table Size & Write Rate'; Detail = 'Row count, disk size, and peak TPS/QPS on the target table.' },
    @{ Field = 'Deployment Model'; Detail = 'Rolling deploy window, N-1 code compatibility duration, and migration runner.' },
    @{ Field = 'RDBMS Version'; Detail = 'PostgreSQL (e.g., 14/15/16) or MySQL 8.0 (INSTANT/INPLACE algorithm support).' }
)
$Checklist = @(
    'Multi-phase migration plan (Expand, Backfill, Validate, Switch, Contract) with rollback path at each gate.',
    'Lock-timeout-guarded DDL scripts using CONCURRENTLY and NOT VALID patterns.',
    'Idempotent, keyset-paginated backfill script with lag/throttling controls.',
    'Post-switch verification checklist before dropping legacy columns.'
)

switch ($Mode) {
    'Info' {
        [PSCustomObject]@{
            Id = $SkillId
            Slug = $SkillSlug
            Title = 'Zero-Downtime Expand-and-Contract Database Schema Migrations'
            Category = 'Database & SQL Engineering'
            RequiredInputs = $RequiredInputs.Count
            ChecklistItems = $Checklist.Count
            CloneCommand = "git clone $RepoUrl $TargetDir"
        } | Format-List
    }
    'Checklist' {
        for ($i = 0; $i -lt $Checklist.Count; $i++) {
            Write-Output ("{0}. [ ] {1}" -f ($i + 1), $Checklist[$i])
        }
    }
    'Template' {
        $outPath = if ($Path) { $Path } else { "$SkillSlug-input.json" }
        $tpl = [ordered]@{}
        foreach ($item in $RequiredInputs) { $tpl[$item.Field] = '' }
        $tpl | ConvertTo-Json -Depth 4 | Set-Content -Path $outPath -Encoding UTF8
        Write-Output "Created template at $outPath"
    }
    'Validate' {
        if (-not $Path -or -not (Test-Path $Path)) { throw "Provide an existing JSON file via -Path." }
        $payload = Get-Content -Path $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        $missing = @()
        $present = @()
        foreach ($item in $RequiredInputs) {
            $f = $item.Field
            $val = $payload.$f
            if ($null -eq $val -or [string]::IsNullOrWhiteSpace([string]$val)) { $missing += $f } else { $present += $f }
        }
        [PSCustomObject]@{ Skill = $SkillSlug; Ready = ($missing.Count -eq 0); Present = $present; Missing = $missing } | ConvertTo-Json -Depth 4
        if ($missing.Count -gt 0) { exit 2 }
    }
    'InstallLocal' {
        git clone $RepoUrl $TargetDir
    }
}
