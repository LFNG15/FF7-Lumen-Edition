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
    if (Test-Path $win) {
        # Larguras das letras: o ff7_en.exe abre data\kernel\window.bin e, sem ele, o FFNx usa o do
        # lang-en, cuja tabela dá largura 8 a m/M/w/W (as letras encavalam). O do lang-ja é igual,
        # só com a tabela clássica do PC (m = 11). O guia do FFNx copia como 'windows.bin' (mantido).
        Install-File $game $m $win "$wd\data\kernel\windows.bin"
        Install-File $game $m $win "$wd\data\kernel\window.bin"
    }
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

# Personagens 3D do NiNoStyle: baixados na instalação, sem conta e sem escolher pasta. Os pacotes são os
# do catálogo do 7th Heaven (um .iro dentro de um .7z), copiados sem alteração na release "ninostyle" do
# GitHub. Cada pacote lista as fontes em ordem (nino.json): o .iro dentro de um .zip (abre em qualquer
# Windows), o .7z no GitHub e o servidor do catálogo. A seleção fixa de pastas (padrões do autor) fica em nino.json.
$ninoPath = Join-Path $here 'nino.json'
$Nino = if (Test-Path $ninoPath) { Get-Content $ninoPath -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }
function Get-NinoBytes { $b = [long]0; if ($Nino) { foreach ($p in $Nino.pacotes) { $b += [long]$p.fontes[0].bytes } }; return $b }

function Expand-NinoArquivo([string]$arq, [string]$dst) {
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    if ($arq.EndsWith('.zip')) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($arq, $dst)
        return
    }
    # .7z (LZMA2): o tar do Windows 11 abre; o do Windows 10 não tem LZMA (por isso o .zip vem primeiro)
    $ErrorActionPreference = 'Continue'   # no PowerShell 5.1, texto no stderr de um .exe viraria exceção
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if (Test-Path $tar) {
        & $tar -xf $arq -C $dst 2>$null
        if ($LASTEXITCODE -eq 0) { return }
    }
    throw 'este Windows não abre pacotes .7z.'
}

function Install-NinoPacote([string]$game, $m, $pk, [scriptblock]$log, [scriptblock]$prog, [scriptblock]$detail) {
    if (-not ('Iro' -as [type])) { Add-Type -Path (Join-Path $here 'Iro.cs') }
    $tmp = Join-Path $env:TEMP 'lumen_ff7_remaster\nino'
    $ext = Join-Path $tmp $pk.nome
    $ninoDet = $detail; $ninoProg = $prog; $ninoNome = $pk.nome
    $fontes = @($pk.fontes)
    try {
        $iro = $null
        for ($k = 0; $k -lt $fontes.Count -and -not $iro; $k++) {
            $fo = $fontes[$k]
            $arq = Join-Path $tmp ($pk.nome + [IO.Path]::GetExtension(([Uri]$fo.url).AbsolutePath))
            $t0 = [DateTime]::Now
            $cb = {
                param($d, $t)
                $s = ([DateTime]::Now - $t0).TotalSeconds
                $vel = if ($s -gt 1) { ' · {0:N0} MB/s' -f ($d / 1MB / $s) } else { '' }
                & $ninoDet ("Baixando personagens ($ninoNome) · {0:N0} de {1:N0} MB$vel" -f ($d / 1MB), ($t / 1MB))
                & $ninoProg (0.6 * $d / [math]::Max(1, $t))
            }.GetNewClosure()
            try {
                Get-Download $fo.url $arq ([long]$fo.bytes) $fo.sha256 $cb
                & $detail "Abrindo pacote ($($pk.nome))"
                Remove-Item -LiteralPath $ext -Recurse -Force -ErrorAction SilentlyContinue
                Expand-NinoArquivo $arq $ext
                $p = Join-Path $ext $pk.iro
                if (-not (Test-Path -LiteralPath $p)) { throw "o pacote não trouxe $($pk.iro)." }
                $iro = $p
            } catch {
                if ($k -eq $fontes.Count - 1) { throw }
                $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }
                & $log "fonte $($k + 1) dos personagens ($($pk.nome)) falhou ($($ex.Message)); tentando a próxima"
            } finally {
                Remove-Item -LiteralPath $arq -Force -ErrorAction SilentlyContinue
            }
        }
        $sel = [Iro]::Select($iro, [string[]]@($pk.pastas))
        if ($sel.Count -eq 0) { throw 'nenhum modelo encontrado no pacote (o pacote mudou no servidor).' }
        & $detail "Instalando personagens ($($pk.nome))"
        $src = [IO.File]::OpenRead($iro)
        try {
            $i = 0
            foreach ($it in $sel) {
                $rel = 'ff7\workingdir\direct\' + $it.Rel
                $dst = Backup-Foreign $game $m $rel
                [Iro]::Copy($src, $it, $dst)
                [void]$m.files.Add($rel)
                $i++
                if ($i % 200 -eq 0 -or $i -eq $sel.Count) { & $prog (0.6 + 0.4 * $i / $sel.Count) }
            }
        } finally { $src.Dispose() }
        return $sel
    } finally {
        Remove-Item -LiteralPath $ext -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-Nino([string]$game, $m, [scriptblock]$log, [scriptblock]$prog, [scriptblock]$detail) {
    if (-not $Nino) { throw 'nino.json não está neste pacote.' }
    $total = [double](Get-NinoBytes); $antes = [double]0
    $bases = @{}   # pacote do jogo (char, battle...) -> nomes de textura trocados pelos modelos novos
    $n = 0
    foreach ($pk in $Nino.pacotes) {
        $peso = [double]$pk.fontes[0].bytes / $total; $ini = $antes
        # closure: dentro de Install-NinoPacote o nome $prog é o próprio parâmetro (chamaria a si mesmo)
        $progTotal = $prog
        $sub = { param($f) & $progTotal ($ini + $peso * $f) }.GetNewClosure()
        $sel = Install-NinoPacote $game $m $pk $log $sub $detail
        $n += $sel.Count
        foreach ($it in $sel) {
            $pack, $nome = $it.Rel.Split('\', 2)
            if (-not $nome -or $nome.Contains('\')) { continue }
            $e = [IO.Path]::GetExtension($nome)
            if ($e -and $e -ne '.tex') { continue }
            if (-not $bases[$pack]) { $bases[$pack] = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase) }
            [void]$bases[$pack].Add([IO.Path]::GetFileNameWithoutExtension($nome))
        }
        $antes += $peso
    }
    & $log "modelos NiNoStyle: $n arquivos"
    # nossas texturas ampliadas dos modelos originais não podem cobrir as dos modelos novos
    $tex = Join-Path $game 'ff7\workingdir\mods\Textures'
    $removed = 0
    foreach ($pack in $bases.Keys) {
        $pd = Join-Path $tex $pack
        if (-not (Test-Path -LiteralPath $pd)) { continue }
        foreach ($png in [IO.Directory]::GetFiles($pd, '*.png')) {
            $b = [IO.Path]::GetFileNameWithoutExtension($png)
            $u = $b.LastIndexOf('_')
            if ($u -lt 1 -or -not $bases[$pack].Contains($b.Substring(0, $u))) { continue }
            $rel = $png.Substring($game.Length).TrimStart('\')
            Remove-Item -LiteralPath $png -Force
            [void]$m.files.Remove($rel); $removed++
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
        return @{ Local = $null; Partes = $partes; Bytes = $bytes; Desde = [string]$Pacotes.conteudos.$nome.desde }
    }
    return $null
}

# Conteúdo que não mudou desde a versão já instalada não é baixado de novo (10,7 GB). Vale se o manifesto
# registra esse conteúdo inteiro na mesma versão e os arquivos dele continuam lá. Instalações da 0.1.1
# (sem esse registro) contam se trazem pelo menos os arquivos das partes.
function Test-ConteudoInstalado([string]$game, $m, [string]$nome, $c) {
    if (-not $c -or $c.Local -or -not $c.Desde) { return $false }
    $reg = $m.conteudos[$nome]
    if (-not $reg -and -not ($m.anterior -eq '0.1.1' -and $c.Desde -eq '0.1.1')) { return $false }
    if ($reg -and $reg -ne $c.Desde) { return $false }
    $pre = $Conteudos[$nome].Destino + '\'
    $n = 0
    foreach ($f in $m.files) {
        if (-not $f.StartsWith($pre, [StringComparison]::OrdinalIgnoreCase)) { continue }
        if (-not [IO.File]::Exists((Join-Path $game $f))) { return $false }
        $n++
    }
    if ($reg) { return ($n -gt 0) }
    $esperado = 0; foreach ($pt in $c.Partes) { $esperado += [int]$pt.arquivos }
    # tolera as texturas que modelos 3D instalados depois tiraram do manifesto
    return ($n -ge [math]::Floor($esperado * 0.95))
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
function Test-Espaco([string]$game, $opts, $m) {
    $precisa = [long]0; $temp = [long]0
    foreach ($nome in @('hd', 'videos')) {
        if (-not $opts[$(if ($nome -eq 'hd') { 'HD' } else { 'Videos' })]) { continue }
        $c = Get-Conteudo $nome
        if (-not $c -or (Test-ConteudoInstalado $game $m $nome $c)) { continue }
        if ($c.Local) { $precisa += (Get-ChildItem -LiteralPath $c.Local -Recurse -File | Measure-Object Length -Sum).Sum }
        else { $precisa += $c.Bytes; foreach ($pt in $c.Partes) { $temp = [math]::Max($temp, [long]$pt.bytes) } }
    }
    if ($opts.Nino -and $Nino) {
        # modelos instalados (~0,7 GB) e, na pasta temporária, o pacote baixado + o .iro aberto do maior
        $precisa += [long]750MB
        $temp = [math]::Max($temp, [long]850MB)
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
    $m = Read-Manifest $game
    Test-Espaco $game $opts $m
    $m.version = $Versao
    $tex = 'ff7\workingdir\mods\Textures'
    $tick = { param($i, $t) & $prog ($i / [math]::Max(1, $t)) }
    try {
        if ($opts.Traducao) { & $step 'Tradução PT-BR'; Install-Traducao $game $log }
        & $step 'Motor gráfico FFNx'; Install-FFNx $game $m $opts $log
        if ($opts.HD) {
            & $step 'Cenários e texturas HD'
            $c = Get-Conteudo 'hd'
            if (Test-ConteudoInstalado $game $m 'hd' $c) {
                & $log "cenários e texturas HD: já instalados e sem mudança desde a $($c.Desde)"
                $m.conteudos['hd'] = $c.Desde
            }
            else {
                $n = Install-Conteudo $game $m 'hd' $log $prog $detail
                & $log "cenários e texturas HD: $n arquivos"
                if ($c.Desde) { $m.conteudos['hd'] = $c.Desde }
            }
        }
        if ($opts.Videos) {
            & $step 'Vídeos em HD'
            $c = Get-Conteudo 'videos'
            if (Test-ConteudoInstalado $game $m 'videos' $c) {
                & $log "vídeos em HD: já instalados e sem mudança desde a $($c.Desde)"
                $m.conteudos['videos'] = $c.Desde
            }
            else {
                $n = Install-Conteudo $game $m 'videos' $log $prog $detail
                & $log "vídeos em HD: $n arquivos"
                if ($c.Desde) { $m.conteudos['videos'] = $c.Desde }
            }
        }
        if ($opts.Fonte) {
            & $step 'Fonte nova'
            $n = Install-Tree $game $m (Join-Path $here 'conteudo\fonte') $tex $tick
            & $log "fonte: $n arquivos"
        }
        if ($opts.Nino) {
            & $step 'Personagens 3D'
            # vem de um servidor de fora: se falhar, o resto da instalação segue
            try { Install-Nino $game $m $log $prog $detail }
            catch { & $log "AVISO: personagens 3D não instalados ($($_.Exception.Message)) O resto segue normalmente; rode o instalador de novo mais tarde." }
        }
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
    $opts = @{ Traducao = $true; Widescreen = $true; Fps30 = $true; Janela = $false; Fonte = (Test-Path (Join-Path $here 'conteudo\fonte')); HD = [bool](Get-Conteudo 'hd'); Videos = [bool](Get-Conteudo 'videos'); Nino = [bool]$Nino; Saves = $true; Atalho = $true }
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
              <TextBlock x:Name="OptNinoDesc" Style="{StaticResource OptDesc}" Text="Modelos do NiNoStyle, baixados na instalação."/></StackPanel>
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
function Set-OpcaoConteudo($chk, $desc, $c, [string]$texto, [string]$nome) {
    $chk.IsChecked = [bool]$c; $chk.IsEnabled = [bool]$c
    if (-not $c) { $desc.Text = 'Não incluídos neste pacote.' }
    elseif (-not $c.Local) {
        # já instalados e sem mudança (atualização): nada a baixar
        $m = if (Test-GameFolder $script:game) { Read-Manifest $script:game } else { $null }
        if ($m -and (Test-ConteudoInstalado $script:game $m $nome $c)) { $desc.Text = "$texto Já instalados, sem download." }
        else { $desc.Text = "$texto Download de $(Format-GB $c.Bytes) na instalação." }
    }
}
function Update-Opcoes {
    Set-OpcaoConteudo $ui.OptHD $ui.OptHDDesc $cHD 'Ampliados em 4x por IA.' 'hd'
    Set-OpcaoConteudo $ui.OptVideo $ui.OptVideoDesc $cVideos 'Ampliados em 2x por IA.' 'videos'
}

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
Update-Opcoes
function Select-Folder([string]$desc) {
    $dlg = New-Object Windows.Forms.FolderBrowserDialog
    $dlg.Description = $desc
    if ($dlg.ShowDialog() -eq 'OK') { return $dlg.SelectedPath }
    return $null
}
$ui.BtnPick.Add_Click({
    $p = Select-Folder "Escolha a pasta '$gameName' (onde fica o FFVII.exe)"
    if ($p) { $script:game = $p; Update-Game; Update-Opcoes }
})

# ---- NiNoStyle (baixado na instalação, sem escolher pasta)
$ui.OptNino.IsChecked = [bool]$Nino; $ui.OptNino.IsEnabled = [bool]$Nino
$ui.OptNinoDesc.Text = if ($Nino) { 'Modelos do NiNoStyle. Download de {0:N0} MB na instalação.' -f ((Get-NinoBytes) / 1MB) } else { 'Não incluídos neste pacote.' }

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
               Fonte = [bool]$ui.OptFont.IsChecked; HD = [bool]$ui.OptHD.IsChecked; Videos = [bool]$ui.OptVideo.IsChecked; Nino = [bool]$ui.OptNino.IsChecked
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
