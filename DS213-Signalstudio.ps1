[CmdletBinding()]
param([string]$Path,[switch]$SelfTest,[switch]$CanSelfTest,[switch]$BafangCanSelfTest,[switch]$SourceSwitchSelfTest,[switch]$OverviewSelfTest,[switch]$VcdSelfTest,[switch]$TimingStatusSelfTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Protocol.ps1')
[xml]$x=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'DS213-Signalstudio.xaml') -Raw
$window=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($x))
$ui=@{};foreach($n in 'OpenCapture','Decode','Estimate','ShowOverview','SaveCsv','SaveJson','SaveVcd','SourceInfo','Protocol','Channel','Samples','Invert','UartOptions','DataBits','Parity','Stops','SampleRate','BaudRate','AnalogOptions','AnalogLow','AnalogHigh','TimingAssist','Hint','Summary','Details','Events','Status','FilterPanel','FilterChannel','FilterValidity','FilterId','FilterData','ApplyFilter','ResetFilter','FilterInfo','BafangCan'){$ui[$n]=$window.FindName($n);if(!$ui[$n]){throw "UI fehlt: $n"}}
$script:signal=$null;$script:events=@();$script:report=$null;$script:timingStatusText=$null
function Clear-Result {
 $script:events=@();$script:report=$null;$script:timingStatusText=$null;$ui.Events.ItemsSource=$null;$ui.SaveCsv.IsEnabled=$false;$ui.SaveJson.IsEnabled=$false
 $ui.FilterPanel.IsEnabled=$false;$ui.FilterInfo.Text='Anzeige: ungefiltert. Export enthaelt immer alle Ereignisse.'
 $ui.Summary.Text='Keine Dekodierung.';$ui.Details.Text='';$ui.Status.Text=''
}
function Update-SourceChannels {
 $can=$ui.Protocol.SelectedIndex -eq 1
 $available=@($false,$false,$false,$false,$false,$false,$false)
 if($script:signal){
  $c=$null -ne $script:signal.C -and $script:signal.C.Count -eq $script:signal.Count
  $d=$null -ne $script:signal.D -and $script:signal.D.Count -eq $script:signal.Count
  $native=$script:signal.Format -cin 'ds213.raw-pair.v1','ds213.raw-mixed.v1'
  $a=$native -and $null -ne $script:signal.A -and $script:signal.A.Count -eq $script:signal.Count -and $script:signal.CouplingA -in 1,3
  $b=$native -and $null -ne $script:signal.B -and $script:signal.B.Count -eq $script:signal.Count -and $script:signal.CouplingB -in 1,3
  $differential=$a -and $b -and $script:signal.RangeA -eq $script:signal.RangeB -and $script:signal.CouplingA -eq $script:signal.CouplingB -and $script:signal.PositionA -eq $script:signal.PositionB
  $available=@($c,$d,($c -and $d -and !$can),$a,$b,($a -and $b -and !$can),($differential -and $can))
 }
 for($i=0;$i -lt $available.Count;$i++){$ui.Channel.Items[$i].IsEnabled=[bool]$available[$i]}
 $enabled=@(0..6|Where-Object {$available[$_]})
 $ui.Channel.IsEnabled=$enabled.Count -gt 0
 if(!$enabled.Count){$ui.Channel.SelectedIndex=-1;return}
 if($ui.Channel.SelectedIndex -notin $enabled){$ui.Channel.SelectedIndex=$enabled[0]}
}
function Draw-Overview($state){
 $first=0;$end=0
 if(![int]::TryParse($state.First.Text,[ref]$first) -or ![int]::TryParse($state.Last.Text,[ref]$end) -or $first -lt 0 -or $end -lt $first -or $end -ge $state.Signal.Count){throw 'Bitte gueltige Sample-Indizes von 0 bis zum letzten Sample eingeben.'}
 $w=$state.Plot.ActualWidth;$h=$state.Plot.ActualHeight
 if($w -lt 150 -or $h -lt 100){return}
 $left=92.0;$right=$w-14.0;$plotWidth=$right-$left
 $span=$end-$first+1;$bucketCount=[Math]::Min(1600,[Math]::Max(1,[int][Math]::Floor($plotWidth)))
 $lanes=@([Ds213.Protocol.Decoder]::Overview($state.Signal.A,$state.Signal.B,$state.Signal.C,$state.Signal.D,$first,$end+1,$bucketCount))
 $state.Plot.Children.Clear();$state.Lanes=$lanes;$state.FirstShown=$first;$state.LastShown=$end
 $laneHeight=($h-42)/$lanes.Count
 $color=@{A='#64DEF7';B='#FFD16D';C='#86EFAC';D='#D8A7FF'}
 function Label($text,$x,$y,$brush){$l=[Windows.Controls.TextBlock]::new();$l.Text=$text;$l.Foreground=$brush;$l.FontFamily=[Windows.Media.FontFamily]::new('Segoe UI');$l.FontSize=12;[Windows.Controls.Canvas]::SetLeft($l,$x);[Windows.Controls.Canvas]::SetTop($l,$y);$null=$state.Plot.Children.Add($l)}
 $muted=[Windows.Media.BrushConverter]::new().ConvertFromString('#A8B9D2');$grid=[Windows.Media.BrushConverter]::new().ConvertFromString('#26364E')
 for($i=0;$i -lt $lanes.Count;$i++){
  $lane=$lanes[$i];$top=8+$i*$laneHeight;$bottom=$top+$laneHeight-12;$scale=if($lane.Digital){1.0}else{255.0};$brush=[Windows.Media.BrushConverter]::new().ConvertFromString($color[$lane.Channel])
  Label ("Kanal "+$lane.Channel) 8 $top $brush
  Label ($(if($lane.Digital){'0 / 1'}else{'0..255 ADC'})) 8 ($top+16) $muted
  foreach($y in $top,$bottom){$line=[Windows.Shapes.Line]::new();$line.X1=$left;$line.X2=$right;$line.Y1=$y;$line.Y2=$y;$line.Stroke=$grid;$null=$state.Plot.Children.Add($line)}
  $geometry=[Windows.Media.StreamGeometry]::new();$ctx=$geometry.Open()
  try{
   if($span -le $bucketCount){
    $j=0;foreach($bucket in $lane.Buckets){
     $x=$left+$plotWidth*($bucket.Start-$first)/[Math]::Max(1,$span-1);$y=$bottom-($bottom-$top)*$bucket.First/$scale;$point=[Windows.Point]::new($x,$y)
     if(!$j){$ctx.BeginFigure($point,$false,$false);if($span -eq 1){$ctx.LineTo([Windows.Point]::new($x+2,$y),$true,$false)}}else{if($lane.Digital){$ctx.LineTo([Windows.Point]::new($x,$previousY),$true,$false)};$ctx.LineTo($point,$true,$false)};$previousY=$y;$j++
    }
   }else{
    # Each horizontal segment is an observed constant bucket; a vertical
    # range means extrema in the bucket, not a reconstructed edge time.
    foreach($bucket in $lane.Buckets){
     $x1=$left+$plotWidth*($bucket.Start-$first)/$span;$x2=$left+$plotWidth*($bucket.EndExclusive-$first)/$span;$x=($x1+$x2)/2
     $yMin=$bottom-($bottom-$top)*$bucket.Min/$scale;$yMax=$bottom-($bottom-$top)*$bucket.Max/$scale
     if($bucket.Min -eq $bucket.Max){$ctx.BeginFigure([Windows.Point]::new($x1,$yMin),$false,$false);$ctx.LineTo([Windows.Point]::new($x2,$yMin),$true,$false)}else{$ctx.BeginFigure([Windows.Point]::new($x,$yMin),$false,$false);$ctx.LineTo([Windows.Point]::new($x,$yMax),$true,$false)}
    }
   }
  }finally{$ctx.Close()}
  $geometry.Freeze();$path=[Windows.Shapes.Path]::new();$path.Data=$geometry;$path.Stroke=$brush;$path.StrokeThickness=1.6;$path.Tag=$lane.Channel;$null=$state.Plot.Children.Add($path)
 }
 Label ("Sample $first") $left ($h-27) $muted
 Label ("Sample $end") ([Math]::Max($left,$right-105)) ($h-27) $muted
 $state.Status.Text=('{0:N0} Samples | {1} Spuren | {2}' -f $span,$lanes.Count,$(if($span -le $bucketCount){'Einzelwerte; C/D als Stufen'}else{'Min/Max je Spalte; Flankenzeit nur im Detailbereich sichtbar'}))
}
function New-OverviewWindow($signal,$event,$owner){
 [xml]$layout=@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Title="DS213 | Rohsignal" Width="1050" Height="635" MinWidth="660" MinHeight="440" WindowStartupLocation="CenterOwner" Background="#0B1120" Foreground="#E8F0FB" FontFamily="Segoe UI" FontSize="14">
 <Window.Resources><Style TargetType="Button"><Setter Property="Padding" Value="10,6"/><Setter Property="Margin" Value="5,0,5,4"/><Setter Property="Background" Value="#DCE9F9"/><Setter Property="Foreground" Value="#111827"/><Setter Property="BorderBrush" Value="#7B9BB9"/><Setter Property="MinHeight" Value="32"/></Style></Window.Resources>
 <Grid Background="#0B1120" Margin="20"><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
 <StackPanel><TextBlock Text="Rohsignal" FontSize="27" FontWeight="Bold"/><TextBlock Name="OverviewSource" TextWrapping="Wrap" Foreground="#A8B9D2" Margin="0,4,0,10"/><TextBlock Text="A/B: ADC-Rohcounts, C/D: Logikwerte. Keine automatische Spannungs- oder Zeitkalibrierung." TextWrapping="Wrap" Foreground="#A8B9D2" Margin="0,0,0,10"/></StackPanel>
 <WrapPanel Grid.Row="1" Margin="0,0,0,12"><TextBlock Text="Sample von" VerticalAlignment="Center"/><TextBox Name="First" Width="84" ToolTip="Erster Sampleindex (inklusive)" Margin="7,0,10,0"/><TextBlock Text="bis" VerticalAlignment="Center"/><TextBox Name="Last" Width="84" ToolTip="Letzter Sampleindex (inklusive)" Margin="7,0,10,0"/><Button Name="Apply" Content="Bereich anzeigen"/><Button Name="Full" Content="Ganzes Signal"/><Button Name="EventZoom" Content="Markiertes Ereignis" IsEnabled="False"/></WrapPanel>
 <Border Grid.Row="2" Background="#101B2D" CornerRadius="10" BorderBrush="#243651" BorderThickness="1" Padding="4"><Canvas Name="OverviewPlot" ClipToBounds="True"/></Border>
 <TextBlock Name="OverviewStatus" Grid.Row="3" TextWrapping="Wrap" Foreground="#FFD16D" Margin="0,10,0,0"/>
 </Grid></Window>
"@
 $win=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($layout));if($owner -and $owner.IsVisible){$win.Owner=$owner}else{$win.WindowStartupLocation='CenterScreen'}
 $state=[pscustomobject]@{Window=$win;Signal=$signal;Event=$event;First=$win.FindName('First');Last=$win.FindName('Last');Plot=$win.FindName('OverviewPlot');Status=$win.FindName('OverviewStatus');Lanes=@();FirstShown=-1;LastShown=-1;EventZoom=$win.FindName('EventZoom')}
 $win.FindName('OverviewSource').Text=('{0} | {1:N0} Samples | {2}' -f $signal.Source.FileName,$signal.Count,$signal.Format)
 $state.First.Text='0';$state.Last.Text=[string]($signal.Count-1)
 $state.EventZoom.IsEnabled=($event -and $event.Start -ge 0 -and $event.EndExclusive -gt $event.Start -and $event.EndExclusive -le $signal.Count)
 $draw=${function:Draw-Overview}
 $refresh={try{& $draw $state}catch{$state.Status.Text=$_.Exception.Message}}.GetNewClosure()
 $win.FindName('Apply').Add_Click($refresh)
 $win.FindName('Full').Add_Click({$state.First.Text='0';$state.Last.Text=[string]($state.Signal.Count-1);& $refresh}.GetNewClosure())
 $state.EventZoom.Add_Click({if($state.EventZoom.IsEnabled){$state.First.Text=[string]$state.Event.Start;$state.Last.Text=[string]($state.Event.EndExclusive-1);& $refresh}}.GetNewClosure())
 $state.Plot.Add_SizeChanged($refresh)
 $state
}
function Load-Signal([string]$file){
 Clear-Result;Reset-FilterFields;$script:signal=$null;$ui.Decode.IsEnabled=$false;$ui.Estimate.IsEnabled=$false;$ui.ShowOverview.IsEnabled=$false;$ui.SaveVcd.IsEnabled=$false;$ui.SourceInfo.Text='Noch kein Signal geladen.'
 # Capture-specific assumptions are not inherited from a previous file.
 Update-SourceChannels
 foreach($name in 'Samples','SampleRate','BaudRate','AnalogLow','AnalogHigh'){$ui[$name].Text=''}
 $ui.Invert.IsChecked=$false;$ui.DataBits.SelectedIndex=3;$ui.Parity.SelectedIndex=0;$ui.Stops.SelectedIndex=0;$ui.BafangCan.IsChecked=$false
 $script:signal=Import-Ds213SignalWindow $file
 Update-SourceChannels
 $ui.SourceInfo.Text=("{0} • {1} Samples • {2}" -f [IO.Path]::GetFileName($file),$script:signal.Count,$(if($script:signal.Format -ceq "ds213.raw-pair.v1"){"A/B Rohdaten"}elseif($script:signal.Format -ceq "ds213.raw-mixed.v1"){"A/B/C/D gemeinsam"}elseif($script:signal.Format -ceq "echo-csv-v1"){"ECHO CSV: C/D, A/B Rohcounts; Zeitbasis nur Beschriftung"}elseif($script:signal.Format -ceq "echo-buf-v1"){"ECHO BUF: C/D, A/B Rohcounts; Zeitbasis nicht verifiziert"}elseif($script:signal.Format -ceq "mixed-csv"){"CSV: C/D, A/B Rohcounts; keine verifizierten Einstellungen"}elseif($script:signal.Format -ceq "analog-csv"){"CSV: A/B Rohcounts; keine verifizierten Einstellungen"}else{"C/D CSV"}))
 $ui.Decode.IsEnabled=$ui.Channel.IsEnabled;$ui.Estimate.IsEnabled=$ui.Channel.IsEnabled;$ui.ShowOverview.IsEnabled=$true;Update-VcdAvailability
 $ui.Status.Text=if($script:signal.Format -ceq 'analog-csv'){'A/B-CSV: Rohsignal und VCD verfuegbar. Fuer Dekodierung die native .ds213rec-Aufnahme mit Geraeteeinstellungen laden.'}else{'Neue Aufnahme: Bitzeit und ggf. ADC-Schwellen ausdruecklich einstellen.'}
}
function Number([string]$s,[string]$name){
 if([string]::IsNullOrWhiteSpace($s)){return 0.0}
 $n=0.0
 if(![double]::TryParse($s.Trim().Replace(',','.'),[Globalization.NumberStyles]::AllowDecimalPoint,[Globalization.CultureInfo]::InvariantCulture,[ref]$n) -or ![double]::IsFinite($n) -or $n -le 0){throw "$name muss positiv sein."}
 return $n
}
function Update-VcdAvailability {
 $ready=$false;$reason='Rohsignal laden und eine verifizierte Abtastrate eingeben.'
 if($script:signal){
  try{
   $rate=Number $ui.SampleRate.Text 'Abtastrate'
   $null=[Ds213.Protocol.Decoder]::VcdLastTick([int]$script:signal.Count,$rate)
   $ready=$true;$reason='Alle aufgezeichneten Spuren; relative Zeit aus der eingegebenen Abtastrate.'
  }catch{
   $reason=if($_.Exception.InnerException){$_.Exception.InnerException.Message}else{$_.Exception.Message}
  }
 }
 $ui.SaveVcd.IsEnabled=$ready
 $ui.SaveVcd.ToolTip=$reason
 [Windows.Controls.ToolTipService]::SetShowOnDisabled($ui.SaveVcd,$true)
}
function Save-RawVcd([string]$file){
 if(!$script:signal){throw 'Kein Signal geladen.'}
 $rate=Number $ui.SampleRate.Text 'Abtastrate';if($rate -le 0){throw 'VCD benoetigt eine ausdruecklich verifizierte Abtastrate.'}
 Export-Ds213SignalVcd -Window $script:signal -Path $file -SampleRateHz $rate
}
function Reset-FilterFields {
 $ui.FilterChannel.SelectedIndex=0;$ui.FilterValidity.SelectedIndex=0;$ui.FilterId.Text='';$ui.FilterData.Text=''
}
function Apply-ResultFilter {
 if(!$script:report){return}
 try {
  $channel=@('','A','B','C','D','A-B')[$ui.FilterChannel.SelectedIndex];$validity=$ui.FilterValidity.SelectedIndex
  $id=$null;$idText=$ui.FilterId.Text.Trim()
  if($idText){
   if($script:report.Protocol -ne 'Can' -or $idText -notmatch '^(?:0x)?[0-9a-f]{1,8}$'){throw 'CAN-ID: 1 bis 8 Hexstellen, optional 0x.'}
   $id=[Convert]::ToUInt32(($idText -replace '^0x',''),16)
   if($id -gt 0x1FFFFFFF){throw 'CAN-ID liegt ueber 29 Bit.'}
  }
  $data=$ui.FilterData.Text.Trim().ToUpperInvariant();$fragment=$null
  if($data){
   $tokens=@($data -split '\s+')
   if($script:report.Protocol -eq 'Can'){
    if($tokens.Count -eq 1 -and $data -match '^(?:[0-9A-F]{2}){1,8}$'){$tokens=@([regex]::Matches($data,'[0-9A-F]{2}')|ForEach-Object Value)}
    if($tokens.Count -gt 8 -or @($tokens|Where-Object {$_ -notmatch '^[0-9A-F]{2}$'}).Count){throw 'CAN-Daten: ganze Hex-Bytes, z.B. 12 34 oder 1234.'}
   }else{
    if($tokens.Count -ne 1 -or $tokens[0] -notmatch '^[0-9A-F]{2,3}$'){throw 'UART-Daten: genau ein Hex-Zeichen (2 oder 3 Stellen).'}
   }
   $fragment='(?:^| )'+[regex]::Escape(($tokens -join ' '))+'(?: |$)'
  }
  $filtered=@($script:events|Where-Object {
   (!$channel -or $_.Channel -eq $channel) -and
   ($validity -eq 0 -or ($validity -eq 1 -and $_.Valid) -or ($validity -eq 2 -and !$_.Valid)) -and
   ($null -eq $id -or ($null -ne $_.Identifier -and [uint32]$_.Identifier -eq $id)) -and
   (!$fragment -or ($_.DataHex -and $_.DataHex -match $fragment))
  })
  $ui.Events.ItemsSource=$filtered
  $ui.FilterInfo.Text=('Anzeige: {0}/{1} Ereignisse. Export enthaelt immer alle Ereignisse.' -f $filtered.Count,$script:events.Count)
 }catch{$ui.FilterInfo.Text=('Filter nicht angewendet; letzte Anzeige bleibt. '+$_.Exception.Message)}
}
function Decode-Signal {
 Clear-Result
 if(!$script:signal){return}
 try{
  $protocol=if($ui.Protocol.SelectedIndex -eq 1){'Can'}else{'Uart'}
  $channel=@('C','D','Both','A','B','AnalogBoth','A-B')[$ui.Channel.SelectedIndex]
  $lo=$null;$hi=$null
  if($ui.Channel.SelectedIndex -ge 3){$l=0;$h=0;if(![int]::TryParse($ui.AnalogLow.Text,[ref]$l) -or ![int]::TryParse($ui.AnalogHigh.Text,[ref]$h)){throw 'Bitte zwei ganze ADC-Schwellen eingeben.'};$lo=$l;$hi=$h}
  $sampleRate=Number $ui.SampleRate.Text 'Abtastrate';$baud=Number $ui.BaudRate.Text 'Baudrate';$spb=Get-Ds213BitSamples -SamplesPerBit (Number $ui.Samples.Text 'Samples/Bit') -SampleRateHz $sampleRate -Baud $baud
  $script:events=@(Read-Ds213SignalWindow -Window $script:signal -Protocol $protocol -Channel $channel -SamplesPerBit $spb -SampleRateHz $sampleRate -DataBits ($ui.DataBits.SelectedIndex+5) -Parity (@('None','Even','Odd')[$ui.Parity.SelectedIndex]) -StopBits ($ui.Stops.SelectedIndex+1) -Invert:([bool]$ui.Invert.IsChecked) -AnalogLow $lo -AnalogHigh $hi)
  $valid=@($script:events|Where-Object Valid).Count;$bad=$script:events.Count-$valid
  $ui.Events.ItemsSource=$script:events
  $ui.Summary.Text="{0} Ereignisse • {1} vollständig gültig • {2} Fehler/unvollständig" -f $script:events.Count,$valid,$bad
  $ui.Details.Text=("{0:F3} Samples/Bit. {1}" -f $spb,$(if($sampleRate -gt 0){'Zeiten relativ aus der eingegebenen Abtastrate.'}else{'Keine bestätigte Abtastrate: Zeitspalten leer.'}))
  $ui.Status.Text=if(!$script:events.Count){'Kein vollständig erkennbarer Start – Pegel, Bitrate und erfasste Fenster prüfen.'}elseif($protocol -eq 'Can'){'CAN: CRC, ACK und Format getrennt geprüft. CAN FD wird nicht als klassisches CAN ausgegeben.'}else{'UART: Daten werden nur für vollständig gültige Zeichen angezeigt.'}
  $summary=if($protocol -eq 'Can'){@(Get-Ds213CanSummary $script:events)}else{@(Get-Ds213UartBursts $script:events)}
  if($protocol -eq 'Can'){
      $ui.Details.Text+=' • '+$summary.Count+' beobachtete IDs/Rahmenarten, davon '+@($summary|Where-Object {$_.Valid -gt 0}).Count+' mit vollstaendig bestaetigten Frames. JSON trennt beobachtete und bestaetigte Intervalle.'
  }else{
      $ui.Details.Text+=' • '+$summary.Count+' beobachtete Zeichenfolgen (3,5 Bit Leerlauf; keine bestätigten Anwendungsrahmen).'
  }
  $script:report=New-Ds213ProtocolReport -Window $script:signal -Protocol $protocol -Channel $channel -SamplesPerBit $spb -SampleRateHz $sampleRate -Baud $baud -Invert ([bool]$ui.Invert.IsChecked) -DataBits ($ui.DataBits.SelectedIndex+5) -Parity (@('None','Even','Odd')[$ui.Parity.SelectedIndex]) -StopBits ($ui.Stops.SelectedIndex+1) -AnalogLow $lo -AnalogHigh $hi -Events $script:events -Summary @($summary)
  if($protocol -eq 'Can' -and [bool]$ui.BafangCan.IsChecked){
    $app=Get-Ds213BafangCanTelemetry $script:events; $script:report.Application=$app
    $ui.Details.Text+=' | Bafang: '+$app.DecodedCount+' interpretierte Telemetrieframes (experimentell), '+$app.UnclassifiedFrameCount+' nicht zugeordnet. JSON enthaelt alle Zuordnungen.'
    if($app.CandidateCount -gt 0){$ui.Details.Text+=(" | {0} Hoch-DLC-Kandidaten, Bedeutung unbestaetigt (separat im JSON)." -f $app.CandidateCount)}
    $last=@($app.Rows|Where-Object {$_.Telemetry.Kind -eq 'ControllerStatus'})|Select-Object -Last 1
    if($last){$t=$last.Telemetry;$ui.Details.Text+=(' | zuletzt: {0:F2} km/h; {1:F2} V; Strom-Rohwert {2}.' -f $t.SpeedKmh,$t.VoltageV,$t.CurrentRaw)}
  }
  $ui.SaveCsv.IsEnabled=($script:events.Count -gt 0);$ui.SaveJson.IsEnabled=$true
  $ui.FilterPanel.IsEnabled=$true;$ui.FilterId.IsEnabled=($protocol -eq 'Can');Apply-ResultFilter
 }catch{$ui.Status.Text=$_.Exception.Message}
}
function Save-Frames([string]$file,[bool]$json){
 if(!$script:report){throw 'Keine Auswertung.'}
 if(Test-Path -LiteralPath $file){throw 'Zieldatei existiert bereits.'}
 if($json){
  $text=$script:report|ConvertTo-Json -Depth 8 -ErrorAction Stop
  Write-Ds213AtomicText $file $text
 }else{
  if(!$script:events.Count){throw 'Keine Frames.'}
  Export-Ds213ProtocolCsv $script:events $file
 }
}
$ui.OpenCapture.Add_Click({$dlg=[Microsoft.Win32.OpenFileDialog]::new();$dlg.Filter='Signalaufnahme (*.ds213rec;*.csv;*.buf)|*.ds213rec;*.csv;*.buf';if($dlg.ShowDialog($window)){try{Load-Signal $dlg.FileName}catch{$ui.Status.Text=$_.Exception.Message}}})
$ui.ShowOverview.Add_Click({if($script:signal){try{$preview=New-OverviewWindow $script:signal $ui.Events.SelectedItem $window;$null=$preview.Window.ShowDialog()}catch{$ui.Status.Text=$_.Exception.Message}}})
$ui.Decode.Add_Click({Decode-Signal})
$ui.Estimate.Add_Click({
 $script:timingStatusText=$null
 try{
  if(!$script:signal){return}
  $protocol=if($ui.Protocol.SelectedIndex -eq 1){'Can'}else{'Uart'}
  $channel=@('C','D','Both','A','B','AnalogBoth','A-B')[$ui.Channel.SelectedIndex]
  if($channel -in 'Both','AnalogBoth'){throw 'Für die Bitzeitschätzung eine einzelne Spur auswählen.'}
  $lo=$null;$hi=$null
  if($ui.Channel.SelectedIndex -ge 3){$l=0;$h=0;if(![int]::TryParse($ui.AnalogLow.Text,[ref]$l) -or ![int]::TryParse($ui.AnalogHigh.Text,[ref]$h)){throw 'Bitte zwei ganze ADC-Schwellen eingeben.'};$lo=$l;$hi=$h}
  $candidates=@(Find-Ds213SignalTiming -Window $script:signal -Channel $channel -Protocol $protocol -AnalogLow $lo -AnalogHigh $hi)
  $ui.Status.Text=if(!$candidates.Count){'Zu wenige regelmäßige Flanken für eine Bitzeit-Hypothese.'}else{ 'Mögliche Samples/Bit (keine automatische Wahl): '+(($candidates|ForEach-Object {'{0:F1} ({1}/{2} Flankenabstände)' -f $_.SamplesPerBit,$_.MatchingIntervals,$_.ObservedIntervals}) -join ' • ')}
  if($ui.TimingAssist.IsChecked -eq $true){
   $advice=Find-Ds213SignalTimingAdvisory -Window $script:signal -Channel $channel -Protocol $protocol -AnalogLow $lo -AnalogHigh $hi
   $qualityNames=@{insufficient_or_noise='zu wenige Intervalle / Rauschen';weak_or_mixed='schwach oder gemischt';periodic_only='nur periodische Flanken';ambiguous='mehrdeutig';timing_hypothesis_supported='Bitzeit-Hypothese gestuetzt (kein Protokollnachweis)'}
   $grid=$advice.IsolatedPulseGrid
   $text=if(!$grid.Candidates.Count){'keine Kandidaten'}else{($grid.Candidates|Select-Object -First 3|ForEach-Object {'{0:F1} ({1}/{2})' -f $_.SamplesPerBit,$_.MatchingIntervals,$_.ObservedIntervals}) -join ', '}
   $rawQuality=$qualityNames[$advice.RawGrid.Quality];$filteredQuality=$qualityNames[$grid.Quality]
   $ui.Status.Text+="`nOptionale Analyse: Rohgitter $rawQuality. Analysekopie: $($advice.ExcludedIsolatedPulseSamples) Einzelpulse ausgelassen; $filteredQuality; $text. Rohdaten und Dekodierung unveraendert."
   if($advice.PulseClusterFallbackEligible){
    $fallback=$advice.PulseClusterFallbackGrid;$q=$qualityNames[$fallback.Quality]
    $ft=if(!$advice.PulseClusterFallbackSupported){'keine gestuetzte Bitzeit'}else{($fallback.Candidates|Select-Object -First 3|ForEach-Object {'{0:F1} ({1}/{2})' -f $_.SamplesPerBit,$_.MatchingIntervals,$_.ObservedIntervals}) -join ', '}
    $ui.Status.Text+="`nSeparate Flankencluster-Hypothese: $($advice.PulseClusterCollapsedEdges)/$($advice.PulseClusterRawEdges) Flanken zusammengefasst; $q; $ft. Keine automatische Wahl."
   }
  }
  $script:timingStatusText=$ui.Status.Text
 }catch{$ui.Status.Text=$_.Exception.Message}
})

$ui.Protocol.Add_SelectionChanged({$can=$ui.Protocol.SelectedIndex -eq 1;$ui.UartOptions.Visibility=if($can){'Collapsed'}else{'Visible'};$ui.BafangCan.Visibility=if($can){'Visible'}else{'Collapsed'};Update-SourceChannels;Reset-FilterFields;Clear-Result})
$ui.Channel.Add_SelectionChanged({$ui.AnalogOptions.Visibility=if($ui.Channel.SelectedIndex -ge 3){'Visible'}else{'Collapsed'};Clear-Result})
function Invalidate-TimingStatus {
 if($script:timingStatusText -and $ui.Status.Text -ceq $script:timingStatusText){
  $ui.Status.Text='Bitzeitschaetzung: Einstellungen geaendert. Bitte erneut schaetzen.'
 }
 $script:timingStatusText=$null
}
function Invalidate-Settings {
 if($script:report){
  Clear-Result
  $ui.Status.Text='Einstellungen geaendert. Bitte erneut auswerten, bevor exportiert wird.'
 }else{Invalidate-TimingStatus}
}
foreach($name in 'Samples','SampleRate','BaudRate','AnalogLow','AnalogHigh'){$ui[$name].Add_TextChanged({Invalidate-Settings})}
$ui.SampleRate.Add_TextChanged({Update-VcdAvailability})
foreach($name in 'DataBits','Parity','Stops'){$ui[$name].Add_SelectionChanged({Invalidate-Settings})}
$ui.BafangCan.Add_Checked({Invalidate-Settings});$ui.BafangCan.Add_Unchecked({Invalidate-Settings});
$ui.Invert.Add_Checked({Invalidate-Settings});$ui.Invert.Add_Unchecked({Invalidate-Settings})
$ui.TimingAssist.Add_Checked({Invalidate-TimingStatus});$ui.TimingAssist.Add_Unchecked({Invalidate-TimingStatus})
function Show-Export([bool]$json){
 $dlg=[Microsoft.Win32.SaveFileDialog]::new();$dlg.Filter=if($json){'JSON (*.json)|*.json'}else{'CSV (*.csv)|*.csv'}
 if($dlg.ShowDialog($window)){try{Save-Frames $dlg.FileName $json;$ui.Status.Text='Auswertung exportiert.'}catch{$ui.Status.Text=$_.Exception.Message}}
}
$ui.SaveCsv.Add_Click({Show-Export $false});$ui.SaveJson.Add_Click({Show-Export $true})
$ui.SaveVcd.Add_Click({
 $dlg=[Microsoft.Win32.SaveFileDialog]::new();$dlg.Filter='VCD (*.vcd)|*.vcd';$dlg.DefaultExt='.vcd';$dlg.AddExtension=$true
 if($dlg.ShowDialog($window)){try{$null=Save-RawVcd $dlg.FileName;$ui.Status.Text='Rohsignal als VCD exportiert; Zeit relativ aus eingegebener Abtastrate.'}catch{$ui.Status.Text=$_.Exception.Message}}
})
$ui.ApplyFilter.Add_Click({Apply-ResultFilter});$ui.ResetFilter.Add_Click({Reset-FilterFields;Apply-ResultFilter})
Update-SourceChannels
if($Path){Load-Signal $Path}
if($VcdSelfTest){
 if(!$Path){throw 'VCD-Selbsttest benoetigt Rohsignal.'}
 if($ui.SaveVcd.IsEnabled){throw 'VCD ohne Abtastrate aktiv.'}
 $ui.SampleRate.Text='0.000000000001';if($ui.SaveVcd.IsEnabled -or $ui.SaveVcd.ToolTip -notmatch '64-Bit-Pikosekundenbereich'){throw 'VCD_OVERFLOW_RATE_WRONGLY_ENABLED'}
 $ui.SampleRate.Text='1000000000001';if($ui.SaveVcd.IsEnabled){throw 'VCD_SUPRA_THz_WRONGLY_ENABLED'}
 $ui.SampleRate.Text='1000000000000';if(!$ui.SaveVcd.IsEnabled){throw 'VCD_MAX_RATE_WRONGLY_DISABLED'}
 $ui.SampleRate.Text='8000';if(!$ui.SaveVcd.IsEnabled){throw 'VCD mit Rate nicht aktiv.'}
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-vcd-ui-'+[Guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($dir)
 try{$file=Join-Path $dir 'raw.vcd';$r=Save-RawVcd $file;if(!$r.Ok -or ![IO.File]::Exists($file)){throw 'VCD GUI Export fehlgeschlagen.'};$ui.SampleRate.Text='';if($ui.SaveVcd.IsEnabled){throw 'VCD ohne Rate weiterhin aktiv.'};$ui.SampleRate.Text='8000';Load-Signal $Path;if($ui.SaveVcd.IsEnabled -or $ui.SampleRate.Text){throw 'Alte Abtastrate uebernommen.'};'DS213_VCD_GUI_RAW_EXPORT_AND_SOURCE_SWITCH_OK'}finally{if([IO.File]::Exists($file)){[IO.File]::Delete($file)};[IO.Directory]::Delete($dir,$false)};return
}
if($BafangCanSelfTest){
 if(!$Path){throw 'Bafang-Test benoetigt rekonstruierte CSV-Datei.'}
 $ui.Protocol.SelectedIndex=1;$ui.BafangCan.IsChecked=$true;$ui.Samples.Text='8';Decode-Signal
 if(!$script:report){throw ('Bafang GUI fehlgeschlagen: '+$ui.Status.Text)}
 $app=$script:report.Application
 if($script:events[0].Dlc -gt 8){
  if($app.DecodedCount -ne 0 -or $app.CandidateCount -ne 1 -or $app.CandidateRows[0].HypotheticalTelemetry.VoltageV -ne 53.46 -or $ui.Details.Text -notmatch 'Hoch-DLC-Kandidaten' -or $ui.Details.Text -match 'zuletzt:'){throw 'Hoch-DLC-Kandidat falsch angezeigt.'}
 }elseif($app.DecodedCount -ne 1 -or $app.Rows[0].Telemetry.VoltageV -ne 53.46 -or $ui.Details.Text -notmatch 'Bafang: 1'){throw ('Bafang GUI fehlgeschlagen: '+$ui.Status.Text)}
 $ui.BafangCan.IsChecked=$false
 if($script:report -or $ui.SaveJson.IsEnabled){throw 'Bafang Profilwechsel laesst alte Auswertung exportierbar.'}
 Decode-Signal
 if(!$script:report -or $script:report.Contains('Application')){throw 'Deaktiviertes Profil nicht unveraendert.'}
 'DS213_BAFANG_GUI_OK';return
}
if($CanSelfTest){
 if(!$Path){throw 'CAN-Selbsttest benötigt synthetische CSV-Datei.'}
 $ui.Protocol.SelectedIndex=1;$ui.Samples.Text='8';Decode-Signal
 if($script:events.Count -ne 1 -or !$script:events[0].Valid -or $script:events[0].Identifier -ne 0x123 -or $script:events[0].DataHex -ne '12 34 FF 00'){throw ('Signalstudio CAN fehlgeschlagen: '+$ui.Status.Text)}
 $ui.FilterId.Text='0x123';$ui.FilterData.Text='34 FF';$ui.ApplyFilter.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
 if($ui.Events.Items.Count -ne 1){throw 'CAN ID/Datenfilter fehlt.'}
 $ui.FilterData.Text='34F';Apply-ResultFilter
 if($ui.Events.Items.Count -ne 1 -or $ui.FilterInfo.Text -notmatch 'nicht angewendet'){throw 'Ungueltige Hex-Suche nicht abgewiesen.'}
 $ui.FilterData.Text='34 FF';$ui.FilterId.Text='124';Apply-ResultFilter
 if($ui.Events.Items.Count -ne 0 -or $script:report.Events.Count -ne 1){throw 'CAN Leerfilter verfaelscht den Export.'}
 $ui.FilterId.Text='20000000';Apply-ResultFilter
 if($ui.Events.Items.Count -ne 0 -or $ui.FilterInfo.Text -notmatch 'nicht angewendet'){throw 'ID oberhalb 29 Bit nicht abgewiesen.'}
 $ui.ResetFilter.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
 if($ui.Events.Items.Count -ne 1){throw 'CAN Filterreset fehlt.'}
 'DS213_SIGNALSTUDIO_CAN_UI_OK';return
}
if($SourceSwitchSelfTest){
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-source-'+[Guid]::NewGuid().ToString('N'));$null=New-Item -ItemType Directory -Path $dir
 try {
  $csv=Join-Path $dir 'digital.csv';[IO.File]::WriteAllLines($csv,@('sample_index,c_logic,d_logic')+@(0..63|ForEach-Object {"$_,1,1"}))
  $buf=Join-Path $dir 'mixed.buf';[IO.File]::WriteAllBytes($buf,[byte[]]::new(0x4200))
  $testRate='16'
  . (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
   $nativePath=Join-Path $dir 'analog96.ds213rec'
   $bits=@(1,1,0,0,1,1,0,1,0,0,1,1,1)
   $raw=[byte[]]@(foreach($bit in $bits){for($k=0;$k -lt 16;$k++){if($bit){235}else{150}}})
   $native=ConvertTo-Ds213Recording @{Format='ds213.raw-pair.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=$raw.Count;TimebaseIndex=0;RangeA=4;RangeB=4;CouplingA=1;CouplingB=1;PositionA=100;PositionB=100;A=$raw;B=$raw}
  Export-Ds213Recording $native $nativePath
  Load-Signal $csv
  $ui.Channel.SelectedIndex=1;$ui.Samples.Text='8';$ui.SampleRate.Text='8000';$ui.BaudRate.Text='1000';$ui.AnalogLow.Text='110';$ui.AnalogHigh.Text='140';$ui.Invert.IsChecked=$true;$ui.DataBits.SelectedIndex=0;$ui.Parity.SelectedIndex=1;$ui.Stops.SelectedIndex=1;$ui.BafangCan.IsChecked=$true
  Load-Signal $nativePath
  if($ui.Channel.SelectedIndex -ne 3){throw ('NATIVE_AUTO_A_MISSING index='+$ui.Channel.SelectedIndex)}
  if($ui.Channel.Items[0].IsEnabled -or $ui.Channel.Items[1].IsEnabled -or $ui.Channel.Items[2].IsEnabled -or !$ui.Channel.Items[3].IsEnabled -or !$ui.Channel.Items[4].IsEnabled){throw 'NATIVE_CHANNEL_AVAILABILITY_WRONG'}
  foreach($n in 'Samples','SampleRate','BaudRate','AnalogLow','AnalogHigh'){if($ui[$n].Text){throw ('STALE_SOURCE_SETTING '+$n)}}
  if($ui.Invert.IsChecked -or $ui.SaveJson.IsEnabled -or $ui.DataBits.SelectedIndex -ne 3 -or $ui.Parity.SelectedIndex -ne 0 -or $ui.Stops.SelectedIndex -ne 0 -or $ui.BafangCan.IsChecked){throw 'STALE_SOURCE_RESULT'}
  Decode-Signal;if($script:report -or $ui.SaveJson.IsEnabled){throw 'UNCONFIRMED_DECODE'}
  $ui.Samples.Text=$testRate;$ui.AnalogLow.Text='175';$ui.AnalogHigh.Text='215';Decode-Signal
  if(!$script:report -or $script:report.SampleRateHz -or $script:report.Events.Count -ne 1 -or $script:report.Events[0].DataHex -ne '96' -or !$script:report.Events[0].Valid){throw ('SYNTHETIC_CAPTURE_DECODE_FAILED '+$ui.Status.Text)}
  $ui.Protocol.SelectedIndex=1
  if($ui.Channel.Items[2].IsEnabled -or $ui.Channel.Items[5].IsEnabled -or !$ui.Channel.Items[6].IsEnabled -or $ui.Channel.SelectedIndex -ne 3){throw 'CAN_CHANNEL_AVAILABILITY_WRONG'}
  $mismatchedPath=Join-Path $dir 'mismatched.ds213rec';$mismatched=ConvertTo-Ds213Recording $native;$mismatched.RangeB=5;Export-Ds213Recording $mismatched $mismatchedPath
  Load-Signal $mismatchedPath
  if(!$ui.Channel.Items[3].IsEnabled -or !$ui.Channel.Items[4].IsEnabled -or $ui.Channel.Items[6].IsEnabled){throw 'DIFFERENTIAL_MUST_REQUIRE_EQUAL_NATIVE_SETTINGS'}
  $acPath=Join-Path $dir 'ac.ds213rec';$ac=ConvertTo-Ds213Recording $native;$ac.CouplingA=2;Export-Ds213Recording $ac $acPath
  Load-Signal $acPath
  if($ui.Channel.Items[3].IsEnabled -or !$ui.Channel.Items[4].IsEnabled -or $ui.Channel.Items[6].IsEnabled -or $ui.Channel.SelectedIndex -ne 4){throw 'AC_CHANNEL_MUST_NOT_BE_OFFERED_AS_DC_DECODE'}
  Load-Signal $csv
  if($ui.Channel.SelectedIndex -ne 0 -or $ui.Channel.Items[3].IsEnabled -or $ui.Channel.Items[6].IsEnabled -or !$ui.Channel.Items[1].IsEnabled){throw 'DIGITAL_CHANNEL_AVAILABILITY_WRONG'}
  Load-Signal $buf
  if($ui.Channel.SelectedIndex -ne 0 -or $ui.Channel.Items[3].IsEnabled -or $ui.Channel.Items[6].IsEnabled -or !$ui.Channel.Items[1].IsEnabled){throw 'LEGACY_BUF_MUST_NOT_ENABLE_ANALOG_DECODE'}
  $mixedCsv=Join-Path $dir 'mixed.csv';[IO.File]::WriteAllLines($mixedCsv,@('sample_index,a_adc_count,b_adc_count,c_logic,d_logic')+@(0..63|ForEach-Object {"$_,0,255,1,1"}))
  Load-Signal $mixedCsv
  if($script:signal.Format -ne 'mixed-csv' -or $script:signal.A.Count -ne 64 -or $script:signal.B[0] -ne 255 -or $ui.Channel.Items[3].IsEnabled -or $ui.Channel.Items[6].IsEnabled -or $ui.SourceInfo.Text -notmatch 'A/B Rohcounts'){throw 'MIXED_CSV_GUI_RAW_LANES_OR_CHANNEL_GUARD_WRONG'}
  $ui.Protocol.SelectedIndex=0
  if(!$ui.Channel.Items[2].IsEnabled -or $ui.Channel.Items[5].IsEnabled -or $ui.Channel.Items[6].IsEnabled){throw 'UNVERIFIED_MIXED_CSV_UART_CHANNEL_AVAILABILITY_WRONG'}
  if($Path){
   $before=(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
   Load-Signal $Path
   if($script:signal.Format -ne 'ds213.raw-mixed.v1' -or $ui.Channel.SelectedIndex -ne 0 -or !$ui.Channel.Items[3].IsEnabled){throw 'SAVED_MIXED_CAPTURE_NOT_AVAILABLE'}
   $ui.Channel.SelectedIndex=3;$ui.Samples.Text='15.5';$ui.AnalogLow.Text='175';$ui.AnalogHigh.Text='215';Decode-Signal
   if(!$script:report -or $script:report.SampleRateHz -or $script:report.Events.Count -ne 1 -or $script:report.Events[0].DataHex -ne '96' -or !$script:report.Events[0].Valid -or $before -ne (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash){throw 'SAVED_REAL_CAPTURE_NOT_VERIFIED'}
   'DS213_SOURCE_SWITCH_SAVED_REAL_CAPTURE_OK'
  }
  $bad=Join-Path $dir 'bad.csv';[IO.File]::WriteAllText($bad,'bad')
  try {Load-Signal $bad}catch{}
  if($script:signal -or $ui.Channel.IsEnabled -or $ui.Decode.IsEnabled -or $ui.Estimate.IsEnabled -or $ui.SaveJson.IsEnabled){throw 'FAILED_IMPORT_LEFT_CONTROLS_ENABLED'}
  'DS213_SOURCE_SWITCH_OK';return
 } finally {
  $actual=Get-Item -LiteralPath $dir;$root=Get-Item -LiteralPath ([IO.Path]::GetTempPath())
  if($actual.Parent.FullName -eq $root.FullName -and $actual.Name -match '^ds213-source-[0-9a-f]{32}$'){Remove-Item -LiteralPath $actual.FullName -Recurse -Force}
 }
}
if($SelfTest){
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-signal-'+[Guid]::NewGuid().ToString('N'));$null=New-Item -ItemType Directory -Path $dir
 try{
  $csv=Join-Path $dir 'synthetic.csv';$row=0;$lines=[Collections.Generic.List[string]]::new();$lines.Add('sample_index,c_logic,d_logic')
  $c=@(1,1,0,1,0,1,0,0,1,0,1,1,1);$d=@(1,1,0,0,1,0,1,1,0,1,0,1,1)
  for($i=0;$i -lt $c.Count;$i++){for($k=0;$k -lt 8;$k++){$lines.Add("$row,$($c[$i]),$($d[$i])");$row++}}
  [IO.File]::WriteAllLines($csv,$lines)
  Load-Signal $csv;$ui.Channel.SelectedIndex=2;$ui.Samples.Text='8';Decode-Signal
  if($script:events.Count -ne 2 -or @($script:events|Where-Object {!$_.Valid}).Count -or ($script:events.Channel -join ',') -ne 'C,D'){throw ('Signalstudio UART beide Spuren fehlgeschlagen: '+$ui.Status.Text)}
  if($script:events[0].DataHex -ne 'A5' -or $script:events[1].DataHex -ne '5A'){throw 'Signalstudio UART Werte falsch.'}
  $ui.SampleRate.Text='8000';Decode-Signal
  if($null -eq $script:events[0].TimeSeconds){throw 'Relative Zeit fehlt.'}
  $ui.FilterChannel.SelectedIndex=3;$ui.FilterData.Text='A5';$ui.FilterValidity.SelectedIndex=1
  $ui.ApplyFilter.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
  if($ui.Events.Items.Count -ne 1 -or $ui.Events.Items[0].Channel -ne 'C' -or $ui.FilterInfo.Text -notmatch '1/2'){throw 'UART Anzeigefilter fehlt.'}
  $ui.FilterValidity.SelectedIndex=2;Apply-ResultFilter
  if($ui.Events.Items.Count -ne 0 -or $script:report.Events.Count -ne 2){throw 'Fehlerfilter oder vollstaendiger Export falsch.'}
  $out=Join-Path $dir 'frames.csv';Save-Frames $out $false
  if((Import-Csv $out).Count -ne 2){throw 'CSV Ereignisse fehlen.'}
  $j=Join-Path $dir 'frames.json';Save-Frames $j $true
  $report=Get-Content $j -Raw|ConvertFrom-Json
  if($report.Events.Count -ne 2 -or $report.Format -ne 'ds213.protocol-report.v1' -or $report.Source.Sha256 -ne (Get-FileHash $csv -Algorithm SHA256).Hash -or $report.Parameters.DataBits -ne 8 -or $report.Parameters.Parity -ne 'None' -or $report.Parameters.StopBits -ne 1 -or $report.SampleRateHz -ne 8000 -or $report.IndexUnit -ne 'sample' -or $report.Parameters.Invert){throw 'JSON Auswertung nicht reproduzierbar.'}
  $ui.ResetFilter.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
  if($ui.Events.Items.Count -ne 2){throw 'Filterreset falsch.'}
  'DS213_SIGNALSTUDIO_FILTERS_AND_FULL_EXPORT_OK'
  $ui.Parity.SelectedIndex=1
  if($script:report -or $ui.SaveJson.IsEnabled -or $ui.SaveCsv.IsEnabled -or $ui.Events.Items.Count -ne 0 -or $ui.Status.Text -notmatch 'erneut auswerten'){throw 'Alte Auswertung nach Aenderung von Parametern exportierbar.'}
  $ui.Parity.SelectedIndex=0;Decode-Signal
  if(!$ui.SaveJson.IsEnabled -or $script:report.Parameters.Parity -ne 'None'){throw 'Neue Auswertung fehlt.'}
  $ui.Invert.IsChecked=$true
  if($script:report -or $ui.SaveJson.IsEnabled){throw 'Alte Auswertung nach Invertieren noch exportierbar.'}
  $ui.Invert.IsChecked=$false;Decode-Signal
  'DS213_REPORT_PROVENANCE_AND_STALE_EXPORT_OK'

  $ui.Channel.SelectedIndex=0;$ui.Estimate.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
  if($ui.Status.Text -notmatch 'Mögliche Samples/Bit'){throw 'Bitzeit-Schätzung in GUI fehlt.'}
  . (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
  $raw=[byte[]]@(foreach($bit in $c){for($k=0;$k -lt 8;$k++){if($bit){170}else{80}}})
  $analog=Join-Path $dir 'analog.ds213rec'
  $native=ConvertTo-Ds213Recording @{Format='ds213.raw-pair.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=$raw.Count;TimebaseIndex=0;RangeA=4;RangeB=4;CouplingA=1;CouplingB=1;PositionA=100;PositionB=100;A=$raw;B=$raw}
  Export-Ds213Recording $native $analog
  Load-Signal $analog;$ui.Channel.SelectedIndex=3;$ui.Samples.Text='8';$ui.AnalogLow.Text='110';$ui.AnalogHigh.Text='140';Decode-Signal
  if($script:events.Count -ne 1 -or !$script:events[0].Valid -or $script:events[0].DataHex -ne 'A5'){throw 'Analogdecoder in GUI fehlt.'}
  if($script:report.Parameters.AnalogLow -ne 110 -or $script:report.Parameters.AnalogHigh -ne 140 -or $script:report.NativeSettings.Origin -ne 'demo' -or $script:report.NativeSettings.RangeA -ne 4 -or $script:report.Source.Format -ne 'ds213.raw-pair.v1'){throw 'Analoge Aufnahmemetadaten fehlen.'}
  $ui.AnalogHigh.Text='141'
  if($script:report -or $ui.SaveJson.IsEnabled){throw 'Alter Export nach analoger Schwellenaenderung noch aktiv.'}

  $bad=Join-Path $dir 'bad.csv';[IO.File]::WriteAllText($bad,"sample_index,c_logic,d_logic`r`n0,1,1`r`n2,0,1`r`n")
  $rejected=$false;try{Load-Signal $bad}catch{$rejected=$true}
  if(!$rejected -or $ui.Decode.IsEnabled -or $ui.SaveCsv.IsEnabled){throw 'CSV-Lücke nicht abgewiesen.'}
  'DS213_SIGNALSTUDIO_UI_AND_EXPORT_OK'
 }finally{
   $actual=Get-Item -LiteralPath $dir
   $tempRoot=Get-Item -LiteralPath ([IO.Path]::GetTempPath())
   if($actual.Parent.FullName -eq $tempRoot.FullName -and $actual.Name -match '^ds213-signal-[0-9a-f]{32}$'){Remove-Item -LiteralPath $actual.FullName -Recurse -Force}
 }
 return
}
if($OverviewSelfTest){
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-overview-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($dir)|Out-Null
 $file=Join-Path $dir 'mixed.csv';$bad=Join-Path $dir 'bad.csv';$digital=Join-Path $dir 'digital.csv';$analog=Join-Path $dir 'analog.ds213rec';$analogCsv=Join-Path $dir 'analog.csv'
 try{
  if($ui.ShowOverview.IsEnabled){throw 'Vorschau ohne Quelle freigegeben'}
  $rows=[Collections.Generic.List[string]]::new();$rows.Add('sample_index,a_adc_count,b_adc_count,c_logic,d_logic');for($i=0;$i -lt 4096;$i++){$rows.Add("$i,$($i%256),$(255-$i%256),$($i%2),$([int]($i -eq 271))")};[IO.File]::WriteAllLines($file,$rows)
  Load-Signal $file;if(!$ui.ShowOverview.IsEnabled){throw 'Vorschaubutton fehlt'}
  $hash=(Get-FileHash $file -Algorithm SHA256).Hash
  $v=New-OverviewWindow $script:signal ([pscustomobject]@{Start=260;EndExclusive=280}) $null
  $v.Plot.Measure([Windows.Size]::new(900,400));$v.Plot.Arrange([Windows.Rect]::new(0,0,900,400));$v.Plot.UpdateLayout();Draw-Overview $v
  if(($v.Lanes.Channel -join ',') -cne 'A,B,C,D' -or $v.LastShown -ne 4095 -or $v.Status.Text -notmatch 'Min/Max' -or @($v.Plot.Children|Where-Object {$_ -is [Windows.Shapes.Path]}).Count -ne 4){throw 'Vollbereich/Spurkurven fehlen'}
  $v.EventZoom.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
  if($v.FirstShown -ne 260 -or $v.LastShown -ne 279 -or $v.Lanes[3].Buckets[11].First -ne 1 -or $v.Status.Text -notmatch 'Einzelwerte'){throw 'Ereigniszoom fehlgeschlagen: '+$v.Status.Text}
  $v.First.Text='-1';$v.Window.FindName('Apply').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent));if($v.FirstShown -ne 260 -or $v.Status.Text -notmatch 'gueltige Sample'){throw 'Falscher Bereich ueberschreibt Grafik'}
  $v.Window.FindName('Full').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent));if($v.FirstShown -ne 0 -or $v.LastShown -ne 4095){throw 'Vollbereich-Reset fehlt'}
  if((Get-FileHash $file -Algorithm SHA256).Hash -ne $hash -or $script:report){throw 'Vorschau aenderte Quelle oder Decoderstatus'}
  [IO.File]::WriteAllLines($digital,@('sample_index,c_logic,d_logic','0,0,1','1,1,0'));Load-Signal $digital;$v2=New-OverviewWindow $script:signal $null $null;$v2.Plot.Measure([Windows.Size]::new(900,400));$v2.Plot.Arrange([Windows.Rect]::new(0,0,900,400));$v2.Plot.UpdateLayout();Draw-Overview $v2;if(($v2.Lanes.Channel -join ',') -cne 'C,D' -or $v2.EventZoom.IsEnabled){throw 'Digital-only oder leerer Event-Selektor falsch'}
  $rec=ConvertTo-Ds213Recording @{Format='ds213.raw-pair.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=16;TimebaseIndex=0;RangeA=4;RangeB=4;CouplingA=2;CouplingB=2;PositionA=100;PositionB=100;A=@(0..15);B=@(15..0)}
  Export-Ds213Recording $rec $analog;Load-Signal $analog;$v3=New-OverviewWindow $script:signal $null $null;$v3.Plot.Measure([Windows.Size]::new(900,400));$v3.Plot.Arrange([Windows.Rect]::new(0,0,900,400));$v3.Plot.UpdateLayout();Draw-Overview $v3;if(($v3.Lanes.Channel -join ',') -cne 'A,B' -or !$ui.ShowOverview.IsEnabled -or $ui.Decode.IsEnabled){throw 'AC-Rohdaten sollten nur angezeigt werden'}
  Export-Ds213RecordingCsv $rec $analogCsv;Load-Signal $analogCsv
  if($script:signal.Format -ne 'analog-csv' -or !$ui.ShowOverview.IsEnabled -or $ui.Decode.IsEnabled -or $ui.Estimate.IsEnabled -or $ui.Channel.IsEnabled -or $ui.SourceInfo.Text -notmatch 'A/B Rohcounts' -or $ui.Status.Text -notmatch 'native .ds213rec'){throw 'Analog-CSV Quellenvertrag falsch'}
  $v4=New-OverviewWindow $script:signal $null $null;$v4.Plot.Measure([Windows.Size]::new(900,400));$v4.Plot.Arrange([Windows.Rect]::new(0,0,900,400));$v4.Plot.UpdateLayout();Draw-Overview $v4
  if(($v4.Lanes.Channel -join ',') -cne 'A,B' -or $v4.Lanes[1].Buckets[0].First -ne 15 -or $v4.Lanes[0].Buckets[15].First -ne 15 -or @($v4.Plot.Children|Where-Object {$_ -is [Windows.Shapes.Path]}).Count -ne 2){throw 'Analog-CSV Rohsignal falsch'}
  $ui.Protocol.SelectedIndex=1;if($ui.Channel.IsEnabled -or $ui.Decode.IsEnabled){throw 'Analog-CSV CAN-Kanaele falsch freigegeben'}
  Load-Signal $digital;if(!$ui.Decode.IsEnabled -or !$ui.Channel.IsEnabled){throw 'Digitalquelle nach Analog-CSV nicht wieder verfuegbar'}
  'DS213_ANALOG_CSV_GUI_ROUNDTRIP_OK'
  [IO.File]::WriteAllLines($bad,@('sample_index,c_logic,d_logic','2,1,0'));try{Load-Signal $bad}catch{};if($ui.ShowOverview.IsEnabled -or $script:signal){throw 'Veraltete Vorschau nach fehlerhaftem Import'}
  'DS213_SIGNAL_OVERVIEW_GUI_OK';return
 }finally{foreach($p in $file,$bad,$digital,$analog,$analogCsv){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}};[IO.Directory]::Delete($dir)}
}
if($TimingStatusSelfTest){. (Join-Path $PSScriptRoot 'tests/TimingStatus.Tests.ps1');return}
$null=$window.ShowDialog()
