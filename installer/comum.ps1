# FF7 Remaster PT-BR (Lumen Connection) - funcoes compartilhadas.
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
        return @{ files = $files; backups = $backups; version = $o.version }
    }
    return @{ files = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
              backups = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase); version = '' }
}

function Save-Manifest([string]$game, $m) {
    $p = Join-Path (Get-WorkingDir $game) $manifestName
    $o = [ordered]@{ version = $m.version; files = @($m.files | Sort-Object); backups = @($m.backups | Sort-Object) }
    [IO.File]::WriteAllText($p, ($o | ConvertTo-Json -Depth 3), (New-Object Text.UTF8Encoding $false))
}

# Copia um arquivo para dentro do jogo. Se ja existir um arquivo que nao e nosso, guarda copia.
function Install-File([string]$game, $m, [string]$src, [string]$rel) {
    $dst = Join-Path $game $rel
    $bakRoot = Join-Path $game 'backup_lumen_remaster'
    if ((Test-Path $dst) -and -not $m.files.Contains($rel)) {
        $bak = Join-Path $bakRoot $rel
        if (-not (Test-Path $bak)) {
            New-Item -ItemType Directory -Force -Path (Split-Path $bak) | Out-Null
            Copy-Item -LiteralPath $dst -Destination $bak
            [void]$m.backups.Add($rel)
        }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
    Copy-Item -LiteralPath $src -Destination $dst -Force
    [void]$m.files.Add($rel)
}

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
