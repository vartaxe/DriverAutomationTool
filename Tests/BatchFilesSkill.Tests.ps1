BeforeAll {
    $script:SkillPath = Join-Path $PSScriptRoot '..\.github\skills\batch-files\SKILL.md'
    $script:SkillContent = Get-Content -LiteralPath $script:SkillPath -Raw
    $script:BatchExample = [regex]::Match(
        $script:SkillContent,
        '(?s)### Standard Script Structure.*?```bat\r?\n(.*?)\r?\n```'
    ).Groups[1].Value

    function Invoke-BatchFilesSkillExample {
        param(
            [Parameter(Mandatory)]
            [AllowEmptyString()]
            [string]$Arguments
        )

        $batchPath = Join-Path $PSScriptRoot ("batch-files-skill-{0}.cmd" -f [guid]::NewGuid().ToString('N'))
        $runnerPath = Join-Path $PSScriptRoot ("batch-files-runner-{0}.cmd" -f [guid]::NewGuid().ToString('N'))
        try {
            $batch = [regex]::Replace($script:BatchExample, "`r\n|`r|`n", "`r`n")
            [IO.File]::WriteAllText($batchPath, $batch, [Text.Encoding]::ASCII)
            $runner = @(
                '@echo off'
                'setlocal DisableDelayedExpansion'
                'set "USERNAME=expanded"'
                'set "_BATCH_FILES_TARGET=C:\%%USERNAME%%"'
                ('"{0}" {1}' -f $batchPath, $Arguments)
                'exit /b %ERRORLEVEL%'
            )
            [IO.File]::WriteAllLines($runnerPath, $runner, [Text.Encoding]::ASCII)
            $previousErrorActionPreference = $ErrorActionPreference
            try {
                $ErrorActionPreference = 'Continue'
                $output = @(& $env:ComSpec /d /c $runnerPath 2>&1 | ForEach-Object { "$_" })
                $exitCode = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $previousErrorActionPreference
            }
            [pscustomobject]@{
                Output = $output -join "`n"
                ExitCode = $exitCode
            }
        } finally {
            foreach ($path in $batchPath, $runnerPath) {
                if (Test-Path -LiteralPath $path) {
                    Remove-Item -LiteralPath $path -Force
                }
            }
        }
    }
}

Describe 'Batch files skill example argument handling' {
    It 'preserves literal percent expressions and keeps documented exit codes' {
        $literalTarget = Invoke-BatchFilesSkillExample -Arguments '--target "%_BATCH_FILES_TARGET%"'
        $literalTarget.ExitCode | Should -Be 0
        $literalTarget.Output | Should -Match 'Processing: "C:\\%USERNAME%"'

        $help = Invoke-BatchFilesSkillExample -Arguments '--help'
        $help.ExitCode | Should -Be 0
        $help.Output | Should -Match 'Usage: .* --target'

        $missingTarget = Invoke-BatchFilesSkillExample -Arguments ''
        $missingTarget.ExitCode | Should -Be 1
        $missingTarget.Output | Should -Match 'ERROR: --target is required'

        $missingValue = Invoke-BatchFilesSkillExample -Arguments '--target'
        $missingValue.ExitCode | Should -Be 2
        $missingValue.Output | Should -Match 'ERROR: --target requires a value'
    }
}