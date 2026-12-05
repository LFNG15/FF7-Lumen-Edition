# FINAL FANTASY VII Remaster PT-BR - Lumen Connection
# Instalador de um clique para o FINAL FANTASY VII da Steam (relancamento 2026, app 3837340).
# Nenhum arquivo do jogo vem no pacote: tudo e aplicado sobre a sua propria instalacao.
param([string]$Pasta, [switch]$SemJanela)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here 'comum.ps1')
$Versao = (Get-Content (Join-Path $here 'VERSAO.txt') -ErrorAction SilentlyContinue | Select-Object -First 1)
if (-not $Versao) { $Versao = 'dev' }

# ------------------------------------------------------------------ etapas
function Install-Traducao([string]$game, [scriptblock]$log) {
    if (-not ('Ff7Patch' -as [type])) { Add-Type -Path (Join-Path $here 'Ff7Patch.cs') }
    $patches = [Ff7Patch]::Load((Join-Path $here 'traducao.ptbr'))
    $backup = Join-Path $game 'backup_traducao_ptbr'
    $plan = @()
    foreach ($f in $patches) {
        $rel = $f.Rel.Replace('/', '\')
        $dst = Join-Path $game $rel
        $bak = Join-Path $backup $rel
        if (-not (Test-Path $dst)) { throw "Arquivo do jogo nao encontrado: $rel" }
        $cur = [IO.File]::ReadAllBytes($dst)
        $sha = [Ff7Patch]::Sha1($cur)
        if ($sha -eq $f.DstSha) { & $log "  ja traduzido: $rel"; continue }
        if ($sha -eq $f.SrcSha) { $plan += , @($f, $dst, $bak, $cur); continue }
        if (Test-Path $bak) {
            $old = [IO.File]::ReadAllBytes($bak)
            if ([Ff7Patch]::Sha1($old) -eq $f.SrcSha) { $plan += , @($f, $dst, $bak, $old); continue }
        }
        throw "O arquivo $rel nao e o original esperado (outra versao do jogo ou outro mod). Use 'Verificar integridade dos arquivos' na Steam e tente de novo."
    }
    foreach ($item in $plan) {
        $f, $dst, $bak, $src = $item
        $rel = $f.Rel.Replace('/', '\')
        & $log "  traduzindo: $rel"
        $out = [Ff7Patch]::Apply($f, $src)
        if ([Ff7Patch]::Sha1($out) -ne $f.DstSha) { throw "Falha ao montar $rel. Nada foi alterado nesse arquivo." }
        if (-not (Test-Path $bak)) {
            New-Item -ItemType Directory -Force -Path (Split-Path $bak) | Out-Null
            [IO.File]::WriteAllBytes($bak, $src)
        }
        [IO.File]::WriteAllBytes($dst, $out)
    }
}

function Set-TomlValue([string]$text, [string]$key, [string]$value) {
    $rx = New-Object Text.RegularExpressions.Regex ('(?m)^' + [regex]::Escape($key) + ' = .*$')
    if (-not $rx.IsMatch($text)) { throw "Opcao $key nao encontrada no FFNx.toml" }
    return $rx.Replace($text, "$key = $value", 1)
}

function Install-FFNx([string]$game, $m, $opts, [scriptblock]$log) {
    $wd = 'ff7\workingdir'
    $n = Install-Tree $game $m (Join-Path $here 'ffnx') $wd $null
    & $log "  FFNx: $n arquivos"
    # executavel classico que o FFNx usa (ja traduzido, se a traducao foi aplicada antes)
    Install-File $game $m (Join-Path $game 'ff7\resources\ff7_1.02\ff7_en') "$wd\ff7_en.exe"
    $win = Join-Path $game 'ff7\workingdir\data\lang-ja\kernel\window.bin'
    if (Test-Path $win) { Install-File $game $m $win "$wd\data\kernel\windows.bin" }
    $tmp = Join-Path $env:TEMP 'lumen_steam_appid.txt'
    [IO.File]::WriteAllText($tmp, '3837340')
    Install-File $game $m $tmp "$wd\steam_appid.txt"
    # configuracao
    $t = [IO.File]::ReadAllText((Join-Path $here 'FFNx.toml'))
    $t = Set-TomlValue $t 'game_language' '1'
    $t = Set-TomlValue $t 'aspect_ratio' $(if ($opts.Widescreen) { '2' } else { '0' })
    $t = Set-TomlValue $t 'ff7_fps_limiter' $(if ($opts.Fps30) { '2' } else { '1' })
    $t = Set-TomlValue $t 'enable_antialiasing' '4'
    $t = Set-TomlValue $t 'fullscreen' 'true'
    $t = Set-TomlValue $t 'enable_steam_achievements' 'true'
    $t = Set-TomlValue $t 'show_version' 'false'
    $t = Set-TomlValue $t 'show_renderer_backend' 'false'
    $tmp = Join-Path $env:TEMP 'lumen_FFNx.toml'
    [IO.File]::WriteAllText($tmp, $t, (New-Object Text.UTF8Encoding $false))
    Install-File $game $m $tmp "$wd\FFNx.toml"
}

function Find-NinoRoot([string]$dir) {
    # aceita a pasta 'direct' do pacote do NiNoStyle ou uma pasta acima dela
    if (-not $dir -or -not (Test-Path $dir)) { return $null }
    if ((Split-Path $dir -Leaf) -ieq 'direct') { return $dir }
    $d = Get-ChildItem -LiteralPath $dir -Directory -Recurse -Filter 'direct' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($d) { return $d.FullName }
    if ((Test-Path (Join-Path $dir 'char')) -or (Test-Path (Join-Path $dir 'battle'))) { return $dir }
    return $null
}

function Install-Nino([string]$game, $m, [string]$dir, [scriptblock]$log, [scriptblock]$prog) {
    $root = Find-NinoRoot $dir
    if (-not $root) { throw "Nao encontrei a pasta 'direct' do NiNoStyle em: $dir" }
    $n = Install-Tree $game $m $root 'ff7\workingdir\direct' $prog
    & $log "  modelos NiNoStyle: $n arquivos"
    # nossas texturas ampliadas dos modelos originais nao podem cobrir as texturas dos modelos novos
    $tex = Join-Path $game 'ff7\workingdir\mods\Textures'
    $removed = 0
    foreach ($pack in 'char', 'battle') {
        $nd = Join-Path $root $pack
        if (-not (Test-Path $nd)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $nd -File) {
            $base = [IO.Path]::GetFileNameWithoutExtension($f.Name)
            foreach ($png in Get-ChildItem -LiteralPath (Join-Path $tex $pack) -Filter "$($base)_*.png" -ErrorAction SilentlyContinue) {
                $rel = $png.FullName.Substring($game.Length + 1)
                Remove-Item -LiteralPath $png.FullName -Force
                [void]$m.files.Remove($rel); $removed++
            }
        }
    }
    if ($removed) { & $log "  $removed texturas ampliadas trocadas pelas dos modelos novos" }
}

function Copy-Saves([string]$game, [scriptblock]$log) {
    $root = Join-Path $env:LOCALAPPDATA $gameName
    $dst = Join-Path $game 'ff7\workingdir\save'
    $n = 0
    foreach ($s in Get-ChildItem -LiteralPath $root -Recurse -Filter 'save*.ff7' -ErrorAction SilentlyContinue) {
        $t = Join-Path $dst $s.Name
        if (Test-Path $t) { continue }  # nunca sobrescreve um save
        New-Item -ItemType Directory -Force -Path $dst | Out-Null
        Copy-Item -LiteralPath $s.FullName -Destination $t
        $n++
    }
    & $log "  saves copiados: $n (os originais continuam onde estavam)"
}

function New-Atalho([string]$game) {
    $exe = Join-Path $game 'ff7\workingdir\ff7_en.exe'
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'FINAL FANTASY VII Remaster PT-BR.lnk'
    $sh = New-Object -ComObject WScript.Shell
    $s = $sh.CreateShortcut($lnk)
    $s.TargetPath = $exe
    $s.WorkingDirectory = Split-Path $exe
    $s.IconLocation = "$(Join-Path $game 'FFVII.exe'),0"
    $s.Description = 'FINAL FANTASY VII Remaster PT-BR (Lumen Connection)'
    $s.Save()
    return $lnk
}

function Invoke-Install([string]$game, $opts, [scriptblock]$log, [scriptblock]$step) {
    if (Test-GameRunning) { throw 'Feche o jogo antes de instalar.' }
    $m = Read-Manifest $game
    $m.version = $Versao
    try {
        if ($opts.Traducao) { & $step 'Aplicando a traducao PT-BR'; Install-Traducao $game $log }
        & $step 'Instalando o motor grafico (FFNx)'; Install-FFNx $game $m $opts $log
        $tex = 'ff7\workingdir\mods\Textures'
        if ($opts.Fonte) {
            & $step 'Instalando a fonte nova'
            $n = Install-Tree $game $m (Join-Path $here 'conteudo\fonte') $tex $null
            & $log "  fonte: $n arquivos"
        }
        if ($opts.HD) {
            & $step 'Instalando cenarios e texturas em HD (pode demorar)'
            $n = Install-Tree $game $m (Join-Path $here 'conteudo\hd') $tex { param($i, $t) & $log "  $i de $t" }
            & $log "  HD: $n arquivos"
        }
        if ($opts.Nino) { & $step 'Instalando os personagens 3D (NiNoStyle)'; Install-Nino $game $m $opts.NinoDir $log $null }
        if ($opts.Saves) { & $step 'Copiando seus saves'; Copy-Saves $game $log }
        if ($opts.Atalho) { & $step 'Criando o atalho'; $l = New-Atalho $game; & $log "  atalho: $l" }
    } finally {
        Save-Manifest $game $m
    }
}

# ------------------------------------------------------------------ modo texto (testes)
if ($SemJanela) {
    $game = if ($Pasta) { $Pasta } else { Find-Game }
    if (-not (Test-GameFolder $game)) { Write-Host 'Jogo nao encontrado.'; exit 1 }
    $opts = @{ Traducao = $true; Widescreen = $true; Fps30 = $true; Fonte = $true; HD = $true; Nino = $false; NinoDir = ''; Saves = $true; Atalho = $true }
    Invoke-Install $game $opts { param($s) Write-Host $s } { param($s) Write-Host "== $s" -ForegroundColor Cyan }
    Write-Host 'Pronto.' -ForegroundColor Green
    exit 0
}

# ------------------------------------------------------------------ janela
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$bg = [Drawing.Color]::FromArgb(14, 16, 24); $fg = [Drawing.Color]::FromArgb(232, 234, 240)
$accent = [Drawing.Color]::FromArgb(255, 122, 26); $muted = [Drawing.Color]::FromArgb(150, 156, 172)

$form = New-Object Windows.Forms.Form
$form.Text = 'FINAL FANTASY VII Remaster PT-BR - Lumen Connection'
$form.ClientSize = New-Object Drawing.Size(620, 640)
$form.StartPosition = 'CenterScreen'; $form.FormBorderStyle = 'FixedSingle'; $form.MaximizeBox = $false
$form.BackColor = $bg; $form.ForeColor = $fg; $form.Font = New-Object Drawing.Font('Segoe UI', 10)

function Add-Label($text, $x, $y, $w, $h, $size = 10, $bold = $false, $color = $null) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object Drawing.Point($x, $y); $l.Size = New-Object Drawing.Size($w, $h)
    $l.Font = New-Object Drawing.Font('Segoe UI', $size, $(if ($bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }))
    if ($color) { $l.ForeColor = $color }
    $form.Controls.Add($l); return $l
}
Add-Label 'LUMEN CONNECTION' 24 18 400 20 9 $true $accent | Out-Null
Add-Label 'FINAL FANTASY VII  Remaster PT-BR' 24 38 580 34 18 $true | Out-Null
Add-Label "Traducao, motor grafico, fonte e cenarios em HD num clique so.  Versao $Versao" 24 74 580 22 9 $false $muted | Out-Null

$lblGame = Add-Label '' 24 104 470 40 9 $false $muted
$btnPick = New-Object Windows.Forms.Button
$btnPick.Text = 'Alterar...'; $btnPick.Location = New-Object Drawing.Point(504, 106); $btnPick.Size = New-Object Drawing.Size(92, 30)
$btnPick.FlatStyle = 'Flat'; $btnPick.ForeColor = $fg
$form.Controls.Add($btnPick)

$script:game = if ($Pasta) { $Pasta } else { Find-Game }
function Update-GameLabel {
    if (Test-GameFolder $script:game) { $lblGame.Text = "Jogo encontrado:`n$script:game"; $lblGame.ForeColor = $muted }
    else { $lblGame.Text = "Jogo nao encontrado. Clique em 'Alterar' e escolha a pasta`n'$gameName' (onde fica o FFVII.exe)."; $lblGame.ForeColor = $accent }
}
Update-GameLabel
$btnPick.Add_Click({
    $dlg = New-Object Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Escolha a pasta '$gameName' (onde fica o FFVII.exe)"
    if ($dlg.ShowDialog() -eq 'OK') { $script:game = $dlg.SelectedPath; Update-GameLabel }
})

$y = 152
function Add-Check($text, $checked, $enabled = $true) {
    $c = New-Object Windows.Forms.CheckBox
    $c.Text = $text; $c.Checked = $checked; $c.Enabled = $enabled
    $c.Location = New-Object Drawing.Point(28, $script:y); $c.Size = New-Object Drawing.Size(570, 24)
    $form.Controls.Add($c); $script:y += 27; return $c
}
$hasHD = Test-Path (Join-Path $here 'conteudo\hd')
$cFFNx = Add-Check 'Motor grafico FFNx (obrigatorio)' $true $false
$cTrad = Add-Check 'Traducao PT-BR completa (dialogos, menus, itens, batalhas)' $true
$cWide = Add-Check 'Tela cheia em 16:9 (widescreen)' $true
$cFps = Add-Check 'Batalhas a 30 FPS' $true
$cFont = Add-Check 'Fonte nova em alta resolucao, com acentos' (Test-Path (Join-Path $here 'conteudo\fonte'))
$cHD = Add-Check $(if ($hasHD) { 'Cenarios e texturas em HD' } else { 'Cenarios e texturas em HD (nao incluidos neste pacote)' }) $hasHD $hasHD
$cNino = Add-Check 'Personagens 3D em HD - NiNoStyle (baixe a parte e escolha a pasta)' $false
$cSave = Add-Check 'Copiar meus saves para a versao Remaster' $true
$cLnk = Add-Check "Criar atalho 'FINAL FANTASY VII Remaster PT-BR' na Area de Trabalho" $true
$script:ninoDir = ''
$cNino.Add_CheckedChanged({
    if ($cNino.Checked) {
        $dlg = New-Object Windows.Forms.FolderBrowserDialog
        $dlg.Description = "Escolha a pasta extraida do 'Ninostyle models for direct folder' (Nexus Mods)"
        if ($dlg.ShowDialog() -eq 'OK' -and (Find-NinoRoot $dlg.SelectedPath)) { $script:ninoDir = $dlg.SelectedPath }
        else {
            [Windows.Forms.MessageBox]::Show("Nao encontrei a pasta 'direct' do NiNoStyle ali.`nBaixe 'Ninostyle models for direct folder' em nexusmods.com/finalfantasy7/mods/4, extraia e escolha a pasta.", 'NiNoStyle') | Out-Null
            $cNino.Checked = $false
        }
    }
})

$btn = New-Object Windows.Forms.Button
$btn.Text = 'INSTALAR'; $btn.Location = New-Object Drawing.Point(24, ($y + 10)); $btn.Size = New-Object Drawing.Size(572, 54)
$btn.FlatStyle = 'Flat'; $btn.BackColor = $accent; $btn.ForeColor = [Drawing.Color]::Black
$btn.Font = New-Object Drawing.Font('Segoe UI', 14, [Drawing.FontStyle]::Bold)
$form.Controls.Add($btn)
$status = Add-Label '' 24 ($y + 72) 572 22 10 $true
$logBox = New-Object Windows.Forms.TextBox
$logBox.Multiline = $true; $logBox.ReadOnly = $true; $logBox.ScrollBars = 'Vertical'
$logBox.Location = New-Object Drawing.Point(24, ($y + 98)); $logBox.Size = New-Object Drawing.Size(572, (640 - $y - 110))
$logBox.BackColor = [Drawing.Color]::FromArgb(24, 27, 38); $logBox.ForeColor = $muted; $logBox.BorderStyle = 'None'
$logBox.Font = New-Object Drawing.Font('Consolas', 9)
$form.Controls.Add($logBox)

$log = { param($s) $logBox.AppendText($s + "`r`n"); [Windows.Forms.Application]::DoEvents() }
$step = { param($s) $status.Text = $s; $logBox.AppendText("== $s`r`n"); [Windows.Forms.Application]::DoEvents() }

$btn.Add_Click({
    if (-not (Test-GameFolder $script:game)) { [Windows.Forms.MessageBox]::Show('Escolha a pasta do jogo primeiro.', 'FF7 Remaster') | Out-Null; return }
    if (Test-GameRunning) { [Windows.Forms.MessageBox]::Show('Feche o jogo antes de instalar.', 'FF7 Remaster') | Out-Null; return }
    $btn.Enabled = $false; $btnPick.Enabled = $false
    $opts = @{ Traducao = $cTrad.Checked; Widescreen = $cWide.Checked; Fps30 = $cFps.Checked; Fonte = $cFont.Checked;
               HD = $cHD.Checked; Nino = $cNino.Checked; NinoDir = $script:ninoDir; Saves = $cSave.Checked; Atalho = $cLnk.Checked }
    try {
        Invoke-Install $script:game $opts $log $step
        $status.Text = 'Pronto! Jogue pelo atalho da Area de Trabalho.'; $status.ForeColor = $accent
        & $log ''
        & $log 'Pronto! Abra o jogo pelo atalho "FINAL FANTASY VII Remaster PT-BR".'
        & $log 'O botao Jogar da Steam continua abrindo o jogo original, com conquistas e saves proprios.'
        $btn.Text = 'CONCLUIDO'
    } catch {
        $status.Text = 'A instalacao parou com um erro.'; $status.ForeColor = [Drawing.Color]::IndianRed
        & $log ("ERRO: " + $_.Exception.Message)
        $btn.Enabled = $true; $btnPick.Enabled = $true
    }
})
[void]$form.ShowDialog()
