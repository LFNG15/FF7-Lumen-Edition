# FINAL FANTASY VII: Lumen Edition - Lumen Connection
# Instalador de um clique para o FINAL FANTASY VII da Steam (relançamento 2026, app 3837340).
# Nenhum arquivo do jogo vem no pacote: tudo é aplicado sobre a sua própria instalação.
param([string]$Pasta, [switch]$SemJanela, [string]$Captura)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here 'comum.ps1')
$Versao = [string](Get-Content (Join-Path $here 'VERSAO.txt') -ErrorAction SilentlyContinue | Select-Object -First 1)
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
        if (-not (Test-Path $dst)) { throw "Arquivo do jogo não encontrado: $rel" }
        $cur = [IO.File]::ReadAllBytes($dst)
        $sha = [Ff7Patch]::Sha1($cur)
        if ($sha -eq $f.DstSha) { & $log "já traduzido: $rel"; continue }
        if ($sha -eq $f.SrcSha) { $plan += , @($f, $dst, $bak, $cur); continue }
        if (Test-Path $bak) {
            $old = [IO.File]::ReadAllBytes($bak)
            if ([Ff7Patch]::Sha1($old) -eq $f.SrcSha) { $plan += , @($f, $dst, $bak, $old); continue }
        }
        throw "O arquivo $rel não é o original esperado (outra versão do jogo ou outro mod). Use 'Verificar integridade dos arquivos' na Steam e tente de novo."
    }
    foreach ($item in $plan) {
        $f, $dst, $bak, $src = $item
        $rel = $f.Rel.Replace('/', '\')
        & $log "traduzindo: $rel"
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
    if (-not $rx.IsMatch($text)) { throw "Opção $key não encontrada no FFNx.toml" }
    return $rx.Replace($text, "$key = $value", 1)
}

function Install-FFNx([string]$game, $m, $opts, [scriptblock]$log) {
    $wd = 'ff7\workingdir'
    $n = Install-Tree $game $m (Join-Path $here 'ffnx') $wd $null
    & $log "FFNx: $n arquivos"
    # executável clássico que o FFNx usa (já traduzido, se a tradução foi aplicada antes)
    Install-File $game $m (Join-Path $game 'ff7\resources\ff7_1.02\ff7_en') "$wd\ff7_en.exe"
    $win = Join-Path $game 'ff7\workingdir\data\lang-ja\kernel\window.bin'
    if (Test-Path $win) { Install-File $game $m $win "$wd\data\kernel\windows.bin" }
    $tmp = Join-Path $env:TEMP 'lumen_steam_appid.txt'
    [IO.File]::WriteAllText($tmp, '3837340')
    Install-File $game $m $tmp "$wd\steam_appid.txt"
    $t = [IO.File]::ReadAllText((Join-Path $here 'FFNx.toml'))
    $t = Set-TomlValue $t 'game_language' '1'
    $t = Set-TomlValue $t 'aspect_ratio' $(if ($opts.Widescreen) { '2' } else { '0' })
    $t = Set-TomlValue $t 'ff7_fps_limiter' $(if ($opts.Fps30) { '2' } else { '1' })
    $t = Set-TomlValue $t 'enable_antialiasing' '4'
    $t = Set-TomlValue $t 'fullscreen' $(if ($opts.Janela) { 'false' } else { 'true' })
    $t = Set-TomlValue $t 'enable_steam_achievements' 'true'
    $t = Set-TomlValue $t 'show_version' 'false'
    $t = Set-TomlValue $t 'show_renderer_backend' 'false'
    $tmp = Join-Path $env:TEMP 'lumen_FFNx.toml'
    [IO.File]::WriteAllText($tmp, $t, (New-Object Text.UTF8Encoding $false))
    Install-File $game $m $tmp "$wd\FFNx.toml"
}

function Find-NinoRoot([string]$dir) {
    # aceita a pasta 'direct' do pacote do NiNoStyle, a pasta com char/battle dentro, ou uma pasta
    # até 3 níveis acima. A busca é limitada: escolher Downloads ou um disco inteiro não pode travar.
    if (-not $dir -or -not [IO.Directory]::Exists($dir)) { return $null }
    $ehRaiz = { param($d) [IO.Directory]::Exists((Join-Path $d 'char')) -or [IO.Directory]::Exists((Join-Path $d 'battle')) }
    if ((Split-Path $dir -Leaf) -ieq 'direct' -or (& $ehRaiz $dir)) { return $dir }
    $fila = New-Object 'Collections.Generic.Queue[Tuple[string,int]]'
    $fila.Enqueue([Tuple]::Create($dir, 0)); $vistas = 0
    $relogio = [Diagnostics.Stopwatch]::StartNew()
    while ($fila.Count -gt 0 -and $vistas -lt 2000 -and $relogio.ElapsedMilliseconds -lt 2000) {
        $item = $fila.Dequeue()
        try { $subs = [IO.Directory]::GetDirectories($item.Item1) } catch { continue }
        foreach ($s in $subs) {
            $vistas++
            if ([IO.Path]::GetFileName($s) -ieq 'direct') { return $s }
            if ($item.Item2 -lt 2) { $fila.Enqueue([Tuple]::Create($s, $item.Item2 + 1)) }
        }
    }
    return $null
}

function Install-Nino([string]$game, $m, [string]$dir, [scriptblock]$log, [scriptblock]$prog) {
    $root = Find-NinoRoot $dir
    if (-not $root) { throw "Não encontrei a pasta 'direct' do NiNoStyle em: $dir" }
    $n = Install-Tree $game $m $root 'ff7\workingdir\direct' $prog
    & $log "modelos NiNoStyle: $n arquivos"
    # nossas texturas ampliadas dos modelos originais não podem cobrir as dos modelos novos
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
    if ($removed) { & $log "$removed texturas ampliadas trocadas pelas dos modelos novos" }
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
    & $log "saves copiados: $n (os originais continuam onde estavam)"
}

$atalhoNome = 'FINAL FANTASY VII Lumen Edition.lnk'
$atalhoAntigo = 'FINAL FANTASY VII Remaster PT-BR.lnk'  # nome usado na 0.1.0 de testes
function New-Atalho([string]$game) {
    $exe = Join-Path $game 'ff7\workingdir\ff7_en.exe'
    $desk = [Environment]::GetFolderPath('Desktop')
    Remove-Item -LiteralPath (Join-Path $desk $atalhoAntigo) -Force -ErrorAction SilentlyContinue
    $lnk = Join-Path $desk $atalhoNome
    $sh = New-Object -ComObject WScript.Shell
    $s = $sh.CreateShortcut($lnk)
    $s.TargetPath = $exe
    $s.WorkingDirectory = Split-Path $exe
    $s.IconLocation = "$(Join-Path $game 'FFVII.exe'),0"
    $s.Description = 'FINAL FANTASY VII: Lumen Edition (Lumen Connection)'
    $s.Save()
    return $lnk
}

function Get-Steps($opts) {
    $s = @()
    if ($opts.Traducao) { $s += 'Tradução PT-BR' }
    $s += 'Motor gráfico FFNx'
    if ($opts.HD) { $s += 'Cenários e texturas HD' }
    if ($opts.Videos) { $s += 'Vídeos em HD' }
    if ($opts.Fonte) { $s += 'Fonte nova' }
    if ($opts.Nino) { $s += 'Personagens 3D' }
    if ($opts.Saves) { $s += 'Saves' }
    if ($opts.Atalho) { $s += 'Atalho' }
    return $s
}

# $step: nome da etapa; $prog: fração 0..1 dentro da etapa atual
# Conteúdo grande (HD, vídeos): vem na pasta conteudo\<nome> do pacote completo ou é baixado
# da release do GitHub (lista em pacotes.json, com tamanho e SHA-256 de cada parte).
$Conteudos = @{
    hd     = @{ Pasta = 'conteudo\hd';     Destino = 'ff7\workingdir\mods\Textures' }
    videos = @{ Pasta = 'conteudo\videos'; Destino = 'ff7\workingdir\override\movies' }
}
$pacotesPath = Join-Path $here 'pacotes.json'
$Pacotes = if (Test-Path $pacotesPath) { Get-Content $pacotesPath -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }

function Get-Conteudo([string]$nome) {
    $c = $Conteudos[$nome]
    $local = Join-Path $here $c.Pasta
    if (Test-Path $local) { return @{ Local = $local; Partes = @(); Bytes = [long]0 } }
    if ($Pacotes -and $Pacotes.conteudos.$nome) {
        $partes = @($Pacotes.conteudos.$nome.partes)
        $bytes = [long]0; foreach ($pt in $partes) { $bytes += [long]$pt.bytes }
        return @{ Local = $null; Partes = $partes; Bytes = $bytes }
    }
    return $null
}

function Install-Conteudo([string]$game, $m, [string]$nome, [scriptblock]$log, [scriptblock]$prog, [scriptblock]$detail) {
    $c = Get-Conteudo $nome
    $dest = $Conteudos[$nome].Destino
    if (-not $c) { throw "Conteúdo '$nome' não está neste pacote." }
    if ($c.Local) {
        return (Install-Tree $game $m $c.Local $dest { param($i, $t) & $prog ($i / [math]::Max(1, $t)) })
    }
    $tmp = Join-Path $env:TEMP 'lumen_ff7_remaster'
    $total = [double]$c.Bytes; $antes = [double]0; $n = 0; $k = 0
    foreach ($pt in $c.Partes) {
        $k++
        $arq = Join-Path $tmp $pt.arquivo
        $url = $Pacotes.url + $pt.arquivo
        $peso = [double]$pt.bytes / $total
        & $log "baixando parte $k de $($c.Partes.Count): $($pt.arquivo) ($(Format-GB $pt.bytes))"
        $t0 = [DateTime]::Now
        Get-Download $url $arq ([long]$pt.bytes) $pt.sha256 {
            param($d, $t)
            $s = ([DateTime]::Now - $t0).TotalSeconds
            $vel = if ($s -gt 1) { ' · {0:N0} MB/s' -f ($d / 1MB / $s) } else { '' }
            & $detail ("Baixando parte $k de $($c.Partes.Count) · $(Format-GB ($antes + $d)) de $(Format-GB $total)$vel")
            & $prog (($antes + 0.85 * $d) / $total)
        }
        & $detail "Instalando parte $k de $($c.Partes.Count)"
        $n += Install-Zip $game $m $arq $dest { param($i, $t) & $prog (($antes + $pt.bytes * (0.85 + 0.15 * $i / $t)) / $total) }
        Remove-Item -LiteralPath $arq -Force -ErrorAction SilentlyContinue
        $antes += [double]$pt.bytes
    }
    return $n
}

# Espaço livre: o conteúdo baixado passa pela pasta temporária antes de ir para o jogo.
function Test-Espaco([string]$game, $opts) {
    $precisa = [long]0; $temp = [long]0
    foreach ($nome in @('hd', 'videos')) {
        if (-not $opts[$(if ($nome -eq 'hd') { 'HD' } else { 'Videos' })]) { continue }
        $c = Get-Conteudo $nome
        if (-not $c) { continue }
        if ($c.Local) { $precisa += (Get-ChildItem -LiteralPath $c.Local -Recurse -File | Measure-Object Length -Sum).Sum }
        else { $precisa += $c.Bytes; foreach ($pt in $c.Partes) { $temp = [math]::Max($temp, [long]$pt.bytes) } }
    }
    $drv = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($game))
    $tdrv = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:TEMP))
    $folga = 300MB
    if ($drv.Name -eq $tdrv.Name) { $precisa += $temp; $temp = 0 }
    if ($drv.AvailableFreeSpace -lt $precisa + $folga) {
        throw "Falta espaço no disco $($drv.Name): precisa de $(Format-GB ($precisa + $folga)) livres e há $(Format-GB $drv.AvailableFreeSpace)."
    }
    if ($temp -and $tdrv.AvailableFreeSpace -lt $temp + $folga) {
        throw "Falta espaço no disco $($tdrv.Name) (pasta temporária): precisa de $(Format-GB ($temp + $folga)) livres."
    }
}

function Invoke-Install([string]$game, $opts, [scriptblock]$log, [scriptblock]$step, [scriptblock]$prog, [scriptblock]$detail) {
    if (-not $detail) { $detail = { param($s) } }
    if (Test-GameRunning) { throw 'Feche o jogo antes de instalar.' }
    Test-Espaco $game $opts
    $m = Read-Manifest $game
    $m.version = $Versao
    $tex = 'ff7\workingdir\mods\Textures'
    $tick = { param($i, $t) & $prog ($i / [math]::Max(1, $t)) }
    try {
        if ($opts.Traducao) { & $step 'Tradução PT-BR'; Install-Traducao $game $log }
        & $step 'Motor gráfico FFNx'; Install-FFNx $game $m $opts $log
        if ($opts.HD) {
            & $step 'Cenários e texturas HD'
            $n = Install-Conteudo $game $m 'hd' $log $prog $detail
            & $log "cenários e texturas HD: $n arquivos"
        }
        if ($opts.Videos) {
            & $step 'Vídeos em HD'
            $n = Install-Conteudo $game $m 'videos' $log $prog $detail
            & $log "vídeos em HD: $n arquivos"
        }
        if ($opts.Fonte) {
            & $step 'Fonte nova'
            $n = Install-Tree $game $m (Join-Path $here 'conteudo\fonte') $tex $tick
            & $log "fonte: $n arquivos"
        }
        if ($opts.Nino) { & $step 'Personagens 3D'; Install-Nino $game $m $opts.NinoDir $log $tick }
        if ($opts.Saves) { & $step 'Saves'; Copy-Saves $game $log }
        if ($opts.Atalho) { & $step 'Atalho'; $l = New-Atalho $game; & $log "atalho criado: $l" }
    } finally {
        Save-Manifest $game $m
    }
}

# ------------------------------------------------------------------ modo texto (testes)
if ($SemJanela) {
    $game = if ($Pasta) { $Pasta } else { Find-Game }
    if (-not (Test-GameFolder $game)) { Write-Host 'Jogo não encontrado.'; exit 1 }
    $opts = @{ Traducao = $true; Widescreen = $true; Fps30 = $true; Janela = $false; Fonte = (Test-Path (Join-Path $here 'conteudo\fonte')); HD = [bool](Get-Conteudo 'hd'); Videos = [bool](Get-Conteudo 'videos'); Nino = $false; NinoDir = ''; Saves = $true; Atalho = $true }
    Invoke-Install $game $opts { param($s) Write-Host "  $s" } { param($s) Write-Host "== $s" -ForegroundColor Cyan } { param($f) } { param($s) Write-Progress -Activity 'FF7 Lumen Edition' -Status $s }
    Write-Host 'Pronto.' -ForegroundColor Green
    exit 0
}

# ------------------------------------------------------------------ janela (WPF)
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

# espaçamento entre letras dos rótulos em caixa alta (como no site)
function Track([string]$s) { return ($s.ToCharArray() -join [char]0x200A) }

$cHD = Get-Conteudo 'hd'
$cVideos = Get-Conteudo 'videos'
$hasFonte = Test-Path (Join-Path $here 'conteudo\fonte')

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="FINAL FANTASY VII: Lumen Edition · Lumen Connection"
        Width="940" Height="840" WindowStartupLocation="CenterScreen"
        WindowStyle="None" ResizeMode="CanMinimize" Background="#0A0A0A"
        UseLayoutRounding="True" SnapsToDevicePixels="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <ResourceDictionary Source="TEMA_URI"/>
  </Window.Resources>

  <Border BorderBrush="#26FFFFFF" BorderThickness="1" Background="#0A0A0A">
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="272"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="92"/>
      </Grid.RowDefinitions>

      <!-- ===== topo: arte + título ===== -->
      <Grid x:Name="Header" Grid.Row="0" Background="#0A0A0A">
        <Image x:Name="Banner" Stretch="UniformToFill" VerticalAlignment="Top" Height="246"/>
        <Rectangle Height="246" VerticalAlignment="Top">
          <Rectangle.Fill>
            <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
              <GradientStop Color="#990A0A0A" Offset="0"/>
              <GradientStop Color="#000A0A0A" Offset="0.22"/>
              <GradientStop Color="#000A0A0A" Offset="0.5"/>
              <GradientStop Color="#FF0A0A0A" Offset="1"/>
            </LinearGradientBrush>
          </Rectangle.Fill>
        </Rectangle>
        <Rectangle Width="520" HorizontalAlignment="Left">
          <Rectangle.Fill>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
              <GradientStop Color="#660A0A0A" Offset="0"/>
              <GradientStop Color="#000A0A0A" Offset="1"/>
            </LinearGradientBrush>
          </Rectangle.Fill>
        </Rectangle>

        <Image x:Name="Logo" Width="168" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="40,24,0,0"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
          <Button x:Name="BtnMin" Style="{StaticResource Chrome}" Content="&#xE921;"/>
          <Button x:Name="BtnClose" Style="{StaticResource Chrome}" Content="&#xE8BB;"/>
        </StackPanel>

        <Grid VerticalAlignment="Bottom" Margin="40,0,40,6">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <Rectangle Width="4" Fill="{StaticResource Orange}" Margin="0,4,18,4"/>
          <StackPanel Grid.Column="1">
            <TextBlock FontFamily="{StaticResource Display}" FontSize="34" Foreground="White" Text="$(Track 'LUMEN EDITION')"/>
            <TextBlock FontFamily="{StaticResource Display}" FontSize="13" Foreground="#B3FFFFFF" Margin="2,2,0,0" Text="$(Track 'PT-BR  ·  EDIÇÃO STEAM  ·  FFNx  ·  HD')"/>
          </StackPanel>
          <TextBlock Grid.Column="2" VerticalAlignment="Bottom" Margin="0,0,0,6" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#59FFFFFF" Text="v$Versao"/>
        </Grid>
      </Grid>

      <!-- ===== corpo: opções ===== -->
      <Grid x:Name="Options" Grid.Row="1" Margin="40,20,40,8">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="380"/>
          <ColumnDefinition Width="44"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>

        <StackPanel Grid.Column="0">
          <StackPanel Orientation="Horizontal" Margin="0,0,0,12">
            <Rectangle Width="40" Height="1" Fill="{StaticResource Orange}" VerticalAlignment="Center"/>
            <TextBlock Style="{StaticResource Label}" Foreground="{StaticResource Orange}" Margin="12,0,0,0" Text="$(Track 'PASTA DO JOGO')"/>
          </StackPanel>
          <Grid Margin="0,0,0,26">
            <Border BorderBrush="#26FFFFFF" BorderThickness="1" Background="#05FFFFFF" Padding="16,13">
              <Grid>
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel VerticalAlignment="Center" Margin="0,0,14,0">
                  <StackPanel Orientation="Horizontal">
                    <Ellipse x:Name="GameDot" Width="7" Height="7" Fill="#22C55E" VerticalAlignment="Center"/>
                    <TextBlock x:Name="GameState" FontFamily="{StaticResource Display}" FontSize="13" Foreground="White" Margin="8,0,0,0" Text="Jogo encontrado"/>
                  </StackPanel>
                  <TextBlock x:Name="GamePath" FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#80FFFFFF" Margin="0,6,0,0" TextTrimming="CharacterEllipsis"/>
                </StackPanel>
                <Button x:Name="BtnPick" Grid.Column="1" Style="{StaticResource Ghost}" Height="34" VerticalAlignment="Center" Content="$(Track 'ALTERAR')"/>
              </Grid>
            </Border>
            <!-- cantoneiras -->
            <Path Data="M0,10 L0,0 L10,0" Stroke="{StaticResource Orange}" StrokeThickness="1" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="-4,-4,0,0"/>
            <Path Data="M0,0 L10,0 L10,10" Stroke="{StaticResource Orange}" StrokeThickness="1" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,-4,-4,0"/>
            <Path Data="M0,0 L0,10 L10,10" Stroke="{StaticResource Orange}" StrokeThickness="1" HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="-4,0,0,-4"/>
            <Path Data="M10,0 L10,10 L0,10" Stroke="{StaticResource Orange}" StrokeThickness="1" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,-4,-4"/>
          </Grid>

          <StackPanel Orientation="Horizontal" Margin="0,0,0,4">
            <Rectangle Width="40" Height="1" Fill="White" VerticalAlignment="Center"/>
            <TextBlock Style="{StaticResource Label}" Foreground="White" Margin="12,0,0,0" Text="$(Track 'IMAGEM E ATALHOS')"/>
          </StackPanel>
          <CheckBox x:Name="OptWide" Style="{StaticResource Option}" IsChecked="True">
            <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Tela cheia em 16:9"/>
              <TextBlock Style="{StaticResource OptDesc}" Text="Widescreen sem esticar a imagem."/></StackPanel>
          </CheckBox>
          <CheckBox x:Name="OptFps" Style="{StaticResource Option}" IsChecked="True">
            <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Batalhas a 30 FPS"/>
              <TextBlock Style="{StaticResource OptDesc}" Text="O dobro da fluidez original nas lutas."/></StackPanel>
          </CheckBox>
          <CheckBox x:Name="OptSaves" Style="{StaticResource Option}" IsChecked="True">
            <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Trazer meus saves"/>
              <TextBlock Style="{StaticResource OptDesc}" Text="Copia, nunca sobrescreve. Os originais ficam onde estão."/></StackPanel>
          </CheckBox>
          <CheckBox x:Name="OptLink" Style="{StaticResource Option}" IsChecked="True">
            <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Atalho na Área de Trabalho"/>
              <TextBlock Style="{StaticResource OptDesc}" Text="O botão Jogar da Steam segue abrindo o original."/></StackPanel>
          </CheckBox>
        </StackPanel>

        <StackPanel Grid.Column="2">
          <StackPanel Orientation="Horizontal" Margin="0,0,0,4">
            <Rectangle Width="40" Height="1" Fill="{StaticResource Orange}" VerticalAlignment="Center"/>
            <TextBlock Style="{StaticResource Label}" Foreground="{StaticResource Orange}" Margin="12,0,0,0" Text="$(Track 'O QUE INSTALAR')"/>
          </StackPanel>
          <CheckBox x:Name="OptTrad" Style="{StaticResource Option}" IsChecked="True">
            <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Tradução PT-BR completa"/>
              <TextBlock Style="{StaticResource OptDesc}" Text="Diálogos, menus, itens, batalhas e mapa-múndi."/></StackPanel>
          </CheckBox>
          <CheckBox x:Name="OptFFNx" Style="{StaticResource Option}" IsChecked="True" IsEnabled="False">
            <StackPanel>
              <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource OptTitle}" Text="Motor gráfico FFNx"/>
                <Border Style="{StaticResource Tag}"><TextBlock Style="{StaticResource Label}" FontSize="9" Foreground="{StaticResource Orange}" Text="$(Track 'OBRIGATÓRIO')"/></Border></StackPanel>
              <TextBlock Style="{StaticResource OptDesc}" Text="Base de tudo: alta resolução, filtros e texturas novas."/></StackPanel>
          </CheckBox>
          <CheckBox x:Name="OptFont" Style="{StaticResource Option}">
            <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Fonte nova em alta resolução"/>
              <TextBlock Style="{StaticResource OptDesc}" Text="Letras nítidas, com todos os acentos."/></StackPanel>
          </CheckBox>
          <CheckBox x:Name="OptHD" Style="{StaticResource Option}">
            <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Cenários e texturas em HD"/>
              <TextBlock x:Name="OptHDDesc" Style="{StaticResource OptDesc}" Text="Ampliados em 4x por IA, a partir dos originais."/></StackPanel>
          </CheckBox>
          <CheckBox x:Name="OptVideo" Style="{StaticResource Option}">
            <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Vídeos em HD"/>
              <TextBlock x:Name="OptVideoDesc" Style="{StaticResource OptDesc}" Text="As cenas em vídeo, ampliadas em 2x por IA."/></StackPanel>
          </CheckBox>
          <CheckBox x:Name="OptNino" Style="{StaticResource Option}">
            <StackPanel>
              <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource OptTitle}" Text="Personagens 3D em HD"/>
                <Border Style="{StaticResource Tag}" BorderBrush="#33FFFFFF"><TextBlock Style="{StaticResource Label}" FontSize="9" Text="$(Track 'NINOSTYLE')"/></Border></StackPanel>
              <TextBlock x:Name="OptNinoDesc" Style="{StaticResource OptDesc}" Text="Baixe à parte no Nexus Mods e escolha a pasta."/></StackPanel>
          </CheckBox>
        </StackPanel>
      </Grid>

      <!-- ===== corpo: progresso ===== -->
      <Grid x:Name="Progress" Grid.Row="1" Margin="40,18,40,8" Visibility="Collapsed">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="300"/>
          <ColumnDefinition Width="44"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <StackPanel>
          <StackPanel Orientation="Horizontal" Margin="0,0,0,14">
            <Rectangle Width="40" Height="1" Fill="{StaticResource Orange}" VerticalAlignment="Center"/>
            <TextBlock Style="{StaticResource Label}" Foreground="{StaticResource Orange}" Margin="12,0,0,0" Text="$(Track 'ETAPAS')"/>
          </StackPanel>
          <ItemsControl x:Name="StepList">
            <ItemsControl.ItemTemplate>
              <DataTemplate>
                <Grid Margin="0,0,0,12">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="34"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <TextBlock FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="{Binding NumColor}" Text="{Binding Num}" VerticalAlignment="Center"/>
                  <TextBlock Grid.Column="1" FontFamily="{StaticResource Display}" FontSize="15" Foreground="{Binding Color}" Text="{Binding Name}"/>
                </Grid>
              </DataTemplate>
            </ItemsControl.ItemTemplate>
          </ItemsControl>
        </StackPanel>
        <Grid Grid.Column="2">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <StackPanel Orientation="Horizontal" Margin="0,0,0,14">
            <Rectangle Width="40" Height="1" Fill="White" VerticalAlignment="Center"/>
            <TextBlock Style="{StaticResource Label}" Foreground="White" Margin="12,0,0,0" Text="$(Track 'REGISTRO')"/>
          </StackPanel>
          <Border Grid.Row="1" BorderBrush="#1AFFFFFF" BorderThickness="1" Background="#05FFFFFF">
            <TextBox x:Name="Log" Background="Transparent" BorderThickness="0" Foreground="#99FFFFFF" Padding="12,10"
                     FontFamily="Cascadia Mono, Consolas" FontSize="11" IsReadOnly="True" TextWrapping="Wrap"
                     VerticalScrollBarVisibility="Auto"/>
          </Border>
        </Grid>
      </Grid>

      <!-- ===== rodapé ===== -->
      <Grid Grid.Row="2">
        <Rectangle Height="1" Fill="#1AFFFFFF" VerticalAlignment="Top"/>
        <Border x:Name="Bar" Height="2" Background="{StaticResource Orange}" VerticalAlignment="Top" HorizontalAlignment="Left" Width="0"/>
        <Grid Margin="40,0,40,0" VerticalAlignment="Center">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <StackPanel VerticalAlignment="Center">
            <TextBlock x:Name="StatusLabel" Style="{StaticResource Label}" Text="$(Track 'PRONTO PARA INSTALAR')"/>
            <TextBlock x:Name="StatusText" FontFamily="{StaticResource Text}" FontSize="13" Foreground="#CCFFFFFF" Margin="0,5,0,0" TextTrimming="CharacterEllipsis"
                       Text="Projeto de fãs, gratuito e sem afiliação com a Square Enix."/>
          </StackPanel>
          <Button x:Name="BtnCredits" Grid.Column="1" Style="{StaticResource Ghost}" Height="50" Margin="0,0,12,0" Content="$(Track 'CRÉDITOS')"/>
          <Button x:Name="BtnGo" Grid.Column="2" Style="{StaticResource Primary}" MinWidth="200">
            <StackPanel Orientation="Horizontal">
              <Path x:Name="GoIcon" Data="M 7,0 L 7,11 M 2.5,6.5 L 7,11 L 11.5,6.5 M 0,15 L 14,15" Stroke="#0A0A0A" StrokeThickness="1.8" VerticalAlignment="Center" Margin="0,0,12,0"/>
              <TextBlock x:Name="GoText" VerticalAlignment="Center" Text="$(Track 'INSTALAR')"/>
            </StackPanel>
          </Button>
        </Grid>
      </Grid>
    </Grid>
  </Border>
</Window>
"@

$xaml = $xaml.Replace('TEMA_URI', ([Uri](Join-Path $here 'assets\tema.xaml')).AbsoluteUri)
$win = [Windows.Markup.XamlReader]::Parse($xaml)
$ui = @{}
foreach ($n in 'Header', 'Banner', 'Logo', 'BtnMin', 'BtnClose', 'GameDot', 'GameState', 'GamePath', 'BtnPick', 'OptWide', 'OptFps', 'OptSaves', 'OptLink',
               'OptTrad', 'OptFFNx', 'OptFont', 'OptHD', 'OptHDDesc', 'OptVideo', 'OptVideoDesc', 'OptNino', 'OptNinoDesc', 'Options', 'Progress', 'StepList', 'Log',
               'Bar', 'StatusLabel', 'StatusText', 'BtnCredits', 'BtnGo', 'GoText', 'GoIcon') {
    $ui[$n] = $win.FindName($n)
}

function Get-Bitmap([string]$path) {
    $b = New-Object Windows.Media.Imaging.BitmapImage
    $b.BeginInit(); $b.UriSource = New-Object Uri($path); $b.CacheOption = 'OnLoad'; $b.EndInit()
    return $b
}
$assets = Join-Path $here 'assets'
$ui.Banner.Source = Get-Bitmap (Join-Path $assets 'banner.jpg')
$ui.Logo.Source = Get-Bitmap (Join-Path $assets 'lumen.png')
$ico = Join-Path $assets 'lumen.ico'
if (Test-Path $ico) { $win.Icon = Get-Bitmap $ico }

$ui.Header.Add_MouseLeftButtonDown({ $win.DragMove() })
$ui.BtnMin.Add_Click({ $win.WindowState = 'Minimized' })
$ui.BtnClose.Add_Click({ $win.Close() })
$ui.BtnCredits.Add_Click({ Start-Process notepad.exe (Join-Path $here 'CREDITOS.txt') })

$ui.OptFont.IsChecked = $hasFonte; $ui.OptFont.IsEnabled = $hasFonte
function Set-OpcaoConteudo($chk, $desc, $c, [string]$texto) {
    $chk.IsChecked = [bool]$c; $chk.IsEnabled = [bool]$c
    if (-not $c) { $desc.Text = 'Não incluídos neste pacote.' }
    elseif (-not $c.Local) { $desc.Text = "$texto Download de $(Format-GB $c.Bytes) na instalação." }
}
Set-OpcaoConteudo $ui.OptHD $ui.OptHDDesc $cHD 'Ampliados em 4x por IA.'
Set-OpcaoConteudo $ui.OptVideo $ui.OptVideoDesc $cVideos 'Ampliados em 2x por IA.'

# ---- pasta do jogo
$script:game = if ($Pasta) { $Pasta } else { Find-Game }
function Update-Game {
    if (Test-GameFolder $script:game) {
        $ui.GameDot.Fill = '#22C55E'; $ui.GameState.Text = 'Jogo encontrado'; $ui.GamePath.Text = $script:game
        $ui.BtnGo.IsEnabled = $true
    } else {
        $ui.GameDot.Fill = '#F97316'; $ui.GameState.Text = 'Jogo não encontrado'
        $ui.GamePath.Text = "Clique em Alterar e escolha a pasta '$gameName'."
        $ui.BtnGo.IsEnabled = $false
    }
}
Update-Game
function Select-Folder([string]$desc) {
    $dlg = New-Object Windows.Forms.FolderBrowserDialog
    $dlg.Description = $desc
    if ($dlg.ShowDialog() -eq 'OK') { return $dlg.SelectedPath }
    return $null
}
$ui.BtnPick.Add_Click({
    $p = Select-Folder "Escolha a pasta '$gameName' (onde fica o FFVII.exe)"
    if ($p) { $script:game = $p; Update-Game }
})

# ---- NiNoStyle
$script:ninoDir = ''
$ui.OptNino.Add_Click({
    if ($ui.OptNino.IsChecked) {
        $p = Select-Folder "Escolha a pasta extraída do 'Ninostyle models for direct folder' (Nexus Mods)"
        $raiz = $null
        if ($p) {
            [Windows.Input.Mouse]::OverrideCursor = [Windows.Input.Cursors]::Wait
            try { $raiz = Find-NinoRoot $p } finally { [Windows.Input.Mouse]::OverrideCursor = $null }
        }
        if ($raiz) {
            $script:ninoDir = $p; $ui.OptNinoDesc.Text = $p
        } else {
            if ($p) {
                [Windows.MessageBox]::Show("Não encontrei a pasta 'direct' do NiNoStyle ali.`n`nBaixe 'Ninostyle models for direct folder' em nexusmods.com/finalfantasy7/mods/4, extraia e escolha a pasta.", 'NiNoStyle') | Out-Null
            }
            $ui.OptNino.IsChecked = $false
        }
    } else { $ui.OptNinoDesc.Text = 'Baixe à parte no Nexus Mods e escolha a pasta.' }
})

# ---- progresso
function Update-UI { $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background) }
$script:steps = @(); $script:cur = -1
function Show-Steps {
    $items = @()
    for ($i = 0; $i -lt $script:steps.Count; $i++) {
        $done = $i -lt $script:cur; $now = $i -eq $script:cur
        $items += [pscustomobject]@{
            Num      = $(if ($done) { '✓' } else { '{0:00}' -f ($i + 1) })
            Name     = $script:steps[$i]
            Color    = $(if ($now) { '#FFFFFF' } elseif ($done) { '#99FFFFFF' } else { '#40FFFFFF' })
            NumColor = $(if ($now -or $done) { '#F97316' } else { '#40FFFFFF' })
        }
    }
    $ui.StepList.ItemsSource = $items
}
function Set-Bar([double]$frac) {
    $ui.Bar.Width = [math]::Max([double]0, [math]::Min([double]1, $frac)) * ($win.ActualWidth - 2)
}
$log = { param($s) $ui.Log.AppendText("$s`r`n"); $ui.Log.ScrollToEnd(); Update-UI }
$step = {
    param($s)
    $script:cur = [array]::IndexOf($script:steps, $s)
    Show-Steps
    $ui.StatusLabel.Text = Track ("ETAPA {0} DE {1}" -f ($script:cur + 1), $script:steps.Count)
    $ui.StatusText.Text = $s
    Set-Bar ($script:cur / $script:steps.Count)
    & $log "— $s"
}
$prog = { param($f) Set-Bar (($script:cur + $f) / $script:steps.Count); Update-UI }
$detail = { param($s) $ui.StatusText.Text = $s; Update-UI }

$script:state = 'pronto'
$ui.BtnGo.Add_Click({
    if ($script:state -eq 'feito') {
        Start-Process -FilePath (Join-Path $script:game 'ff7\workingdir\ff7_en.exe') -WorkingDirectory (Join-Path $script:game 'ff7\workingdir')
        $win.Close(); return
    }
    if (Test-GameRunning) { [Windows.MessageBox]::Show('Feche o jogo antes de instalar.', 'FF7 Lumen Edition') | Out-Null; return }
    $opts = @{ Traducao = [bool]$ui.OptTrad.IsChecked; Widescreen = [bool]$ui.OptWide.IsChecked; Fps30 = [bool]$ui.OptFps.IsChecked; Janela = $false
               Fonte = [bool]$ui.OptFont.IsChecked; HD = [bool]$ui.OptHD.IsChecked; Videos = [bool]$ui.OptVideo.IsChecked; Nino = [bool]$ui.OptNino.IsChecked; NinoDir = $script:ninoDir
               Saves = [bool]$ui.OptSaves.IsChecked; Atalho = [bool]$ui.OptLink.IsChecked }
    $script:steps = @(Get-Steps $opts)
    $ui.Options.Visibility = 'Collapsed'; $ui.Progress.Visibility = 'Visible'
    $ui.BtnGo.IsEnabled = $false; $ui.BtnCredits.IsEnabled = $false; $ui.BtnClose.IsEnabled = $false
    $ui.GoText.Text = Track 'INSTALANDO'
    Show-Steps; Update-UI
    try {
        Invoke-Install $script:game $opts $log $step $prog $detail
        $script:cur = $script:steps.Count; Show-Steps; Set-Bar 1
        $ui.StatusLabel.Text = Track 'INSTALAÇÃO CONCLUÍDA'; $ui.StatusLabel.Foreground = '#F97316'
        $ui.StatusText.Text = 'Jogue pelo atalho "FINAL FANTASY VII Lumen Edition" na Área de Trabalho.'
        & $log ''
        & $log 'Pronto. O botão Jogar da Steam continua abrindo o jogo original, com conquistas e saves próprios.'
        $ui.GoText.Text = Track 'JOGAR AGORA'
        $ui.GoIcon.Data = [Windows.Media.Geometry]::Parse('M 1,0 L 13,7.5 L 1,15 Z'); $ui.GoIcon.Fill = '#0A0A0A'
        $script:state = 'feito'
    } catch {
        $ui.StatusLabel.Text = Track 'A INSTALAÇÃO PAROU'; $ui.StatusLabel.Foreground = '#DC2626'
        $ui.StatusText.Text = $_.Exception.Message
        & $log ("ERRO: " + $_.Exception.Message)
        $ui.GoText.Text = Track 'TENTAR DE NOVO'
    }
    $ui.BtnGo.IsEnabled = $true; $ui.BtnCredits.IsEnabled = $true; $ui.BtnClose.IsEnabled = $true
})

# captura de tela para conferência (uso interno: -Captura arquivo.png [-Estado progresso])
if ($Captura) {
    $win.Add_ContentRendered({
        if ($env:LUMEN_CAPTURA_ESTADO -eq 'progresso') {
            $script:steps = @('Tradução PT-BR', 'Motor gráfico FFNx', 'Fonte nova', 'Cenários e texturas HD', 'Vídeos em HD', 'Saves', 'Atalho')
            $ui.Options.Visibility = 'Collapsed'; $ui.Progress.Visibility = 'Visible'
            $ui.BtnGo.IsEnabled = $false; $ui.GoText.Text = Track 'INSTALANDO'
            & $step 'Motor gráfico FFNx'
            foreach ($l in 'traduzindo: ff7\resources\ff7_1.02\ff7_en', 'traduzindo: ff7\workingdir\data\field\flevel.lgp', 'FFNx: 61 arquivos') { & $log $l }
            & $step 'Cenários e texturas HD'; & $log 'baixando parte 1 de 3: FF7_Lumen_Edition_HD_1.zip (1,9 GB)'; & $prog 0.42
            & $detail 'Baixando parte 1 de 3 · 1,4 de 5,2 GB · 38 MB/s'
        }
        Update-UI
        $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
        $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$win.ActualWidth * 1.5), ([int]$win.ActualHeight * 1.5), 144, 144, ([Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($win.Content)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
        $fs = [IO.File]::Create($Captura); $enc.Save($fs); $fs.Close()
        $win.Close()
    })
}

[void]$win.ShowDialog()
