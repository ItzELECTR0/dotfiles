# # >>> unsnooze >>>
function Start-OpenCode {
    if ($env:UNSNOOZE_ACTIVE -eq '1' -or
        -not (Test-Path '/usr/lib/node_modules/unsnooze/bin/unsnooze.js')) {
        & (Get-Command opencode -CommandType Application | Select-Object -First 1).Source @args
        return $LASTEXITCODE
    }

    unsnooze _run opencode @args
}

function Start-Claude {
    if ($env:UNSNOOZE_ACTIVE -eq '1' -or
        -not (Test-Path '/usr/lib/node_modules/unsnooze/bin/unsnooze.js')) {
        & (Get-Command claude -CommandType Application | Select-Object -First 1).Source @args
        return $LASTEXITCODE
    }

    unsnooze _run claude @args
}

function Start-Codex {
    if ($env:UNSNOOZE_ACTIVE -eq '1' -or
        -not (Test-Path '/usr/lib/node_modules/unsnooze/bin/unsnooze.js')) {
        & (Get-Command codex -CommandType Application | Select-Object -First 1).Source @args
        return $LASTEXITCODE
    }

    unsnooze _run codex @args
}

function Start-Gemini {
    if ($env:UNSNOOZE_ACTIVE -eq '1' -or
        -not (Test-Path '/usr/lib/node_modules/unsnooze/bin/unsnooze.js')) {
        & (Get-Command agy -CommandType Application | Select-Object -First 1).Source @args
        return $LASTEXITCODE
    }

    unsnooze _run agy @args
}

function Start-Grok {
    if ($env:UNSNOOZE_ACTIVE -eq '1' -or
        -not (Test-Path '/usr/lib/node_modules/unsnooze/bin/unsnooze.js')) {
        & (Get-Command grok -CommandType Application | Select-Object -First 1).Source @args
        return $LASTEXITCODE
    }

    unsnooze _run grok @args
}
# <<< unsnooze <<<

Export-ModuleMember -Function *