# FINAL FANTASY VII: Lumen Edition (Lumen Connection) - funcoes compartilhadas.
$gameName = 'FINAL FANTASY VII Steam Edition'
$marker = 'ff7\workingdir\data\field\flevel.lgp'
$manifestName = 'lumen_remaster.json'

function Find-Game {
    $cands = @()
    foreach ($k in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        try {
            $p = Get-ItemProperty -Path $k -ErrorAction Stop
            foreach ($v in 'SteamPath', 'InstallPath') { if ($p.$v) { $cands += $p.$v } }
        } catch {}
    }
    $libs = @()
    foreach ($s in $cands) {
        $libs += $s
        $vdf = Join-Path $s 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $libs += $m.Groups[1].Value.Replace('\\', '\')
            }
        }
    }
    foreach ($l in ($libs | Select-Object -Unique)) {
        $g = Join-Path $l "steamapps\common\$gameName"
        if (Test-Path (Join-Path $g $marker)) { return $g }
    }
    return $null
}

function Test-GameFolder([string]$g) {
    return ($g -and (Test-Path (Join-Path $g $marker)))
}

function Test-GameRunning {
    return [bool](Get-Process -Name 'FFVII', 'FFVII_LAUNCHER', 'ff7_en' -ErrorAction SilentlyContinue)
}

function Get-WorkingDir([string]$game) { return (Join-Path $game 'ff7\workingdir') }

# ---- manifesto: tudo o que o instalador cria fica registrado para a desinstalacao ----
function Read-Manifest([string]$game) {
    $p = Join-Path (Get-WorkingDir $game) $manifestName
    if (Test-Path $p) {
        $o = Get-Content $p -Raw | ConvertFrom-Json
        $files = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($f in @($o.files)) { if ($f) { [void]$files.Add($f) } }
        $backups = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($f in @($o.backups)) { if ($f) { [void]$backups.Add($f) } }
        # conteudos: conteúdo grande já instalado inteiro -> versão em que esse conteúdo mudou pela última vez
        $cont = @{}
        if ($o.conteudos) { foreach ($pp in $o.conteudos.PSObject.Properties) { $cont[$pp.Name] = [string]$pp.Value } }
        return @{ files = $files; backups = $backups; version = $o.version; anterior = $o.version; conteudos = $cont }
    }
    return @{ files = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
              backups = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); version = ''; anterior = ''; conteudos = @{} }
}

function Save-Manifest([string]$game, $m) {
    $p = Join-Path (Get-WorkingDir $game) $manifestName
    $o = [ordered]@{ version = $m.version; conteudos = $(if ($m.conteudos) { $m.conteudos } else { @{} }); files = @($m.files | Sort-Object); backups = @($m.backups | Sort-Object) }
    [IO.File]::WriteAllText($p, ($o | ConvertTo-Json -Depth 3), (New-Object Text.UTF8Encoding $false))
}

# Antes de escrever em $rel: se ja existir um arquivo que nao e nosso, guarda uma copia.
function Backup-Foreign([string]$game, $m, [string]$rel) {
    $dst = Join-Path $game $rel
    if ((Test-Path -LiteralPath $dst) -and -not $m.files.Contains($rel)) {
        $bak = Join-Path (Join-Path $game 'backup_lumen_remaster') $rel
        if (-not (Test-Path -LiteralPath $bak)) {
            New-Item -ItemType Directory -Force -Path (Split-Path $bak) | Out-Null
            Copy-Item -LiteralPath $dst -Destination $bak
            [void]$m.backups.Add($rel)
        }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
    return $dst
}

# Copia um arquivo para dentro do jogo.
function Install-File([string]$game, $m, [string]$src, [string]$rel) {
    $dst = Backup-Foreign $game $m $rel
    Copy-Item -LiteralPath $src -Destination $dst -Force
    [void]$m.files.Add($rel)
}

# Extrai um .zip do pacote direto para dentro do jogo (pasta relativa $relDir).
function Install-Zip([string]$game, $m, [string]$zip, [string]$relDir, [scriptblock]$progress) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $z = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $entries = @($z.Entries | Where-Object { $_.Name })
        $i = 0
        foreach ($e in $entries) {
            $rel = Join-Path $relDir $e.FullName.Replace('/', '\')
            $dst = Backup-Foreign $game $m $rel
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dst, $true)
            [void]$m.files.Add($rel)
            $i++
            if ($progress -and ($i % 100 -eq 0 -or $i -eq $entries.Count)) { & $progress $i $entries.Count }
        }
        return $entries.Count
    } finally { $z.Dispose() }
}

# Baixa $url para $dst conferindo tamanho e SHA-256. Se o arquivo ja estiver la e certo, nao baixa de novo.
# $progress recebe (bytes baixados, total).
function Get-Download([string]$url, [string]$dst, [long]$size, [string]$sha, [scriptblock]$progress) {
    if ((Test-Path -LiteralPath $dst) -and (Get-Item -LiteralPath $dst).Length -eq $size -and
        (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -eq $sha.ToUpper()) { return }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
    $req = [Net.HttpWebRequest]::Create($url)
    $req.UserAgent = 'LumenConnection-FF7LumenEdition'
    $req.Timeout = 30000; $req.ReadWriteTimeout = 60000
    $resp = $req.GetResponse()
    $in = $resp.GetResponseStream()
    $out = [IO.File]::Create($dst)
    try {
        $buf = New-Object byte[] (1MB)
        $done = [long]0; $next = [long]0
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $out.Write($buf, 0, $n); $done += $n
            if ($progress -and $done -ge $next) { & $progress $done $size; $next = $done + 4MB }
        }
    } finally { $out.Close(); $in.Close(); $resp.Close() }
    if ((Get-Item -LiteralPath $dst).Length -ne $size) { throw "Download incompleto: $(Split-Path $dst -Leaf). Confira a internet e tente de novo." }
    if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -ne $sha.ToUpper()) {
        Remove-Item -LiteralPath $dst -Force
        throw "O arquivo $(Split-Path $dst -Leaf) chegou corrompido. Tente de novo."
    }
}

function Format-GB([double]$bytes) { return ('{0:N1} GB' -f ($bytes / 1GB)).Replace('.', ',') }

# Copia uma arvore inteira (pasta do pacote -> pasta relativa no jogo)
function Install-Tree([string]$game, $m, [string]$srcDir, [string]$relDir, [scriptblock]$progress) {
    if (-not (Test-Path $srcDir)) { return 0 }
    $all = @(Get-ChildItem -LiteralPath $srcDir -Recurse -File)
    $i = 0
    foreach ($f in $all) {
        $rel = Join-Path $relDir $f.FullName.Substring($srcDir.Length + 1)
        Install-File $game $m $f.FullName $rel
        $i++
        if ($progress -and ($i % 200 -eq 0 -or $i -eq $all.Count)) { & $progress $i $all.Count }
    }
    return $all.Count
}
