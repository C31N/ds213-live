[CmdletBinding()]
param([string]$Path,[string]$ReferencePath,[string]$SeriesPath,[switch]$Demo,[switch]$SelfTest,[switch]$AnalogQualitySelfTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Series.ps1')
. (Join-Path $PSScriptRoot 'DS213-Logic.ps1')
. (Join-Path $PSScriptRoot 'DS213-AnalogQuality.ps1')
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
  <Button Name="OpenFile" Content="Aufnahme öffnen…"/><Button Name="OpenSeries" Content="Filmstreifen öffnen…"/><Button Name="CollectSeries" Content="10 Blöcke aufnehmen…" ToolTip="Live-Dashboard mit lokaler Schnittstelle erforderlich; kein kontinuierlicher Mitschnitt."/><Button Name="SaveCsv" Content="CSV exportieren…" IsEnabled="False"/>
  <Button Name="OpenRef" Content="Vergleich laden…" IsEnabled="False"/><Button Name="ClearRef" Content="Vergleich lösen" IsEnabled="False"/><Button Name="ZoomIn" Content="Auswahl vergrößern" IsEnabled="False"/><Button Name="ZoomOut" Content="Ganzes Fenster" IsEnabled="False"/>
  <Button Name="AnalogQuality" Content="Sinus-Hinweis A/B" IsEnabled="{Binding IsEnabled,ElementName=SaveCsv}" ToolTip="Optional: gesamter gespeicherter A/B-Messblock, keine Hz- oder Fehleraussage."/>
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
  <Border Name="SeriesPanel" Visibility="Collapsed" Background="#121E31" CornerRadius="10" Padding="9,7" Margin="0,0,0,8">
   <StackPanel>
    <TextBlock Name="SeriesInfo" TextWrapping="Wrap" Foreground="#A8B9D2" FontSize="12" Margin="2,0,0,5"/>
    <ListBox Name="SeriesList" Background="Transparent" BorderThickness="0" Height="73"
             ScrollViewer.VerticalScrollBarVisibility="Disabled" ScrollViewer.HorizontalScrollBarVisibility="Auto">
     <ListBox.ItemsPanel><ItemsPanelTemplate><StackPanel Orientation="Horizontal"/></ItemsPanelTemplate></ListBox.ItemsPanel>
     <ListBox.ItemContainerStyle><Style TargetType="ListBoxItem"><Setter Property="Padding" Value="1"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="MinWidth" Value="135"/><Setter Property="Background" Value="#21344D"/></Style></ListBox.ItemContainerStyle>
    </ListBox>
   </StackPanel>
  </Border>
  <Expander Name="DecodePanel" Header="Protokolldecoder · dieser Block" Foreground="#A8B9D2" Visibility="Collapsed" Margin="0,0,0,7">
   <StackPanel Margin="3,6,0,0">
    <WrapPanel>
     <ComboBox Name="DecodeKind" SelectedIndex="0" Width="177" Margin="0,1,7,6">
      <ComboBoxItem Content="I²C · C=SCL, D=SDA"/><ComboBoxItem Content="I²C · D=SCL, C=SDA"/>
      <ComboBoxItem Content="UART 8N1 · C"/><ComboBoxItem Content="UART 8N1 · D"/><ComboBoxItem Content="SPI · C=SCK, D=Daten"/><ComboBoxItem Content="SPI · D=SCK, C=Daten"/>
     </ComboBox>
     <TextBlock Name="BitLabel" Text="Samples/Bit" Margin="0,6,6,0" Visibility="Collapsed"/>
     <TextBox Name="BitStep" Width="72" Margin="0,2,6,6" Visibility="Collapsed"/>
     <Button Name="DecodeGo" Content="Dekodieren"/>
    </WrapPanel>
    <WrapPanel Name="SpiOptions" Visibility="Collapsed" Margin="0,0,0,6">
     <ComboBox Name="SpiMode" SelectedIndex="0" Width="78" Margin="0,0,6,0">
      <ComboBoxItem Content="Modus 0"/><ComboBoxItem Content="Modus 1"/><ComboBoxItem Content="Modus 2"/><ComboBoxItem Content="Modus 3"/>
     </ComboBox>
     <ComboBox Name="SpiSelect" SelectedIndex="0" Width="73" Margin="0,0,6,0"><ComboBoxItem Content="CS: A"/><ComboBoxItem Content="CS: B"/></ComboBox>
     <TextBlock Text="CS in ADC-Counts: tief" Margin="0,3,5,0"/>
     <TextBox Name="SpiLow" Width="42" Margin="0,0,5,0"/>
     <TextBlock Text="hoch" Margin="0,3,5,0"/><TextBox Name="SpiHigh" Width="42" Margin="0,0,8,0"/>
     <CheckBox Name="SpiActiveHigh" Content="Obere Schwelle aktiv" Foreground="#A8B9D2" Margin="0,3,10,0"/>
     <CheckBox Name="SpiLsb" Content="LSB zuerst" Foreground="#A8B9D2" Margin="0,3,0,0"/>
    </WrapPanel>
    <TextBox Name="DecodeResults" FontFamily="Consolas" Foreground="#E8F0FB" Background="#121E31" IsReadOnly="True" Height="73" VerticalScrollBarVisibility="Auto" TextWrapping="NoWrap"/>
   </StackPanel>
  </Expander>
  <TextBlock Name="Reading" FontFamily="Consolas" TextWrapping="Wrap" Foreground="#D8E6FC" MinHeight="57"/>
  <Grid Name="ShiftPanel" Visibility="Collapsed" Margin="0,6,0,6">
   <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
   <TextBlock Name="ShiftLabel" Width="140" Text="Referenz: 0" VerticalAlignment="Center" Foreground="#A8B9D2"/>
   <Button Grid.Column="1" Name="ShiftLeft" Content="−1" ToolTip="Referenz einen Sampleindex nach links"/>
   <Slider Grid.Column="2" Name="ShiftBox" Minimum="0" Maximum="1" TickFrequency="1" SmallChange="1" LargeChange="10"
           IsSnapToTickEnabled="True" Margin="0,0,8,7" ToolTip="Nur Anzeige · Plus verschiebt die Referenz nach rechts" VerticalAlignment="Center"/>
   <Button Grid.Column="3" Name="ShiftRight" Content="+1" ToolTip="Referenz einen Sampleindex nach rechts"/>
   <Button Grid.Column="4" Name="ShiftReset" Content="Auf 0" ToolTip="Nur den manuellen Anzeigeversatz zurücksetzen"/>
  </Grid>
  <TextBlock Name="CompareReading" FontFamily="Consolas" TextWrapping="Wrap" Foreground="#A8B9D2" Visibility="Collapsed"/><TextBlock Name="Status" TextWrapping="Wrap" Foreground="#A8B9D2" Margin="0,7,0,0"/>
 </StackPanel>
</Grid>
</Window>
'@
$window=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($x))
$ui=@{}
foreach($n in 'Metadata','OpenFile','SaveCsv','OpenRef','ClearRef','ZoomIn','ZoomOut','Plot','RefPlot','RefRow','RefLabel','PrimaryLabel','CompareStatus','CompareReading','ShiftPanel','ShiftLabel','ShiftBox','ShiftLeft','ShiftRight','ShiftReset','OpenSeries','CollectSeries','SeriesPanel','SeriesInfo','SeriesList','CursorA','CursorB','Reading','Status','DecodePanel','DecodeKind','BitLabel','BitStep','DecodeGo','DecodeResults','SpiOptions','SpiMode','SpiSelect','SpiLow','SpiHigh','SpiActiveHigh','SpiLsb','AnalogQuality'){$ui[$n]=$window.FindName($n)}
$rec=$null;$first=0;$last=0;$loading=$false;$ref=$null;$comparison=$null;$series=$null;$shifting=$false
$grid=[Windows.Media.BrushConverter]::new().ConvertFromString('#243651')
$cyan=[Windows.Media.BrushConverter]::new().ConvertFromString('#64DEF7')
$gold=[Windows.Media.BrushConverter]::new().ConvertFromString('#FFD16D')
$marker=[Windows.Media.BrushConverter]::new().ConvertFromString('#CCDBF0')
function Add-Traces($Canvas,$Data,[int]$From,[int]$To,[switch]$Dashed,[int]$Shift=0){
    $w=$Canvas.ActualWidth;$h=$Canvas.ActualHeight
    $dx=($w-2)/[Math]::Max(1,$To-$From);$dy=($h-2)*$(if($Data.Format -ceq "ds213.raw-mixed.v1"){0.70}else{1.0})/255.0
    $span=Get-Ds213Overlap -Count $Data.Count -Shift $Shift
    $f=[Math]::Max($From,$span.First);$t=[Math]::Min($To,$span.Last)
    if($f -gt $t){return}
    foreach($k in 'A','B'){
        if($f -eq $t){
            $dot=[Windows.Shapes.Ellipse]::new()
            $dot.Fill=if($k -eq 'A'){$cyan}else{$gold}
            $dot.Width=5;$dot.Height=5;$dot.Opacity=0.65
            [Windows.Controls.Canvas]::SetLeft($dot,1+$dx*($f-$From)-2.5)
            [Windows.Controls.Canvas]::SetTop($dot,1+$dy*(255-[int]$Data.$k[$f-$Shift])-2.5)
            $null=$Canvas.Children.Add($dot)
            continue
        }
        $line=[Windows.Shapes.Polyline]::new()
        $line.Stroke=if($k -eq 'A'){$cyan}else{$gold}
        $line.StrokeThickness=if($Dashed){1.5}else{2}
        if($Dashed){$line.Opacity=0.61;$line.StrokeDashArray=[Windows.Media.DoubleCollection]::Parse('4,3')}
        for($i=$f;$i -le $t;$i++){
            $line.Points.Add([Windows.Point]::new(1+$dx*($i-$From),1+$dy*(255-[int]$Data.$k[$i-$Shift])))
        }
        $null=$Canvas.Children.Add($line)
    }
}
function Add-DigitalTraces($Canvas,$Data,[int]$From,[int]$To,[switch]$Dashed,[int]$Shift=0){
    if($Data.Format -cne 'ds213.raw-mixed.v1'){return}
    $span=Get-Ds213Overlap -Count $Data.Count -Shift $Shift
    $f=[Math]::Max($From,$span.First);$t=[Math]::Min($To,$span.Last)
    if($f -gt $t){return}
    $dx=($Canvas.ActualWidth-2)/[Math]::Max(1,$To-$From)
    for($lane=0;$lane -lt 2;$lane++){
        $k=if($lane){'D'}else{'C'}
        $brush=if($lane){[Windows.Media.Brushes]::Orchid}else{[Windows.Media.Brushes]::LightGreen}
        $base=$Canvas.ActualHeight*(0.84+0.12*$lane); $height=[Math]::Min(17.0,$Canvas.ActualHeight*0.09)
        if($f -eq $t){
            $dot=[Windows.Shapes.Ellipse]::new();$dot.Fill=$brush;$dot.Width=5;$dot.Height=5;$dot.Opacity=if($Dashed){0.55}else{1.0}
            [Windows.Controls.Canvas]::SetLeft($dot,1+$dx*($f-$From)-2.5)
            [Windows.Controls.Canvas]::SetTop($dot,$base-$height*[int]$Data.$k[$f-$Shift]-2.5)
            $null=$Canvas.Children.Add($dot)
            if(!$Dashed){
                $label=[Windows.Controls.TextBlock]::new();$label.Text=$k;$label.Foreground=$brush;$label.FontWeight='Bold';$label.Background=[Windows.Media.Brushes]::Black
                [Windows.Controls.Canvas]::SetLeft($label,5);[Windows.Controls.Canvas]::SetTop($label,$base-$height);$null=$Canvas.Children.Add($label)
            }
            continue
        }
        $line=[Windows.Shapes.Polyline]::new()
        $line.Stroke=$brush; $line.StrokeThickness=if($Dashed){1.0}else{2.0}
        if($Dashed){$line.Opacity=0.55;$line.StrokeDashArray=[Windows.Media.DoubleCollection]::Parse('4,3')}
        $prev=$base-$height*[int]$Data.$k[$f-$Shift]
        $line.Points.Add([Windows.Point]::new(1+$dx*($f-$From),$prev))
        for($i=$f+1;$i -le $t;$i++){
            $x=1+$dx*($i-$From);$y=$base-$height*[int]$Data.$k[$i-$Shift]
            $line.Points.Add([Windows.Point]::new($x,$prev))
            if($y -ne $prev){$line.Points.Add([Windows.Point]::new($x,$y))}
            $prev=$y
        }
        $null=$Canvas.Children.Add($line)
        if(!$Dashed){
            $label=[Windows.Controls.TextBlock]::new();$label.Text=$k;$label.Foreground=$brush;$label.FontWeight='Bold'
            $label.Background=[Windows.Media.Brushes]::Black
            [Windows.Controls.Canvas]::SetLeft($label,5);[Windows.Controls.Canvas]::SetTop($label,$base-$height)
            $null=$Canvas.Children.Add($label)
        }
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
    Add-DigitalTraces $Canvas $Data $From $To
    if(!$Main){return}
    if($script:comparison.CanOverlay){
        Add-Traces $Canvas $script:ref $From $To -Dashed -Shift ([int]$ui.ShiftBox.Value)
        Add-DigitalTraces $Canvas $script:ref $From $To -Dashed -Shift ([int]$ui.ShiftBox.Value)
    }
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
    $script:shifting=$true
    $edge=if($script:comparison.CanOverlay){[int]$script:rec.Count-1}else{0}
    $ui.ShiftBox.Minimum=-$edge;$ui.ShiftBox.Maximum=$edge;$ui.ShiftBox.Value=0
    $ui.ShiftPanel.Visibility=$ui.CompareReading.Visibility
    $script:shifting=$false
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
function Format-PeriodHint($hint){
    switch($hint.Status){
        Candidate { 'ca. {0:0.#} Samples/Periode ({1} Zyklen); Hz nicht geprüft' -f $hint.Samples,$hint.Cycles }
        LowContrast { 'nicht bestimmbar: zu wenig Signalhub' }
        AtLimit { 'nicht bestimmbar: ADC am Anschlag' }
        Coarse { 'nicht bestimmbar: zu wenige Samples pro Zyklus' }
        Irregular { 'nicht bestimmbar: Zyklen ungleichmäßig' }
        default { 'nicht bestimmbar: zu wenige vollständige Zyklen' }
    }
}
function Decode-CurrentWindow {
    if($script:rec.Format -cne 'ds213.raw-mixed.v1'){return}
    try{
        $which=$ui.DecodeKind.SelectedIndex
        if($which -eq 0){$events=@(Read-Ds213I2c7 $script:rec.C $script:rec.D)}
        elseif($which -eq 1){$events=@(Read-Ds213I2c7 $script:rec.D $script:rec.C)}
        elseif($which -in 4,5){
            $low=0;$high=0
            if(![int]::TryParse($ui.SpiLow.Text,[ref]$low) -or ![int]::TryParse($ui.SpiHigh.Text,[ref]$high)){throw 'Bitte zwei CS-Schwellen in ADC-Counts eingeben.'}
            $sel=if($ui.SpiSelect.SelectedIndex -eq 0){'A'}else{'B'}
            if($script:rec.('Coupling'+$sel) -notin 1,3){throw ('CH '+$sel+' als CS braucht eine Aufnahme mit DC-Kopplung.')}
            $ck=if($which -eq 4){'C'}else{'D'};$dat=if($which -eq 4){'D'}else{'C'}
            $events=@(Read-Ds213Spi -Clock $script:rec.$ck -Data $script:rec.$dat -SelectRaw $script:rec.$sel -Mode $ui.SpiMode.SelectedIndex -SelectLow $low -SelectHigh $high -ActiveHigh:([bool]$ui.SpiActiveHigh.IsChecked) -LsbFirst:([bool]$ui.SpiLsb.IsChecked))
        }else{
            $rate=0.0;$t=$ui.BitStep.Text.Trim().Replace(',','.')
            if(![double]::TryParse($t,[Globalization.NumberStyles]::AllowDecimalPoint,[Globalization.CultureInfo]::InvariantCulture,[ref]$rate)){throw 'Bitte Samples/Bit eingeben, keine Baudrate.'}
            $bits=if($which -eq 2){$script:rec.C}else{$script:rec.D}
            $events=@(Read-Ds213Uart8N1 $bits $rate)
        }
        if(!$events.Count){$ui.DecodeResults.Text='Keine auswertbaren Ereignisse in diesem Block.';return}
        $ui.DecodeResults.Text=(@(foreach($e in $events){
            $value=if($e.Status -in 'Address','Address10','Address10Read'){'{0} Bit: 0x{1:X} {2} (Rohbyte 0x{3:X2})' -f $e.AddressBits,$e.Address,$(if($e.Direction -eq 'Read'){'Lesen'}else{'Schreiben'}),$e.Byte}
                   elseif($e.Status -in 'Address10Header','Address10Unresolved'){'10-Bit-Praefix 0x{0:X2}; Adresse noch nicht bekannt' -f $e.Byte}
                   elseif($null -ne $e.Byte){'0x{0:X2}' -f $e.Byte}else{''}
            $ack=if($null -ne $e.Ack){if($e.Ack){'ACK'}else{'NACK'}}else{''}
            $names=@{Start='Start';Stop='Stopp';Restart='Wiederholter Start';Address='Adresse';Address10Header='10-Bit-Praefix';Address10='10-Bit-Adresse';Address10Read='10-Bit-Leseadresse';Address10Unresolved='10-Bit-Adresse unbekannt';Address10Incomplete='10-Bit-Adresse unvollst.';UnaddressedByte='Rohbyte ohne Adresse';Byte='Daten';Open='Kein Stopp im Block';Partial='Unvollständig';Ambiguous='Flanken nicht auflösbar';FramingError='Stoppbit fehlerhaft';SpiFrame='SPI-Rahmen';SpiAmbiguous='SPI: Flanken zu dicht oder mehrdeutig';SpiIncomplete='SPI: kein vollständiges Byte';SpiOpen='SPI: CS endet nicht im Block';SpiNoFrame='SPI: kein begrenzter CS-Rahmen'}
            $place=if($null -ne $e.End){'{0}–{1}' -f $e.Start,$e.End}else{[string]$e.Start}
            '{0,9}  {1,-25} {2} {3}' -f $place,$names[$e.Status],$value,$ack
        }) -join [Environment]::NewLine)
    }catch{$ui.DecodeResults.Text=$_.Exception.Message}
}
function Update-Reading {
    if($script:loading -or !$script:rec){return}
    $ui.DecodePanel.Visibility=if($script:rec.Format -ceq 'ds213.raw-mixed.v1'){'Visible'}else{'Collapsed'}
    $a=[int]$ui.CursorA.Value; $b=[int]$ui.CursorB.Value
    $lo=[Math]::Min($a,$b);$hi=[Math]::Max($a,$b)
    $sa=Get-Ds213RawStats $script:rec.A $lo $hi
    $sb=Get-Ds213RawStats $script:rec.B $lo $hi
    $ui.Reading.Text=(@(
       ('Cursor {0} → {1}  |  Abstand {2} Samples  |  Ansicht {3}–{4}' -f $a,$b,($b-$a),$script:first,$script:last)
       ('A  Δ {0:+0;-0;0}   Min–Max {1}–{2}   Spitze–Spitze {3}   Ø {4:N1}   RMS {5:N1}' -f ([int]$script:rec.A[$b]-[int]$script:rec.A[$a]),$sa.Minimum,$sa.Maximum,$sa.PeakToPeak,$sa.Mean,$sa.RawRms)
       ('B  Δ {0:+0;-0;0}   Min–Max {1}–{2}   Spitze–Spitze {3}   Ø {4:N1}   RMS {5:N1}' -f ([int]$script:rec.B[$b]-[int]$script:rec.B[$a]),$sb.Minimum,$sb.Maximum,$sb.PeakToPeak,$sb.Mean,$sb.RawRms)
    ) -join [Environment]::NewLine)
    if($script:rec.Format -ceq 'ds213.raw-mixed.v1'){
        $c=$script:rec.C;$d=$script:rec.D
        $cEdges=0;$dEdges=0
        for($i=$lo+1;$i -le $hi;$i++){
            if($c[$i] -ne $c[$i-1]){$cEdges++}
            if($d[$i] -ne $d[$i-1]){$dEdges++}
        }
        $ui.Reading.Text+=[Environment]::NewLine+('C  {0} → {1}  |  {2} Flanken    D  {3} → {4}  |  {5} Flanken' -f $c[$a],$c[$b],$cEdges,$d[$a],$d[$b],$dEdges)
    }
    $pa=Format-PeriodHint (Get-Ds213PeriodHint $script:rec.A $lo $hi)
    $pb=Format-PeriodHint (Get-Ds213PeriodHint $script:rec.B $lo $hi)
    $ui.Reading.Text+=[Environment]::NewLine+('Periodenhinweis A: {0}' -f $pa)+[Environment]::NewLine+('Periodenhinweis B: {0}' -f $pb)
    if($script:comparison.CanOverlay){
        $shift=[int]$ui.ShiftBox.Value
        $ui.ShiftLabel.Text=('Referenz: {0:+0;-0;0} Samples' -f $shift)
        $ui.ShiftLeft.IsEnabled=$shift -gt $ui.ShiftBox.Minimum
        $ui.ShiftRight.IsEnabled=$shift -lt $ui.ShiftBox.Maximum
        $ui.ShiftReset.IsEnabled=$shift -ne 0
        $d1=Get-Ds213ComparisonCursor $script:rec $script:ref $a -Shift $shift
        $d2=Get-Ds213ComparisonCursor $script:rec $script:ref $b -Shift $shift
        function Cursor-Text($d) {
            if(!$d.HasReference){return ('#{0} / Ref — · keine Differenz' -f $d.Index)}
            $text='#{0} / Ref #{1} · A {2:+0;-0;0} / B {3:+0;-0;0}' -f $d.Index,$d.ReferenceIndex,$d.A,$d.B
            if($null -ne $d.CMatches){foreach($k in 'C','D'){$text+=' | {0} {1}/{2} {3}' -f $k,$d.($k+'Primary'),$d.($k+'Reference'),$(if($d.($k+'Matches')){'gleich'}else{'abweichend'})}}
            $text
        }
        $label=if($script:rec.Format -ceq 'ds213.raw-mixed.v1'){'ADC-Differenz + Logik (Haupt/Ref)'}else{'ADC-Differenz'}
        $ui.CompareReading.Text=('{0} · C1 {1}  |  C2 {2}' -f $label,(Cursor-Text $d1),(Cursor-Text $d2))
    }
    Draw
}
function Present($candidate){
    $script:rec=ConvertTo-Ds213Recording $candidate
    $script:first=0;$script:last=[int]$script:rec.Count-1;$script:loading=$true
    $ui.DecodeResults.Text='';$ui.DecodePanel.IsExpanded=$false
    $ui.CursorA.Maximum=$script:last;$ui.CursorB.Maximum=$script:last
    $ui.CursorA.Value=0;$ui.CursorB.Value=$script:last;$script:loading=$false
    $ui.CursorA.IsEnabled=$true;$ui.CursorB.IsEnabled=$true;$ui.SaveCsv.IsEnabled=$true
    $ui.ZoomIn.IsEnabled=$true;$ui.ZoomOut.IsEnabled=$true;$ui.OpenRef.IsEnabled=$true
    $source=if($script:rec.Origin -eq 'demo'){'DEMO · synthetisches Signal'}else{'GERAET | veroeffentlichter Messblock'}
    $ui.Metadata.Text="$source   |   $($script:rec.Count) Samples je Kanal   |   Block $($script:rec.Publication)"
    $ui.Status.Text='X: Sampleindex · Y und Statistik: rohe ADC-Codes (RMS einschließlich Offset). Volt, Frequenz und Zeitabstand nicht verifiziert.'
    if($script:rec.Origin -eq 'device-window'){
        $ui.Status.Text+=' | Kein Nachweis eines ganzen Bildschirm-/FPGA-Fensters.'
        if($script:rec.Count -lt 240){$ui.Status.Text+=' Kurzer Block (<240 Samplepaare); bei Bedarf erneut aufnehmen.'}
    }
    Set-Reference $script:ref
}
function Select-SeriesWindow([int]$Index) {
    if(!$script:series -or $Index -lt 0 -or $Index -ge $script:series.Entries.Count){return}
    $entry=$script:series.Entries[$Index]
    Set-Reference $null
    if($entry.Status -eq 'captured'){
        Present $entry.Capture
        return
    }
    $script:rec=$null
    $ui.Metadata.Text="Abruf $($entry.Slot) · kein Messfenster"
    $ui.Reading.Text=''
    $ui.Status.Text=switch($entry.Status){
        'same-publication' {'Das Gerät lieferte denselben Publikationszähler. Kein neuer Messblock gespeichert.'}
        'counter-reset' {'Der Gerätezähler ist zurückgesprungen. Die Serie wurde angehalten.'}
        default {'Dieser Abruf lieferte keine auswertbaren Daten. Es wird keine Kurve ergänzt.'}
    }
    $ui.DecodePanel.Visibility='Collapsed';$ui.DecodeResults.Text=''
    foreach($n in 'SaveCsv','OpenRef','ZoomIn','ZoomOut','CursorA','CursorB'){$ui[$n].IsEnabled=$false}
    Draw
}
function Present-Series($Data) {
    $script:series=ConvertTo-Ds213Series $Data
    $ui.SeriesList.Items.Clear()
    $saved=0
    foreach($entry in $script:series.Entries){
        $item=[Windows.Controls.ListBoxItem]::new()
        $slot=$entry.Slot
        $text=[Windows.Controls.TextBlock]::new();$text.FontSize=12
        if($entry.Status -eq 'captured'){
            $cap=$entry.Capture; $saved++
            $text.Text=('#{0:D2}  ·  {1} Paare' -f $slot,$cap.Count)
            $item.ToolTip='Empfang am PC (UTC): '+$cap.ReceivedUtc+' · Block '+$cap.Publication
        }else{
            $text.Text=('#{0:D2}  ·  kein Block' -f $slot);$text.Foreground=$gold
            $item.ToolTip='Keine Messdaten für diesen Abruf.'
        }
        $panel=[Windows.Controls.StackPanel]::new()
        $panel.Margin=[Windows.Thickness]::new(4,2,4,0)
        $null=$panel.Children.Add($text)
        if($entry.Status -eq 'captured'){
            $thumb=[Windows.Controls.Canvas]::new();$thumb.Width=128;$thumb.Height=25
            foreach($ch in 'A','B'){
                $line=[Windows.Shapes.Polyline]::new()
                $line.Stroke=if($ch -eq 'A'){$cyan}else{$gold}
                $line.StrokeThickness=0.9
                $y=$entry.Capture.$ch
                for($i=0;$i -lt $y.Count;$i++){
                    $line.Points.Add([Windows.Point]::new(1+126.0*$i/($y.Count-1),1+23.0*(255-[int]$y[$i])/255))
                }
                $null=$thumb.Children.Add($line)
            }
            $null=$panel.Children.Add($thumb)
        }
        $item.Content=$panel
        $desc=if($entry.Status -eq 'captured'){"Abruf $slot, $($entry.Capture.Count) Samplepaare"}else{"Abruf $slot, kein Messblock"}
        [Windows.Automation.AutomationProperties]::SetName($item,$desc)
        $null=$ui.SeriesList.Items.Add($item)
    }
    $type=if($script:series.Source -eq 'files'){'Aus Einzeldateien · nach PC-Empfang sortiert'}elseif($script:series.Source -eq 'demo'){'DEMO'}else{'Geräteaufnahmen'}
    $ui.SeriesInfo.Text="$type · $saved Messfenster, $($script:series.Entries.Count) von $($script:series.RequestedSlots) Abrufen · Zwischen Fenstern ist der Signalverlauf unbekannt."
    $ui.SeriesPanel.Visibility='Visible'
    $ui.SeriesList.SelectedIndex=0
}
function Clear-Series {
    $script:series=$null;$ui.SeriesList.Items.Clear();$ui.SeriesPanel.Visibility='Collapsed'
}
$ui.SeriesList.Add_SelectionChanged({Select-SeriesWindow $ui.SeriesList.SelectedIndex})
$ui.OpenSeries.Add_Click({
    $dlg=[Microsoft.Win32.OpenFileDialog]::new()
    $dlg.Filter='DS213-Serie oder Einzelaufnahmen|*.ds213series;*.ds213rec'
    $dlg.Multiselect=$true
    if($dlg.ShowDialog($window)){
        try {
            if($dlg.FileNames.Count -eq 1 -and [IO.Path]::GetExtension($dlg.FileName) -ieq '.ds213series'){
                Present-Series (Import-Ds213Series $dlg.FileName)
            }else{
                if(@($dlg.FileNames | Where-Object {[IO.Path]::GetExtension($_) -ine '.ds213rec'}).Count){throw 'Wähle eine Serien-Datei oder mehrere Einzelaufnahmen.'}
                Present-Series (New-Ds213SeriesFromFiles $dlg.FileNames)
            }
        }catch{$ui.Status.Text='Filmstreifen nicht geöffnet: '+$_.Exception.Message}
    }
})
$script:seriesProcess=$null
$script:seriesTarget=$null
$seriesTimer=[Windows.Threading.DispatcherTimer]::new()
$seriesTimer.Interval=[timespan]::FromMilliseconds(150)
$seriesTimer.Add_Tick({
    if(!$script:seriesProcess -or !$script:seriesProcess.HasExited){return}
    $seriesTimer.Stop()
    $code=$script:seriesProcess.ExitCode
    $script:seriesProcess.Dispose()
    $script:seriesProcess=$null
    $ui.CollectSeries.IsEnabled=$true
    if([IO.File]::Exists($script:seriesTarget)){
        try {
            Present-Series (Import-Ds213Series $script:seriesTarget)
            if($code -eq 0){$ui.Status.Text='Aufnahmeserie gespeichert. Wähle eine Kachel zur Analyse.'}
            else{$ui.Status.Text='Serie vorzeitig beendet. Vorhandene Blöcke bleiben gespeichert; prüfe den letzten Abruf.'}
        }catch{$ui.Status.Text='Seriendatei nicht geöffnet: '+$_.Exception.Message}
    }else{
        $ui.Status.Text='Keine Serie gespeichert. Prüfe, ob das Live-Dashboard mit lokaler Schnittstelle gestartet ist und ob nicht bereits eine Serie läuft.'
    }
})
$ui.CollectSeries.Add_Click({
    if($script:seriesProcess){return}
    $dlg=[Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter='DS213-Aufnahmeserie (*.ds213series)|*.ds213series'
    $dlg.DefaultExt='.ds213series';$dlg.AddExtension=$true
    $dlg.FileName='DS213-Serie-'+[datetime]::Now.ToString('yyyyMMdd-HHmmss')
    if(!$dlg.ShowDialog($window)){return}
    if([IO.File]::Exists($dlg.FileName)){$ui.Status.Text='Bitte einen neuen Dateinamen wählen. Bestehende Serien werden nicht überschrieben.';return}
    try {
        $script:seriesTarget=$dlg.FileName
        $psi=[Diagnostics.ProcessStartInfo]::new()
        $psi.FileName=(Get-Command pwsh).Source;$psi.CreateNoWindow=$true
        foreach($arg in '-NoProfile','-File',(Join-Path $PSScriptRoot 'DS213-Collect.ps1'),'-Path',$script:seriesTarget,'-Count','10'){
            $psi.ArgumentList.Add($arg)
        }
        $script:seriesProcess=[Diagnostics.Process]::Start($psi)
        $ui.CollectSeries.IsEnabled=$false
        $ui.Status.Text='Zehn Einzelblöcke werden nacheinander abgefragt …'
        $seriesTimer.Start()
    }catch{$ui.Status.Text='Serienaufnahme ließ sich nicht starten: '+$_.Exception.Message}
})
$window.Add_Closed({$seriesTimer.Stop();if($script:seriesProcess){$script:seriesProcess.Dispose()}})
$ui.ShiftBox.Add_ValueChanged({if(!$script:shifting){Update-Reading}})
$ui.ShiftLeft.Add_Click({if($script:comparison.CanOverlay){$ui.ShiftBox.Value=[Math]::Max($ui.ShiftBox.Minimum,$ui.ShiftBox.Value-1)}})
$ui.ShiftRight.Add_Click({if($script:comparison.CanOverlay){$ui.ShiftBox.Value=[Math]::Min($ui.ShiftBox.Maximum,$ui.ShiftBox.Value+1)}})
$ui.ShiftReset.Add_Click({$ui.ShiftBox.Value=0})
$ui.Plot.Add_SizeChanged({Draw})
$ui.RefPlot.Add_SizeChanged({Draw})
$ui.DecodeGo.Add_Click({Decode-CurrentWindow})
$ui.AnalogQuality.Add_Click({
    if(!$script:rec){return}
    try{
        $text=Get-Ds213AnalogQualityText $script:rec
        [void][Windows.MessageBox]::Show($window,$text,'Optionaler Sinus-Hinweis A/B',[Windows.MessageBoxButton]::OK,[Windows.MessageBoxImage]::Information)
    }catch{[void][Windows.MessageBox]::Show($window,('Sinus-Hinweis nicht verfuegbar: '+$_.Exception.Message),'Analoger Hinweis',[Windows.MessageBoxButton]::OK,[Windows.MessageBoxImage]::Warning)}
})
$ui.DecodeKind.Add_SelectionChanged({
    $ui.DecodeResults.Text=''
    $v=if($ui.DecodeKind.SelectedIndex -in 2,3){'Visible'}else{'Collapsed'}
    $ui.SpiOptions.Visibility=if($ui.DecodeKind.SelectedIndex -in 4,5){'Visible'}else{'Collapsed'}
    $ui.BitLabel.Visibility=$v;$ui.BitStep.Visibility=$v
})
# A displayed decode describes the settings used for that click only.
$invalidateDecode={if($ui.DecodeResults.Text){$ui.DecodeResults.Text='Einstellungen geaendert. Bitte erneut auswerten.'}}
$ui.BitStep.Add_TextChanged($invalidateDecode)
$ui.SpiMode.Add_SelectionChanged($invalidateDecode)
$ui.SpiSelect.Add_SelectionChanged($invalidateDecode)
$ui.SpiLow.Add_TextChanged($invalidateDecode)
$ui.SpiHigh.Add_TextChanged($invalidateDecode)
$ui.SpiActiveHigh.Add_Checked($invalidateDecode)
$ui.SpiActiveHigh.Add_Unchecked($invalidateDecode)
$ui.SpiLsb.Add_Checked($invalidateDecode)
$ui.SpiLsb.Add_Unchecked($invalidateDecode)
$ui.CursorA.Add_ValueChanged({Update-Reading})
$ui.CursorB.Add_ValueChanged({Update-Reading})
$ui.OpenFile.Add_Click({
    $dlg=[Microsoft.Win32.OpenFileDialog]::new();$dlg.Filter='DS213-Aufnahme (*.ds213rec)|*.ds213rec'
    if($dlg.ShowDialog($window)){try{$file=Import-Ds213Recording $dlg.FileName;Clear-Series;Present $file}catch{$ui.Status.Text='Datei nicht geöffnet: '+$_.Exception.Message}}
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
if($SeriesPath){
    if($Path -or $ReferencePath){throw 'Serie und Einzeldateien separat öffnen.'}
    Present-Series (Import-Ds213Series $SeriesPath)
}
if($ReferencePath){
    if(!$script:rec){throw 'Zuerst eine Hauptaufnahme angeben.'}
    Set-Reference (Import-Ds213Recording $ReferencePath)
}
if($AnalogQualitySelfTest){
    if(!$Path -or !$script:rec){throw "Synthetische Aufnahme angeben."}
    $window.Show();$window.UpdateLayout()
    if(!$ui.AnalogQuality.IsEnabled){throw "Option fehlt."}
    $before=$script:rec.A.Clone();$beforeB=$script:rec.B.Clone()
    $text=Get-Ds213AnalogQualityText $script:rec
    if($text -notmatch "DEMO" -or $text -notmatch "Kanal A: Sinus-Hypothese" -or $text -notmatch "Kanal B: Zu wenig Signalhub" -or $text -notmatch "Keine Periodenschaetzung" -or $text -notmatch "Keine Hz-" -or $text -notmatch "Gesamter gespeicherter"){throw "Analoger GUI-Hinweis falsch: $text"}
    if([Convert]::ToBase64String($before) -cne [Convert]::ToBase64String($script:rec.A) -or [Convert]::ToBase64String($beforeB) -cne [Convert]::ToBase64String($script:rec.B)){throw "Aufnahme veraendert."}
    $window.Close();"DS213_ANALOG_QUALITY_OPTIONAL_GUI_OK";return
}
if($SelfTest){
    $window.Show();$window.UpdateLayout()
    if($SeriesPath){
        if($ui.SeriesList.Items.Count -ne $script:series.Entries.Count -or $ui.SeriesPanel.Visibility -ne 'Visible'){throw 'Filmstreifen unvollständig.'}
        for($i=0;$i -lt $script:series.Entries.Count;$i++){
            $ui.SeriesList.SelectedIndex=$i
            $e=$script:series.Entries[$i]
            if($e.Status -eq 'captured'){
                if($script:rec.Count -ne $e.Capture.Count -or $ui.Plot.Children.Count -ne $(if($e.Capture.Format -ceq 'ds213.raw-mixed.v1'){28}else{24}) -or !$ui.SaveCsv.IsEnabled){throw 'Messfenster nicht einzeln auswählbar.'}
            }else{
                if($script:rec -or $ui.Plot.Children.Count -ne 20 -or $ui.SaveCsv.IsEnabled -or $ui.Reading.Text){throw 'Datenlücke wurde nicht sauber angezeigt.'}
            }
        }
        $window.Close()
        'DS213_FILMSTREIFEN_SELFTEST_OK'
        return
    }
    if($script:rec.Format -ceq 'ds213.raw-mixed.v1' -and !$ReferencePath){
        if($ui.Plot.Children.Count -ne 28 -or !$ui.Reading.Text.Contains('Flanken')){throw 'Vierkanalansicht unvollständig.'}
        if($ui.DecodePanel.Visibility -ne 'Visible'){throw 'Protokolldecoder fehlt.'}
        $ui.DecodePanel.IsExpanded=$true
        $ui.DecodeGo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        if(!$ui.DecodeResults.Text){throw 'Protokolldecoder hat keinen Status gemeldet.'}
        if($env:DS213_TEST_I2C_FIXTURE -eq '1'){
            $t=$ui.DecodeResults.Text
            if($t -notmatch '10-Bit-Praefix' -or $t -notmatch '10 Bit: 0x255 Schreiben' -or $t -notmatch '10 Bit: 0x255 Lesen' -or $t -notmatch '0x7C' -or $t -match '7 Bit: 0x7A'){throw '10-Bit-Adresse oder Rohdaten in GUI falsch'}
            'DS213_I2C_ADDRESS_GUI_OK'
        }
        $ui.DecodeKind.SelectedIndex=4
        if($ui.SpiOptions.Visibility -ne 'Visible' -or $ui.BitStep.Visibility -ne 'Collapsed'){throw 'SPI-Eingabefelder falsch.'}
        $ui.DecodeGo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        if($ui.DecodeResults.Text -notmatch 'CS-Schwellen'){throw 'SPI ohne Schwellen akzeptiert.'}
        if($env:DS213_TEST_LEGACY_UART_FIXTURE -eq '1'){
            $ui.BitStep.Text='8'
            foreach($index in 2,3){
                $ui.DecodeKind.SelectedIndex=$index
                $ui.DecodeGo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
                if($ui.DecodeResults.Text -notmatch 'Stoppbit fehlerhaft' -or $ui.DecodeResults.Text -notmatch '0xA5' -or $ui.DecodeResults.Text -match '0x15'){throw 'Legacy UART recovery in GUI fehlt'}
            }
            'DS213_LEGACY_UART_GUI_OK'
        }
        if($env:DS213_TEST_SPI_FIXTURE -eq '1'){
            $ui.SpiLow.Text='80';$ui.SpiHigh.Text='165'
            $ui.DecodeGo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            if($ui.DecodeResults.Text -notmatch '0x96' -or $ui.DecodeResults.Text -notmatch '0x2D'){throw 'SPI-Ergebnis in GUI fehlt'}
            # Native WPF events: decode again with the original synthetic
            # settings, then change each input and require stale text invalidation.
            $cases=@(
                @('BitStep','Text','9','8'),@('SpiMode','SelectedIndex',1,0),@('SpiSelect','SelectedIndex',1,0),
                @('SpiLow','Text','81','80'),@('SpiHigh','Text','166','165'),
                @('SpiActiveHigh','IsChecked',$true,$false),@('SpiLsb','IsChecked',$true,$false)
            )
            $newStatus='Einstellungen geaendert. Bitte erneut auswerten.'
            $ui.BitStep.Text='8'
            foreach($case in $cases){
                $ui.DecodeGo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
                if($ui.DecodeResults.Text -notmatch '0x96' -or $ui.DecodeResults.Text -notmatch '0x2D'){throw 'Synthetic SPI control failed'}
                $control=$ui[$case[0]];$property=$case[1]
                $control.$property=$case[2]
                if($ui.DecodeResults.Text -cne $newStatus){throw ('Stale result: '+$case[0])}
                if($property -eq 'IsChecked'){
                    # Uncheck event must also invalidate any previous result.
                    $ui.DecodeResults.Text='Synthetic prior result'
                    $control.$property=$case[3]
                    if($ui.DecodeResults.Text -cne $newStatus){throw ('Stale unchecked result: '+$case[0])}
                }else{$control.$property=$case[3]}
            }
            $ui.DecodeGo.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            if($ui.DecodeResults.Text -notmatch '0x96' -or $ui.DecodeResults.Text -notmatch '0x2D'){throw 'Synthetic SPI recovery failed'}
            'DS213_DECODE_INPUT_INVALIDATION_NATIVE_10_CHECKS_OK'

        }

        $window.Close()
        'DS213_MIXED_ANALYSE_SELFTEST_OK'
        return
    }
    if($ReferencePath -and ($script:rec.Format -ceq 'ds213.raw-mixed.v1' -or $script:ref.Format -ceq 'ds213.raw-mixed.v1')){
        $shouldOverlay=(Get-Ds213Comparison $script:rec $script:ref).CanOverlay
        if($shouldOverlay){
            if($ui.Plot.Children.Count -ne 32 -or $ui.RefPlot.Visibility -ne 'Collapsed'){throw 'Mixed overlay not displayed'}
            $ui.CursorA.Value=12;$ui.CursorB.Value=13
            $diff=Get-Ds213ComparisonCursor $script:rec $script:ref 12
            foreach($k in 'C','D'){
                $expected='{0} {1}/{2} {3}' -f $k,$diff.($k+'Primary'),$diff.($k+'Reference'),$(if($diff.($k+'Matches')){'gleich'}else{'abweichend'})
                if(!$ui.CompareReading.Text.Contains($expected)){throw 'Digital cursor comparison missing'}
            }
            $ui.ShiftBox.Value=$ui.ShiftBox.Maximum
            $window.UpdateLayout()
            if(@($ui.Plot.Children | Where-Object {$_ -is [Windows.Shapes.Ellipse]}).Count -ne 4 -or $ui.CompareReading.Text -notmatch 'keine Differenz'){throw 'Mixed single-point overlap or no-overlap cursor wrong'}
            $ui.ShiftReset.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            if($ui.ShiftBox.Value -ne 0){throw 'Mixed shift reset failed'}
        }else{
            $expected=if($script:ref.Format -ceq 'ds213.raw-mixed.v1'){26}else{22}
            if($ui.RefPlot.Visibility -ne 'Visible' -or $ui.RefPlot.Children.Count -ne $expected -or $ui.CompareReading.Visibility -ne 'Collapsed'){throw 'Mixed incompatible reference incorrectly combined'}
        }
        $window.Close();'DS213_MIXED_REFERENCE_SELFTEST_OK';return
    }
    if($ReferencePath){
        $shouldOverlay=(Get-Ds213Comparison $script:rec (Import-Ds213Recording $ReferencePath)).CanOverlay
        if($shouldOverlay -ne [bool]$script:comparison.CanOverlay -or ($shouldOverlay -and $ui.Plot.Children.Count -ne 26) -or (!$shouldOverlay -and $ui.RefPlot.Children.Count -ne 22)){
            throw "Die geladenen Dateien wurden nicht korrekt dargestellt: erwartet=$shouldOverlay ist=$($script:comparison.CanOverlay) Punkte=$($ui.Plot.Children.Count) Referenzlinien=$($ui.RefPlot.Children.Count) Achsbreite=$($ui.Plot.ActualWidth)."
        }
        Set-Reference $null
    }
    if(!$ui.Reading.Text.Contains('Periodenhinweis A:') -or !$ui.Reading.Text.Contains('Periodenhinweis B:')){throw 'Periodenhinweise fehlen.'}
    if(!$Path -and !$ui.Reading.Text.Contains('52 Samples/Periode')){throw 'Erwarteter Demo-Periodenhinweis fehlt.'}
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
    $ui.ShiftRight.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    if($ui.ShiftBox.Value -ne 1 -or !$ui.CompareReading.Text.Contains(('Ref #{0}' -f ($i1-1)))){throw 'Positiver Shift oder Referenzindex falsch'}
    $ui.ShiftBox.Value=$ui.ShiftBox.Maximum
    if($ui.CompareReading.Text -notmatch 'keine Differenz' -or $ui.Plot.Children.Count -ne 24){throw 'Kein Überhang oder Referenz fälschlich im Zoom sichtbar'}
    $ui.ZoomOut.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    if(@($ui.Plot.Children | Where-Object {$_ -is [Windows.Shapes.Ellipse]}).Count -ne 2){throw 'Einzelner Überlappungspunkt fehlt'}
    $ui.ShiftReset.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    if($ui.ShiftBox.Value -ne 0 -or !$ui.CompareReading.Text.Contains(('Ref #{0}' -f $i1))){throw 'Shift-Reset falsch'}
    $ui.ShiftBox.Value=-1
    Set-Reference $same
    if($ui.ShiftBox.Value -ne 0){throw 'Neue Referenz darf alten Shift nicht übernehmen'}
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
