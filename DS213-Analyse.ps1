[CmdletBinding()]
param([string]$Path,[switch]$Demo,[switch]$SelfTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
[xml]$x=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Title="DS213 Studio · Analyse" Width="1080" Height="685" MinWidth="720" MinHeight="540" WindowStartupLocation="CenterScreen" Background="#0B1120" Foreground="#E8F0FB" FontFamily="Segoe UI" FontSize="14">
<Window.Resources><Style TargetType="Button"><Setter Property="Padding" Value="13,6"/><Setter Property="Margin" Value="0,0,9,6"/><Setter Property="MinHeight" Value="34"/></Style></Window.Resources>
<Grid Margin="24">
 <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
 <StackPanel>
  <TextBlock Text="Messlabor" FontSize="30" FontWeight="Bold"/>
  <TextBlock Name="Metadata" Foreground="#A8B9D2" TextWrapping="Wrap" Margin="0,5,0,14"/>
 </StackPanel>
 <WrapPanel Grid.Row="1">
  <Button Name="OpenFile" Content="Aufnahme öffnen…"/><Button Name="SaveCsv" Content="CSV exportieren…" IsEnabled="False"/>
  <Button Name="ZoomIn" Content="Auswahl vergrößern" IsEnabled="False"/><Button Name="ZoomOut" Content="Ganzes Fenster" IsEnabled="False"/>
  <TextBlock Text="Kanal A" Foreground="#64DEF7" Margin="15,8,12,0"/><TextBlock Text="Kanal B" Foreground="#FFD16D" Margin="0,8,0,0"/>
 </WrapPanel>
 <Border Grid.Row="2" Background="#101B2D" CornerRadius="14" BorderBrush="#243651" BorderThickness="1" Padding="12" Margin="0,6,0,10">
  <Canvas Name="Plot" ClipToBounds="True" Background="#101B2D"/>
 </Border>
 <Grid Grid.Row="3">
  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="18"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
  <TextBlock Text="Cursor 1" Margin="0,0,10,0"/><Slider Grid.Column="1" Name="CursorA" Minimum="0" Maximum="1" TickFrequency="1" IsSnapToTickEnabled="True" IsEnabled="False"/>
  <TextBlock Grid.Column="3" Text="Cursor 2" Margin="0,0,10,0"/><Slider Grid.Column="4" Name="CursorB" Minimum="0" Maximum="1" TickFrequency="1" IsSnapToTickEnabled="True" IsEnabled="False"/>
 </Grid>
 <StackPanel Grid.Row="4" Margin="0,12,0,0">
  <TextBlock Name="Reading" FontFamily="Consolas" TextWrapping="Wrap" Foreground="#D8E6FC" MinHeight="57"/>
  <TextBlock Name="Status" TextWrapping="Wrap" Foreground="#A8B9D2" Margin="0,7,0,0"/>
 </StackPanel>
</Grid>
</Window>
'@
$window=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($x))
$ui=@{}
foreach($n in 'Metadata','OpenFile','SaveCsv','ZoomIn','ZoomOut','Plot','CursorA','CursorB','Reading','Status'){$ui[$n]=$window.FindName($n)}
$rec=$null;$first=0;$last=0;$loading=$false
$grid=[Windows.Media.BrushConverter]::new().ConvertFromString('#243651')
$cyan=[Windows.Media.BrushConverter]::new().ConvertFromString('#64DEF7')
$gold=[Windows.Media.BrushConverter]::new().ConvertFromString('#FFD16D')
$marker=[Windows.Media.BrushConverter]::new().ConvertFromString('#CCDBF0')
function Draw {
    $canvas=$ui.Plot;$w=$canvas.ActualWidth;$h=$canvas.ActualHeight
    if($w -lt 4 -or $h -lt 4){return}
    $canvas.Children.Clear()
    for($i=0;$i -le 8;$i++){
        $l=[Windows.Shapes.Line]::new();$l.X1=0;$l.X2=$w;$l.Y1=1+($h-2)*$i/8;$l.Y2=$l.Y1;$l.Stroke=$grid;$null=$canvas.Children.Add($l)
    }
    for($i=0;$i -le 10;$i++){
        $l=[Windows.Shapes.Line]::new();$l.X1=1+($w-2)*$i/10;$l.X2=$l.X1;$l.Y1=0;$l.Y2=$h;$l.Stroke=$grid;$null=$canvas.Children.Add($l)
    }
    if(!$script:rec){return}
    $dx=($w-2)/[Math]::Max(1,$script:last-$script:first);$dy=($h-2)/255.0
    foreach($k in 'A','B'){
        $line=[Windows.Shapes.Polyline]::new()
        $line.Stroke=if($k -eq 'A'){$cyan}else{$gold}
        $line.StrokeThickness=2
        for($i=$script:first;$i -le $script:last;$i++){
            $line.Points.Add([Windows.Point]::new(1+$dx*($i-$script:first),1+$dy*(255-[int]$script:rec.$k[$i])))
        }
        $null=$canvas.Children.Add($line)
    }
    foreach($v in [int]$ui.CursorA.Value,[int]$ui.CursorB.Value){
        if($v -ge $script:first -and $v -le $script:last){
            $l=[Windows.Shapes.Line]::new();$l.X1=1+$dx*($v-$script:first);$l.X2=$l.X1;$l.Y1=0;$l.Y2=$h;$l.Stroke=$marker;$l.StrokeDashArray=[Windows.Media.DoubleCollection]::Parse('3,3');$null=$canvas.Children.Add($l)
        }
    }
}
function Update-Reading {
    if($script:loading -or !$script:rec){return}
    $a=[int]$ui.CursorA.Value; $b=[int]$ui.CursorB.Value
    $lo=[Math]::Min($a,$b);$hi=[Math]::Max($a,$b)
    $sa=Get-Ds213RawStats $script:rec.A $lo $hi
    $sb=Get-Ds213RawStats $script:rec.B $lo $hi
    $ui.Reading.Text=(@(
       ('Cursor {0} → {1}  |  Abstand {2} Samples  |  Ansicht {3}–{4}' -f $a,$b,($b-$a),$script:first,$script:last)
       ('A  Δ {0:+0;-0;0}   Min–Max {1}–{2}   Spitze–Spitze {3}   Ø {4:N1}   RMS {5:N1}' -f ([int]$script:rec.A[$b]-[int]$script:rec.A[$a]),$sa.Minimum,$sa.Maximum,$sa.PeakToPeak,$sa.Mean,$sa.RawRms)
       ('B  Δ {0:+0;-0;0}   Min–Max {1}–{2}   Spitze–Spitze {3}   Ø {4:N1}   RMS {5:N1}' -f ([int]$script:rec.B[$b]-[int]$script:rec.B[$a]),$sb.Minimum,$sb.Maximum,$sb.PeakToPeak,$sb.Mean,$sb.RawRms)
    ) -join [Environment]::NewLine)
    Draw
}
function Present($candidate){
    $script:rec=ConvertTo-Ds213Recording $candidate
    $script:first=0;$script:last=[int]$script:rec.Count-1;$script:loading=$true
    $ui.CursorA.Maximum=$script:last;$ui.CursorB.Maximum=$script:last
    $ui.CursorA.Value=0;$ui.CursorB.Value=$script:last;$script:loading=$false
    $ui.CursorA.IsEnabled=$true;$ui.CursorB.IsEnabled=$true;$ui.SaveCsv.IsEnabled=$true
    $ui.ZoomIn.IsEnabled=$true;$ui.ZoomOut.IsEnabled=$true
    $source=if($script:rec.Origin -eq 'demo'){'DEMO · synthetisches Signal'}else{'GERÄT · vollständiges erfasstes Softwarefenster'}
    $ui.Metadata.Text="$source   |   $($script:rec.Count) Samples je Kanal   |   Block $($script:rec.Publication)"
    $ui.Status.Text='X: Sampleindex · Y und Statistik: rohe ADC-Codes (RMS einschließlich Offset). Volt, Frequenz und Zeitabstand nicht verifiziert.'
    Update-Reading
}
$ui.Plot.Add_SizeChanged({Draw})
$ui.CursorA.Add_ValueChanged({Update-Reading})
$ui.CursorB.Add_ValueChanged({Update-Reading})
$ui.OpenFile.Add_Click({
    $dlg=[Microsoft.Win32.OpenFileDialog]::new();$dlg.Filter='DS213-Aufnahme (*.ds213rec)|*.ds213rec'
    if($dlg.ShowDialog($window)){try{Present (Import-Ds213Recording $dlg.FileName)}catch{$ui.Status.Text='Datei nicht geöffnet: '+$_.Exception.Message}}
})
$ui.SaveCsv.Add_Click({
    $dlg=[Microsoft.Win32.SaveFileDialog]::new();$dlg.Filter='CSV (*.csv)|*.csv';$dlg.DefaultExt='.csv';$dlg.AddExtension=$true
    if($dlg.ShowDialog($window)){try{Export-Ds213RecordingCsv $script:rec $dlg.FileName -Overwrite; $ui.Status.Text='CSV exportiert: Sampleindex und beide unkalibrierten ADC-Kanäle.'}catch{$ui.Status.Text='CSV nicht gespeichert: '+$_.Exception.Message}}
})
$ui.ZoomIn.Add_Click({
    $lo=[int][Math]::Min($ui.CursorA.Value,$ui.CursorB.Value);$hi=[int][Math]::Max($ui.CursorA.Value,$ui.CursorB.Value)
    if($hi-$lo -ge 1){$script:first=$lo;$script:last=$hi;Update-Reading}
})
$ui.ZoomOut.Add_Click({$script:first=0;$script:last=[int]$script:rec.Count-1;Update-Reading})
$ui.Metadata.Text='Aufnahme öffnen und ohne verbundenes Gerät auswerten.'
if($Path){Present (Import-Ds213Recording $Path)}
elseif($Demo -or $SelfTest){Present (New-Ds213DemoRecording)}
if($SelfTest){
    $window.Show();$window.UpdateLayout()
    $i1=if($Path){1}else{125};$i2=if($Path){[Math]::Min(150,$rec.Count-1)}else{150}
    $ui.CursorA.Value=$i1;$ui.CursorB.Value=$i2
    $ui.ZoomIn.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    $wanted=Get-Ds213RawStats $rec.A $i1 $i2
    $expected='Min–Max {0}–{1}' -f $wanted.Minimum,$wanted.Maximum
    if($first -ne $i1 -or $last -ne $i2 -or $ui.Plot.Children.Count -ne 24 -or !$ui.Reading.Text.Contains($expected) -or (!$Path -and !$ui.Reading.Text.Contains('255'))){throw 'Analyseansicht hat Auswahl oder Messwerte nicht korrekt dargestellt.'}
    $window.Close()
    'DS213_ANALYSE_SELFTEST_OK'
    return
}
$null=$window.ShowDialog()
