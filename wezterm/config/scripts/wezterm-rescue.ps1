<#
.SYNOPSIS
Detecta e resgata tabs do mux do WezTerm com layout corrompido (panes com centenas de colunas/linhas).

.DESCRIPTION
Funciona pelo CLI, entao serve quando o GUI esta congelado. Para cada tab suspeita com 2+ panes,
mantem o 1o pane e move os demais para tabs proprias (mesma janela e workspace), sem matar processos.
Por padrao so lista o que faria (dry-run). Use -Apply para executar.

.EXAMPLE
.\wezterm-rescue.ps1            # dry-run
.\wezterm-rescue.ps1 -Apply     # resgata
#>
param(
    [switch]$Apply,
    [int]$MaxCols = 300,   # extensao maxima plausivel de uma tab (sua tela cheia: ~238)
    [int]$MaxRows = 100,   # idem para linhas (sua tela cheia: ~65)
    [int]$TimeoutSec = 15
)

# Roda o wezterm cli com timeout, para nao travar se o mux estiver pendurado
function Invoke-Wez {
    param([string[]]$WezArgs)
    $job = Start-Job -ScriptBlock { param($a) & wezterm cli --prefer-mux @a 2>&1 } -ArgumentList (, $WezArgs)
    if (-not (Wait-Job $job -Timeout $TimeoutSec)) {
        Stop-Job $job
        Remove-Job $job -Force
        throw "wezterm cli nao respondeu em ${TimeoutSec}s (mux travado?): $($WezArgs -join ' ')"
    }
    $out = Receive-Job $job
    Remove-Job $job -Force
    $out
}

$panes = (Invoke-Wez @('list', '--format', 'json')) -join "`n" | ConvertFrom-Json
$achou = $false

foreach ($tab in ($panes | Group-Object tab_id)) {
    $ps = @($tab.Group)
    $cols = ($ps | ForEach-Object { $_.left_col + $_.size.cols } | Measure-Object -Maximum).Maximum
    $rows = ($ps | ForEach-Object { $_.top_row + $_.size.rows } | Measure-Object -Maximum).Maximum
    if ($cols -le $MaxCols -and $rows -le $MaxRows) { continue }

    $achou = $true
    Write-Host "Tab $($tab.Name) [$($ps[0].workspace)]: extensao ${cols}x${rows} (limite ${MaxCols}x${MaxRows}), $($ps.Count) pane(s)" -ForegroundColor Yellow

    if ($ps.Count -lt 2) {
        Write-Host '  1 pane so, nada a mover. Abra o GUI para ele redimensionar.'
        continue
    }

    foreach ($p in ($ps | Select-Object -Skip 1)) {
        if ($Apply) {
            Invoke-Wez @('move-pane-to-new-tab', '--pane-id', "$($p.pane_id)") | Out-Null
            Write-Host "  movido pane $($p.pane_id) ($($p.title))" -ForegroundColor Green
        }
        else {
            Write-Host "  [dry-run] moveria pane $($p.pane_id) ($($p.title))"
        }
    }
}

if (-not $achou) {
    Write-Host 'Nenhuma tab com layout suspeito.'
}
elseif (-not $Apply) {
    Write-Host "`nDry-run. Rode com -Apply para executar."
}
