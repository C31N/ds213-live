[CmdletBinding()]
param([string]$Path,[string]$ReferencePath,[switch]$Demo,[switch]$SelfTest)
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
  <TextBlock Name="Metadata" Foreground="#A8B9D2" TextWrapping="Wrap" Margin="0,5,0,6"/><TextBlock Name="CompareStatus" Foreground="#FFD16D" TextWrapping="Wrap" Margin="0,0,0,9" Visibility="Collapsed"/>
 </StackPanel>
 <WrapPanel Grid.Row="1">
  <Button Name="OpenFile" Content="Aufnahme öffnen…"/><Button Name="SaveCsv" Content="CSV exportieren…" IsEnabled="False"/>
  <Button Name="OpenRef" Content="Vergleich laden…" IsEnabled="False"/><Button Name="ClearRef" Content="Vergleich lösen" IsEnabled="False"/><Button Name="ZoomIn" Content="Auswahl vergrößern" IsEnabled="False"/><Button Name="ZoomOut" Content="Ganzes Fenster" IsEnabled="False"/>
  <TextBlock Text="Kanal A" Foreground="#64DEF7" Margin="15,8,12,0"/><TextBlock Text="Kanal B" Foreground="#FFD16D" Margin="0,8,0,0"/>
 </WrapPanel>
 <Border Grid.Row="2" Background="#101B2D" CornerRadius="14" BorderBrush="#243651" BorderThickness="1" Padding="12" Margin="0,6,0,10">
  <Grid>
   <Grid.RowDefinitions>
    <RowDefinition Height="Auto"/><RowDefinition Height="*"/>
    <RowDefinition Height="Auto"/><RowDefinition Name="RefRow" Height="0"/>
   </Grid.RowDefinitions>
   <TextBlock Name="PrimaryLabel" Text="AUFNAHME · A/B" Foreground="#A8B9D2" FontSize="12" Margin="1,0,0,4"/>
   <Canvas Grid.Row="1" Name="Plot" ClipToBounds="True" Background="#101B2D"/>
   <TextBlock Grid.Row="2" Name="RefLabel" Foreground="#FFD16D" FontSize="12" Margin="1,9,0,4" Visibility="Collapsed"/>
   <Canvas Grid.Row="3" Name="RefPlot" ClipToBounds="True" Background="#101B2D" Visibility="Collapsed"/>
  </Grid>
 </Border>
 <Grid Grid.Row="3">
  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="18"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
  <TextBlock Text="Cursor 1" Margin="0,0,10,0"/><Slider Grid.Column="1" Name="CursorA" Minimum="0" Maximum="1" TickFrequency="1" IsSnapToTickEnabled="True" IsEnabled="False"/>
  <TextBlock Grid.Column="3" Text="Cursor 2" Margin="0,0,10,0"/><Slider Grid.Column="4" Name="CursorB" Minimum="0" Maximum="1" TickFrequency="1" IsSnapToTickEnabled="True" IsEnabled="False"/>
 </Grid>
 <StackPanel Grid.Row="4" Margin="0,12,0,0">
  <TextBlock Name="Reading" FontFamily="Consolas" TextWrapping="Wrap" Foreground="#D8E6FC" MinHeight="57"/>
  <TextBlock Name="CompareReading" FontFamily="Consolas" TextWrapping="Wrap" Foreground="#A8B9D2" Visibility="Collapsed"/><TextBlock Name="Status" TextWrapping="Wrap" Foreground="#A8B9D2" Margin="0,7,0,0"/>
 </StackPanel>
</Grid>
</Window>
'@
$window=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($x))
$ui=@{}
foreach($n in 'Metadata','OpenFile','SaveCsv','OpenRef','ClearRef','ZoomIn','ZoomOut','Plot','RefPlot','RefRow','RefLabel','PrimaryLabel','CompareStatus','CompareReading','CursorA','CursorB','Reading','Status'){$ui[$n]=$window.FindName($n)}
$rec=$null;$first=0;$last=0;$loading=$false;$ref=$null;$comparison=$null
$grid=[Windows.Media.BrushConverter]::new().ConvertFromString('#243651')
$cyan=[Windows.Media.BrushConverter]::new().ConvertFromString('#64DEF7')
$gold=[Windows.Media.BrushConverter]::new().ConvertFromString('#FFD16D')
$marker=[Windows.Media.BrushConverter]::new().ConvertFromString('#CCDBF0')
function Add-Traces($Canvas,$Data,[int]$From,[int]$To,[switch]$Dashed){
    $w=$Canvas.ActualWidth;$h=$Canvas.ActualHeight
    $dx=($w-2)/[Math]::Max(1,$To-$From);$dy=($h-2)/255.0
    foreach($k in 'A','B'){
        $line=[Windows.Shapes.Polyline]::new()
        $line.Stroke=if($k -eq 'A'){$cyan}else{$gold}
        $line.StrokeThickness=if($Dashed){1.5}else{2}
        if($Dashed){$line.Opacity=0.61;$line.StrokeDashArray=[Windows.Media.DoubleCollection]::Parse('4,3')}
        for($i=$From;$i -le $To;$i++){
            $line.Points.Add([Windows.Point]::new(1+$dx*($i-$From),1+$dy*(255-[int]$Data.$k[$i])))
        }
        $null=$Canvas.Children.Add($line)
    }
}
function Draw-Panel($Canvas,$Data,[int]$From,[int]$To,[switch]$Main){
    $w=$Canvas.ActualWidth;$h=$Canvas.ActualHeight
    if($w -lt 4 -or $h -lt 4){return}
    $Canvas.Children.Clear()
    for($i=0;$i -le 8;$i++){
        $l=[Windows.Shapes.Line]::new();$l.X1=0;$l.X2=$w;$l.Y1=1+($h-2)*$i/8;$l.Y2=$l.Y1;$l.Stroke=$grid;$null=$Canvas.Children.Add($l)
    }
    for($i=0;$i -le 10;$i++){
        $l=[Windows.Shapes.Line]::new();$l.X1=1+($w-2)*$i/10;$l.X2=$l.X1;$l.Y1=0;$l.Y2=$h;$l.Stroke=$grid;$null=$Canvas.Children.Add($l)
    }
    if(!$Data){return}
    Add-Traces $Canvas $Data $From $To
    if(!$Main){return}
    if($script:comparison.CanOverlay){Add-Traces $Canvas $script:ref $From $To -Dashed}
    $dx=($w-2)/[Math]::Max(1,$To-$From)
    foreach($v in [int]$ui.CursorA.Value,[int]$ui.CursorB.Value){
        if($v -ge $From -and $v -le $To){
            $l=[Windows.Shapes.Line]::new();$l.X1=1+$dx*($v-$From);$l.X2=$l.X1;$l.Y1=0;$l.Y2=$h;$l.Stroke=$marker;$l.StrokeDashArray=[Windows.Media.DoubleCollection]::Parse('3,3');$null=$Canvas.Children.Add($l)
        }
    }
}
function Draw {
    Draw-Panel $ui.Plot $script:rec $script:first $script:last -Main
    if($script:ref -and !$script:comparison.CanOverlay){
        Draw-Panel $ui.RefPlot $script:ref 0 ([int]$script:ref.Count-1)
    }
}
function Set-Reference($Candidate) {
    $script:ref=if($Candidate){ConvertTo-Ds213Recording $Candidate}else{$null}
    $script:comparison=if($script:rec -and $script:ref){Get-Ds213Comparison $script:rec $script:ref}else{$null}
    $separate=$script:comparison -and !$script:comparison.CanOverlay
    $ui.ClearRef.IsEnabled=!!$script:ref
    $ui.CompareStatus.Visibility=if($script:ref){'Visible'}else{'Collapsed'}
    $ui.CompareReading.Visibility=if($script:comparison.CanOverlay){'Visible'}else{'Collapsed'}
    $ui.RefPlot.Visibility=if($separate){'Visible'}else{'Collapsed'}
    $ui.RefLabel.Visibility=$ui.RefPlot.Visibility
    $ui.RefRow.Height=if($separate){[Windows.GridLength]::new(1,'Star')}else{[Windows.GridLength]::new(0)}
    if($separate){
        $origin=if($script:ref.Origin -eq 'demo'){'DEMO'}else{'GERÄT'}
        $ui.RefLabel.Text="VERGLEICH · $origin · Block $($script:ref.Publication) · eigener Index 0–$($script:ref.Count-1)"
        $ui.CompareStatus.Text='Getrennte Fenster. Abweichend: '+($script:comparison.Differences -join ', ')+'. Cursor und Zoom gelten oben.'
    }elseif($script:ref){
        $ui.CompareStatus.Text="Vergleichsblock $($script:ref.Publication) gestrichelt · gleicher Sampleindex, keine Trigger- oder Zeitausrichtung."
    }else{
        $ui.CompareStatus.Text='';$ui.CompareReading.Text='';$ui.RefPlot.Children.Clear()
    }
    Update-Reading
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
    if($script:comparison.CanOverlay){
        $d1=Get-Ds213ComparisonCursor $script:rec $script:ref $a
        $d2=Get-Ds213ComparisonCursor $script:rec $script:ref $b
        $ui.CompareReading.Text=('Rohdifferenz gegen Referenz · C1: A {0:+0;-0;0} / B {1:+0;-0;0} · C2: A {2:+0;-0;0} / B {3:+0;-0;0}' -f $d1.A,$d1.B,$d2.A,$d2.B)
    }
    Draw
}
function Present($candidate){
    $script:rec=ConvertTo-Ds213Recording $candidate
    $script:first=0;$script:last=[int]$script:rec.Count-1;$script:loading=$true
    $ui.CursorA.Maximum=$script:last;$ui.CursorB.Maximum=$script:last
    $ui.CursorA.Value=0;$ui.CursorB.Value=$script:last;$script:loading=$false
    $ui.CursorA.IsEnabled=$true;$ui.CursorB.IsEnabled=$true;$ui.SaveCsv.IsEnabled=$true
    $ui.ZoomIn.IsEnabled=$true;$ui.ZoomOut.IsEnabled=$true;$ui.OpenRef.IsEnabled=$true
    $source=if($script:rec.Origin -eq 'demo'){'DEMO · synthetisches Signal'}else{'GERÄT · vollständiges erfasstes Softwarefenster'}
    $ui.Metadata.Text="$source   |   $($script:rec.Count) Samples je Kanal   |   Block $($script:rec.Publication)"
    $ui.Status.Text='X: Sampleindex · Y und Statistik: rohe ADC-Codes (RMS einschließlich Offset). Volt, Frequenz und Zeitabstand nicht verifiziert.'
    Set-Reference $script:ref
}
$ui.Plot.Add_SizeChanged({Draw})
$ui.RefPlot.Add_SizeChanged({Draw})
$ui.CursorA.Add_ValueChanged({Update-Reading})
$ui.CursorB.Add_ValueChanged({Update-Reading})
$ui.OpenFile.Add_Click({
    $dlg=[Microsoft.Win32.OpenFileDialog]::new();$dlg.Filter='DS213-Aufnahme (*.ds213rec)|*.ds213rec'
    if($dlg.ShowDialog($window)){try{Present (Import-Ds213Recording $dlg.FileName)}catch{$ui.Status.Text='Datei nicht geöffnet: '+$_.Exception.Message}}
})
$ui.OpenRef.Add_Click({
    $dlg=[Microsoft.Win32.OpenFileDialog]::new();$dlg.Filter='DS213-Aufnahme (*.ds213rec)|*.ds213rec'
    if($dlg.ShowDialog($window)){try{Set-Reference (Import-Ds213Recording $dlg.FileName)}catch{$ui.Status.Text='Vergleich nicht geladen: '+$_.Exception.Message}}
})
$ui.ClearRef.Add_Click({Set-Reference $null})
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
if($ReferencePath){
    if(!$script:rec){throw 'Zuerst eine Hauptaufnahme angeben.'}
    Set-Reference (Import-Ds213Recording $ReferencePath)
}
if($SelfTest){
    $window.Show();$window.UpdateLayout()
    if($ReferencePath){
        $shouldOverlay=(Get-Ds213Comparison $script:rec (Import-Ds213Recording $ReferencePath)).CanOverlay
        if($shouldOverlay -ne [bool]$script:comparison.CanOverlay -or ($shouldOverlay -and $ui.Plot.Children.Count -ne 26) -or (!$shouldOverlay -and $ui.RefPlot.Children.Count -ne 22)){
            throw "Die geladenen Dateien wurden nicht korrekt dargestellt: erwartet=$shouldOverlay ist=$($script:comparison.CanOverlay) Punkte=$($ui.Plot.Children.Count) Referenzlinien=$($ui.RefPlot.Children.Count) Achsbreite=$($ui.Plot.ActualWidth)."
        }
        Set-Reference $null
    }
    $i1=if($Path){1}else{125};$i2=if($Path){[Math]::Min(150,$rec.Count-1)}else{150}
    $ui.CursorA.Value=$i1;$ui.CursorB.Value=$i2
    $ui.ZoomIn.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    $wanted=Get-Ds213RawStats $rec.A $i1 $i2
    $expected='Min–Max {0}–{1}' -f $wanted.Minimum,$wanted.Maximum
    if($first -ne $i1 -or $last -ne $i2 -or $ui.Plot.Children.Count -ne 24 -or !$ui.Reading.Text.Contains($expected) -or (!$Path -and !$ui.Reading.Text.Contains('255'))){throw 'Analyseansicht hat Auswahl oder Messwerte nicht korrekt dargestellt.'}
    $same=ConvertTo-Ds213Recording $script:rec
    $same.A[$i1]=[byte](([int]$same.A[$i1]+1)%256)
    Set-Reference $same
    $window.UpdateLayout()
    $delta=[int]$script:rec.A[$i1]-[int]$same.A[$i1]
    if(!$script:comparison.CanOverlay -or $ui.Plot.Children.Count -ne 26 -or $ui.RefPlot.Visibility -ne 'Collapsed' -or !$ui.CompareReading.Text.Contains(('A {0:+0;-0;0}' -f $delta))){throw 'Overlay/Rohdifferenz fehlt'}
    $same.RangeA=([int]$same.RangeA+1)%10
    Set-Reference $same
    $window.UpdateLayout()
    if($script:comparison.CanOverlay -or $ui.Plot.Children.Count -ne 24 -or $ui.RefPlot.Visibility -ne 'Visible' -or $ui.RefPlot.Children.Count -ne 22 -or $ui.CompareReading.Visibility -ne 'Collapsed' -or $ui.CompareStatus.Text -notmatch 'Bereich A'){throw 'Unpassende Referenz wurde nicht getrennt'}
    Set-Reference $null
    if($ui.RefPlot.Visibility -ne 'Collapsed' -or $ui.Plot.Children.Count -ne 24){throw 'Referenz nicht entfernt'}
    $window.Close()
    'DS213_ANALYSE_SELFTEST_OK'
    return
}
$null=$window.ShowDialog()
