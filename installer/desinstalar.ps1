# FINAL FANTASY VII: Lumen Edition - desinstalador.
# Remove tudo o que o instalador colocou (lista em ff7\workingdir\lumen_remaster.json),
# devolve arquivos que ele tinha substituído e, se você quiser, desfaz a tradução.
# Seus saves da Lumen Edition (ff7\workingdir\save) NÃO são apagados.
param([string]$Pasta, [switch]$SemJanela, [switch]$RemoverTraducao, [string]$Captura)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here 'comum.ps1')
$desk = [Environment]::GetFolderPath('Desktop')
$atalhos = @((Join-Path $desk 'FINAL FANTASY VII Lumen Edition.lnk'), (Join-Path $desk 'FINAL FANTASY VII Remaster PT-BR.lnk'))

function Invoke-Uninstall([string]$game, [bool]$tirarTraducao, [scriptblock]$log) {
    if (Test-GameRunning) { throw 'Feche o jogo antes de remover.' }
    $m = Read-Manifest $game
    $n = 0
    foreach ($rel in $m.files) {
        $p = Join-Path $game $rel
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; $n++ }
    }
    & $log "arquivos removidos: $n"
    $bakRoot = Join-Path $game 'backup_lumen_remaster'
    foreach ($rel in $m.backups) {
        $b = Join-Path $bakRoot $rel
        if (Test-Path -LiteralPath $b) { Copy-Item -LiteralPath $b -Destination (Join-Path $game $rel) -Force; & $log "restaurado: $rel" }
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
    foreach ($a in $atalhos) { if (Test-Path -LiteralPath $a) { Remove-Item -LiteralPath $a -Force; & $log 'atalho removido' } }

    if ($tirarTraducao) {
        $backup = Join-Path $game 'backup_traducao_ptbr'
        if (Test-Path $backup) {
            Get-ChildItem -Path $backup -Recurse -File | ForEach-Object {
                $rel = $_.FullName.Substring($backup.Length + 1)
                Copy-Item $_.FullName (Join-Path $game $rel) -Force
                & $log "inglês restaurado: $rel"
            }
        } else { & $log 'tradução: nenhuma cópia do original encontrada, nada a desfazer' }
    }
}

function Resolve-Game {
    $g = if ($Pasta) { $Pasta } else { Find-Game }
    if (Test-GameFolder $g) { return $g }
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Escolha a pasta '$gameName' (onde fica o FFVII.exe)"
    if ($dlg.ShowDialog() -eq 'OK' -and (Test-GameFolder $dlg.SelectedPath)) { return $dlg.SelectedPath }
    return $null
}

# ------------------------------------------------------------------ modo texto
if ($SemJanela) {
    $game = Resolve-Game
    if (-not $game) { Write-Host 'Jogo não encontrado.'; exit 1 }
    Invoke-Uninstall $game $RemoverTraducao.IsPresent { param($s) Write-Host "  $s" }
    Write-Host 'Lumen Edition removida. Seus saves continuam em ff7\workingdir\save.' -ForegroundColor Green
    exit 0
}

# ------------------------------------------------------------------ janela (WPF)
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
function Track([string]$s) { return ($s.ToCharArray() -join [char]0x200A) }
$game = if ($Captura) { if ($Pasta) { $Pasta } else { Find-Game } } else { Resolve-Game }
if (-not $game) { exit 1 }
$m = Read-Manifest $game
$instalado = $m.files.Count -gt 0
$temTraducao = Test-Path (Join-Path $game 'backup_traducao_ptbr')

$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Remover FINAL FANTASY VII: Lumen Edition · Lumen Connection"
        Width="760" Height="590" WindowStartupLocation="CenterScreen"
        WindowStyle="None" ResizeMode="CanMinimize" Background="#0A0A0A"
        UseLayoutRounding="True" SnapsToDevicePixels="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <ResourceDictionary Source="TEMA_URI"/>
  </Window.Resources>
  <Border BorderBrush="#26FFFFFF" BorderThickness="1" Background="#0A0A0A">
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="214"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="92"/>
      </Grid.RowDefinitions>

      <Grid x:Name="Header" Background="#0A0A0A" ClipToBounds="True">
        <Image x:Name="Banner" Stretch="UniformToFill" VerticalAlignment="Top" Height="198" Opacity="0.55"/>
        <Rectangle Height="198" VerticalAlignment="Top">
          <Rectangle.Fill>
            <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
              <GradientStop Color="#990A0A0A" Offset="0"/>
              <GradientStop Color="#000A0A0A" Offset="0.3"/>
              <GradientStop Color="#FF0A0A0A" Offset="1"/>
            </LinearGradientBrush>
          </Rectangle.Fill>
        </Rectangle>
        <Image x:Name="Logo" Width="150" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="40,22,0,0"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
          <Button x:Name="BtnMin" Style="{StaticResource Chrome}" Content="&#xE921;"/>
          <Button x:Name="BtnClose" Style="{StaticResource Chrome}" Content="&#xE8BB;"/>
        </StackPanel>
        <Grid VerticalAlignment="Bottom" Margin="40,0,40,4">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <Rectangle Width="4" Fill="{StaticResource Orange}" Margin="0,4,18,4"/>
          <StackPanel Grid.Column="1">
            <TextBlock FontFamily="{StaticResource Display}" FontSize="30" Foreground="White" Text="$(Track 'REMOVER A LUMEN EDITION')"/>
            <TextBlock FontFamily="{StaticResource Display}" FontSize="12" Foreground="#B3FFFFFF" Margin="2,2,0,0" Text="$(Track 'FINAL FANTASY VII  ·  EDIÇÃO STEAM')"/>
          </StackPanel>
        </Grid>
      </Grid>

      <StackPanel x:Name="Body" Grid.Row="1" Margin="40,22,40,8">
        <StackPanel Orientation="Horizontal" Margin="0,0,0,14">
          <Rectangle Width="40" Height="1" Fill="{StaticResource Orange}" VerticalAlignment="Center"/>
          <TextBlock Style="{StaticResource Label}" Foreground="{StaticResource Orange}" Margin="12,0,0,0" Text="$(Track 'O QUE ACONTECE')"/>
        </StackPanel>
        <ItemsControl x:Name="Plan">
          <ItemsControl.ItemTemplate>
            <DataTemplate>
              <Grid Margin="0,0,0,10">
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="34"/>
                  <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <TextBlock FontFamily="Cascadia Mono, Consolas" FontSize="11" Foreground="#F97316" Text="{Binding Num}" VerticalAlignment="Center"/>
                <TextBlock Grid.Column="1" FontFamily="{StaticResource Text}" FontSize="13" Foreground="#CCFFFFFF" Text="{Binding Text}" TextWrapping="Wrap"/>
              </Grid>
            </DataTemplate>
          </ItemsControl.ItemTemplate>
        </ItemsControl>
        <CheckBox x:Name="OptTrad" Style="{StaticResource Option}" Margin="0,8,0,0">
          <StackPanel><TextBlock Style="{StaticResource OptTitle}" Text="Remover também a tradução PT-BR"/>
            <TextBlock x:Name="OptTradDesc" Style="{StaticResource OptDesc}" Text="Volta os textos do jogo para o inglês original."/></StackPanel>
        </CheckBox>
        <TextBox x:Name="Log" Visibility="Collapsed" Height="150" Margin="0,14,0,0" Background="#05FFFFFF" BorderBrush="#1AFFFFFF" BorderThickness="1"
                 Foreground="#99FFFFFF" Padding="12,10" FontFamily="Cascadia Mono, Consolas" FontSize="11" IsReadOnly="True"
                 TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
      </StackPanel>

      <Grid Grid.Row="2">
        <Rectangle Height="1" Fill="#1AFFFFFF" VerticalAlignment="Top"/>
        <Grid Margin="40,0,40,0" VerticalAlignment="Center">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <StackPanel VerticalAlignment="Center" Margin="0,0,24,0">
            <StackPanel Orientation="Horizontal">
              <Ellipse x:Name="Dot" Width="7" Height="7" Fill="#22C55E" VerticalAlignment="Center" Margin="0,0,8,0"/>
              <TextBlock x:Name="StatusLabel" Style="{StaticResource Label}" Text="$(Track 'SEUS SAVES FICAM GUARDADOS')"/>
            </StackPanel>
            <TextBlock x:Name="StatusText" FontFamily="{StaticResource Text}" FontSize="13" Foreground="#CCFFFFFF" Margin="0,5,0,0" TextTrimming="CharacterEllipsis"/>
          </StackPanel>
          <Button x:Name="BtnCancel" Grid.Column="1" Style="{StaticResource Ghost}" Height="50" Margin="0,0,12,0" Content="$(Track 'CANCELAR')"/>
          <Button x:Name="BtnGo" Grid.Column="2" Style="{StaticResource Primary}" MinWidth="180">
            <TextBlock x:Name="GoText" Text="$(Track 'REMOVER')"/>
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
foreach ($n in 'Header', 'Banner', 'Logo', 'BtnMin', 'BtnClose', 'Plan', 'OptTrad', 'OptTradDesc', 'Log', 'Dot', 'StatusLabel', 'StatusText', 'BtnCancel', 'BtnGo', 'GoText') {
    $ui[$n] = $win.FindName($n)
}
function Get-Bitmap([string]$path) {
    $b = New-Object Windows.Media.Imaging.BitmapImage
    $b.BeginInit(); $b.UriSource = New-Object Uri($path); $b.CacheOption = 'OnLoad'; $b.EndInit()
    return $b
}
$ui.Banner.Source = Get-Bitmap (Join-Path $here 'assets\banner.jpg')
$ui.Logo.Source = Get-Bitmap (Join-Path $here 'assets\lumen.png')
$win.Icon = Get-Bitmap (Join-Path $here 'assets\lumen.ico')
$ui.Header.Add_MouseLeftButtonDown({ $win.DragMove() })
$ui.BtnMin.Add_Click({ $win.WindowState = 'Minimized' })
$ui.BtnClose.Add_Click({ $win.Close() })
$ui.BtnCancel.Add_Click({ $win.Close() })

$plan = @(
    [pscustomobject]@{ Num = '01'; Text = "Apaga os $($m.files.Count) arquivos que o instalador colocou (FFNx, fonte, cenários e texturas HD, personagens 3D)." }
    [pscustomobject]@{ Num = '02'; Text = 'Devolve os arquivos do jogo que tinham sido substituídos e apaga o atalho da Área de Trabalho.' }
    [pscustomobject]@{ Num = '03'; Text = 'O botão Jogar da Steam segue abrindo o jogo original. Seus saves da Lumen Edition ficam guardados.' }
)
$ui.Plan.ItemsSource = $plan
$ui.StatusText.Text = $game
if (-not $temTraducao) { $ui.OptTrad.IsEnabled = $false; $ui.OptTradDesc.Text = 'A tradução não está instalada neste jogo.' }
if (-not $instalado) {
    $ui.Dot.Fill = '#F97316'; $ui.StatusLabel.Text = Track 'NADA DA LUMEN EDITION NESTE JOGO'
    if (-not $temTraducao) { $ui.BtnGo.IsEnabled = $false }
}

function Update-UI { $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background) }
$log = { param($s) $ui.Log.AppendText("$s`r`n"); $ui.Log.ScrollToEnd(); Update-UI }
$script:feito = $false
$ui.BtnGo.Add_Click({
    if ($script:feito) { $win.Close(); return }
    if (Test-GameRunning) { [Windows.MessageBox]::Show('Feche o jogo antes de remover.', 'FF7 Lumen Edition') | Out-Null; return }
    $ui.BtnGo.IsEnabled = $false; $ui.BtnCancel.IsEnabled = $false; $ui.OptTrad.IsEnabled = $false
    $ui.Log.Visibility = 'Visible'; $ui.GoText.Text = Track 'REMOVENDO'; Update-UI
    try {
        Invoke-Uninstall $game ([bool]$ui.OptTrad.IsChecked) $log
        $ui.StatusLabel.Text = Track 'LUMEN EDITION REMOVIDA'; $ui.StatusLabel.Foreground = '#F97316'
        $ui.StatusText.Text = 'Seus saves continuam em ff7\workingdir\save.'
        $ui.GoText.Text = Track 'FECHAR'; $script:feito = $true
    } catch {
        $ui.Dot.Fill = '#DC2626'; $ui.StatusLabel.Text = Track 'A REMOÇÃO PAROU'; $ui.StatusLabel.Foreground = '#DC2626'
        $ui.StatusText.Text = $_.Exception.Message
        & $log ('ERRO: ' + $_.Exception.Message)
        $ui.GoText.Text = Track 'TENTAR DE NOVO'; $ui.BtnCancel.IsEnabled = $true
    }
    $ui.BtnGo.IsEnabled = $true
})

if ($Captura) {
    $win.Add_ContentRendered({
        Update-UI
        $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$win.ActualWidth * 1.5), ([int]$win.ActualHeight * 1.5), 144, 144, ([Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($win.Content)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
        $fs = [IO.File]::Create($Captura); $enc.Save($fs); $fs.Close()
        $win.Close()
    })
}
[void]$win.ShowDialog()
