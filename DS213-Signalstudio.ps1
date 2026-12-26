[CmdletBinding()]
param([string]$Path,[switch]$SelfTest,[switch]$CanSelfTest,[switch]$BafangCanSelfTest,[switch]$SourceSwitchSelfTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Protocol.ps1')
[xml]$x=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'DS213-Signalstudio.xaml') -Raw
$window=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($x))
$ui=@{};foreach($n in 'OpenCapture','Decode','Estimate','SaveCsv','SaveJson','SourceInfo','Protocol','Channel','Samples','Invert','UartOptions','DataBits','Parity','Stops','SampleRate','BaudRate','AnalogOptions','AnalogLow','AnalogHigh','Hint','Summary','Details','Events','Status','FilterPanel','FilterChannel','FilterValidity','FilterId','FilterData','ApplyFilter','ResetFilter','FilterInfo','BafangCan'){$ui[$n]=$window.FindName($n);if(!$ui[$n]){throw "UI fehlt: $n"}}
$script:signal=$null;$script:events=@();$script:report=$null
function Clear-Result {
 $script:events=@();$script:report=$null;$ui.Events.ItemsSource=$null;$ui.SaveCsv.IsEnabled=$false;$ui.SaveJson.IsEnabled=$false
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
function Load-Signal([string]$file){
 Clear-Result;Reset-FilterFields;$script:signal=$null;$ui.Decode.IsEnabled=$false;$ui.Estimate.IsEnabled=$false;$ui.SourceInfo.Text='Noch kein Signal geladen.'
 # Capture-specific assumptions are not inherited from a previous file.
 Update-SourceChannels
 foreach($name in 'Samples','SampleRate','BaudRate','AnalogLow','AnalogHigh'){$ui[$name].Text=''}
 $ui.Invert.IsChecked=$false;$ui.DataBits.SelectedIndex=3;$ui.Parity.SelectedIndex=0;$ui.Stops.SelectedIndex=0;$ui.BafangCan.IsChecked=$false
 $script:signal=Import-Ds213SignalWindow $file
 Update-SourceChannels
 $ui.SourceInfo.Text=("{0} â€¢ {1} Samples â€¢ {2}" -f [IO.Path]::GetFileName($file),$script:signal.Count,$(if($script:signal.Format -ceq "ds213.raw-pair.v1"){"A/B Rohdaten"}elseif($script:signal.Format -ceq "ds213.raw-mixed.v1"){"A/B/C/D gemeinsam"}elseif($script:signal.Format -ceq "echo-csv-v1"){"ECHO CSV: C/D, A/B Rohcounts; Zeitbasis nur Beschriftung"}elseif($script:signal.Format -ceq "echo-buf-v1"){"ECHO BUF: C/D, A/B Rohcounts; Zeitbasis nicht verifiziert"}elseif($script:signal.Format -ceq "mixed-csv"){"CSV: C/D, A/B Rohcounts; keine verifizierten Einstellungen"}else{"C/D CSV"}))
 $ui.Decode.IsEnabled=$ui.Channel.IsEnabled;$ui.Estimate.IsEnabled=$ui.Channel.IsEnabled
 $ui.Status.Text='Neue Aufnahme: Bitzeit und ggf. ADC-Schwellen ausdruecklich einstellen.'
}
function Number([string]$s,[string]$name){
 if([string]::IsNullOrWhiteSpace($s)){return 0.0}
 $n=0.0
 if(![double]::TryParse($s.Trim().Replace(',','.'),[Globalization.NumberStyles]::AllowDecimalPoint,[Globalization.CultureInfo]::InvariantCulture,[ref]$n) -or ![double]::IsFinite($n) -or $n -le 0){throw "$name muss positiv sein."}
 return $n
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
  $ui.Summary.Text="{0} Ereignisse â€¢ {1} vollstÃ¤ndig gÃ¼ltig â€¢ {2} Fehler/unvollstÃ¤ndig" -f $script:events.Count,$valid,$bad
  $ui.Details.Text=("{0:F3} Samples/Bit. {1}" -f $spb,$(if($sampleRate -gt 0){'Zeiten relativ aus der eingegebenen Abtastrate.'}else{'Keine bestÃ¤tigte Abtastrate: Zeitspalten leer.'}))
  $ui.Status.Text=if(!$script:events.Count){'Kein vollstÃ¤ndig erkennbarer Start â€“ Pegel, Bitrate und erfasste Fenster prÃ¼fen.'}elseif($protocol -eq 'Can'){'CAN: CRC, ACK und Format getrennt geprÃ¼ft. CAN FD wird nicht als klassisches CAN ausgegeben.'}else{'UART: Daten werden nur fÃ¼r vollstÃ¤ndig gÃ¼ltige Zeichen angezeigt.'}
  $summary=if($protocol -eq 'Can'){@(Get-Ds213CanSummary $script:events)}else{@(Get-Ds213UartBursts $script:events)}
  if($protocol -eq 'Can'){
      $ui.Details.Text+=' â€¢ '+$summary.Count+' beobachtete IDs/Rahmenarten.'
  }else{
      $ui.Details.Text+=' â€¢ '+$summary.Count+' beobachtete Zeichenfolgen (3,5 Bit Leerlauf; keine bestÃ¤tigten Anwendungsrahmen).'
  }
  $script:report=New-Ds213ProtocolReport -Window $script:signal -Protocol $protocol -Channel $channel -SamplesPerBit $spb -SampleRateHz $sampleRate -Baud $baud -Invert ([bool]$ui.Invert.IsChecked) -DataBits ($ui.DataBits.SelectedIndex+5) -Parity (@('None','Even','Odd')[$ui.Parity.SelectedIndex]) -StopBits ($ui.Stops.SelectedIndex+1) -AnalogLow $lo -AnalogHigh $hi -Events $script:events -Summary @($summary)
  if($protocol -eq 'Can' -and [bool]$ui.BafangCan.IsChecked){
    $app=Get-Ds213BafangCanTelemetry $script:events; $script:report.Application=$app
    $ui.Details.Text+=' | Bafang: '+$app.DecodedCount+' interpretierte Telemetrieframes (experimentell). JSON enthaelt alle Zuordnungen.'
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
$ui.Decode.Add_Click({Decode-Signal})
$ui.Estimate.Add_Click({
 try{
  if(!$script:signal){return}
  $protocol=if($ui.Protocol.SelectedIndex -eq 1){'Can'}else{'Uart'}
  $channel=@('C','D','Both','A','B','AnalogBoth','A-B')[$ui.Channel.SelectedIndex]
  if($channel -in 'Both','AnalogBoth'){throw 'FÃ¼r die BitzeitschÃ¤tzung eine einzelne Spur auswÃ¤hlen.'}
  $lo=$null;$hi=$null
  if($ui.Channel.SelectedIndex -ge 3){$l=0;$h=0;if(![int]::TryParse($ui.AnalogLow.Text,[ref]$l) -or ![int]::TryParse($ui.AnalogHigh.Text,[ref]$h)){throw 'Bitte zwei ganze ADC-Schwellen eingeben.'};$lo=$l;$hi=$h}
  $candidates=@(Find-Ds213SignalTiming -Window $script:signal -Channel $channel -Protocol $protocol -AnalogLow $lo -AnalogHigh $hi)
  $ui.Status.Text=if(!$candidates.Count){'Zu wenige regelmÃ¤ÃŸige Flanken fÃ¼r eine Bitzeit-Hypothese.'}else{ 'MÃ¶gliche Samples/Bit (keine automatische Wahl): '+(($candidates|ForEach-Object {'{0:F1} ({1}/{2} FlankenabstÃ¤nde)' -f $_.SamplesPerBit,$_.MatchingIntervals,$_.ObservedIntervals}) -join ' â€¢ ')}
 }catch{$ui.Status.Text=$_.Exception.Message}
})

$ui.Protocol.Add_SelectionChanged({$can=$ui.Protocol.SelectedIndex -eq 1;$ui.UartOptions.Visibility=if($can){'Collapsed'}else{'Visible'};$ui.BafangCan.Visibility=if($can){'Visible'}else{'Collapsed'};Update-SourceChannels;Reset-FilterFields;Clear-Result})
$ui.Channel.Add_SelectionChanged({$ui.AnalogOptions.Visibility=if($ui.Channel.SelectedIndex -ge 3){'Visible'}else{'Collapsed'};Clear-Result})
function Invalidate-Settings {
 if($script:report){
  Clear-Result
  $ui.Status.Text='Einstellungen geaendert. Bitte erneut auswerten, bevor exportiert wird.'
 }
}
foreach($name in 'Samples','SampleRate','BaudRate','AnalogLow','AnalogHigh'){$ui[$name].Add_TextChanged({Invalidate-Settings})}
foreach($name in 'DataBits','Parity','Stops'){$ui[$name].Add_SelectionChanged({Invalidate-Settings})}
$ui.BafangCan.Add_Checked({Invalidate-Settings});$ui.BafangCan.Add_Unchecked({Invalidate-Settings});
$ui.Invert.Add_Checked({Invalidate-Settings});$ui.Invert.Add_Unchecked({Invalidate-Settings})
function Show-Export([bool]$json){
 $dlg=[Microsoft.Win32.SaveFileDialog]::new();$dlg.Filter=if($json){'JSON (*.json)|*.json'}else{'CSV (*.csv)|*.csv'}
 if($dlg.ShowDialog($window)){try{Save-Frames $dlg.FileName $json;$ui.Status.Text='Auswertung exportiert.'}catch{$ui.Status.Text=$_.Exception.Message}}
}
$ui.SaveCsv.Add_Click({Show-Export $false});$ui.SaveJson.Add_Click({Show-Export $true})
$ui.ApplyFilter.Add_Click({Apply-ResultFilter});$ui.ResetFilter.Add_Click({Reset-FilterFields;Apply-ResultFilter})
Update-SourceChannels
if($Path){Load-Signal $Path}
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
 if(!$Path){throw 'CAN-Selbsttest benÃ¶tigt synthetische CSV-Datei.'}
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
  if($ui.Status.Text -notmatch 'MÃ¶gliche Samples/Bit'){throw 'Bitzeit-SchÃ¤tzung in GUI fehlt.'}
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
  if(!$rejected -or $ui.Decode.IsEnabled -or $ui.SaveCsv.IsEnabled){throw 'CSV-LÃ¼cke nicht abgewiesen.'}
  'DS213_SIGNALSTUDIO_UI_AND_EXPORT_OK'
 }finally{
   $actual=Get-Item -LiteralPath $dir
   $tempRoot=Get-Item -LiteralPath ([IO.Path]::GetTempPath())
   if($actual.Parent.FullName -eq $tempRoot.FullName -and $actual.Name -match '^ds213-signal-[0-9a-f]{32}$'){Remove-Item -LiteralPath $actual.FullName -Recurse -Force}
 }
 return
}
$null=$window.ShowDialog()
