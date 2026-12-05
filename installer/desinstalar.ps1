# FINAL FANTASY VII Remaster PT-BR - desinstalador.
# Remove tudo o que o instalador colocou (lista em ff7\workingdir\lumen_remaster.json),
# devolve arquivos que ele tinha substituido e, se voce quiser, desfaz a traducao.
# Seus saves da versao Remaster (ff7\workingdir\save) NAO sao apagados.
param([string]$Pasta, [switch]$ManterTraducao)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here 'comum.ps1')

$game = if ($Pasta) { $Pasta } else { Find-Game }
if (-not (Test-GameFolder $game)) {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Escolha a pasta '$gameName'"
    if ($dlg.ShowDialog() -ne 'OK') { exit 1 }
    $game = $dlg.SelectedPath
}
if (Test-GameRunning) { Write-Host 'Feche o jogo antes.' -ForegroundColor Red; exit 1 }
$m = Read-Manifest $game
$n = 0
foreach ($rel in $m.files) {
    $p = Join-Path $game $rel
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; $n++ }
}
Write-Host "Arquivos removidos: $n"
$bakRoot = Join-Path $game 'backup_lumen_remaster'
foreach ($rel in $m.backups) {
    $b = Join-Path $bakRoot $rel
    if (Test-Path -LiteralPath $b) { Copy-Item -LiteralPath $b -Destination (Join-Path $game $rel) -Force; Write-Host "  restaurado: $rel" }
}
$wd = Get-WorkingDir $game
# arquivos que o FFNx e o jogo criam ao rodar (log e cache de shaders); saves ficam
foreach ($f in @('FFNx.log', 'APP.LOG') + @(Get-ChildItem -LiteralPath $wd -Filter '*.p' -File | ForEach-Object Name)) {
    Remove-Item -LiteralPath (Join-Path $wd $f) -Force -ErrorAction SilentlyContinue
}
# pastas que ficaram vazias
Get-ChildItem -LiteralPath $wd -Recurse -Directory | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object {
    if (-not (Get-ChildItem -LiteralPath $_.FullName -Force)) { Remove-Item -LiteralPath $_.FullName -Force }
}
Remove-Item -LiteralPath (Join-Path $wd $manifestName) -Force -ErrorAction SilentlyContinue
if (Test-Path $bakRoot) { Remove-Item -LiteralPath $bakRoot -Recurse -Force }
$lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'FINAL FANTASY VII Remaster PT-BR.lnk'
if (Test-Path $lnk) { Remove-Item $lnk -Force }

if (-not $ManterTraducao) {
    $backup = Join-Path $game 'backup_traducao_ptbr'
    if (Test-Path $backup) {
        $r = Read-Host 'Remover tambem a traducao PT-BR e voltar o jogo para o ingles? (s/n)'
        if ($r -match '^[sS]') {
            Get-ChildItem -Path $backup -Recurse -File | ForEach-Object {
                $rel = $_.FullName.Substring($backup.Length + 1)
                Copy-Item $_.FullName (Join-Path $game $rel) -Force
                Write-Host "  restaurado: $rel"
            }
        }
    }
}
Write-Host 'Remaster removido. O jogo original da Steam nao foi alterado.' -ForegroundColor Green
