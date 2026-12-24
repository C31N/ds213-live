[CmdletBinding()]
param([string]$Path,[switch]$SelfTest,[switch]$CanSelfTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
. (Join-Path $PSScriptRoot 'DS213-Protocol.ps1')
[xml]$x=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'DS213-Signalstudio.xaml') -Raw
$window=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($x))
$ui=@{};foreach($n in 'OpenCapture','Decode','SaveCsv','SaveJson','SourceInfo','Protocol','Channel','Samples','Invert','UartOptions','DataBits','Parity','Stops','SampleRate','BaudRate','Hint','Summary','Details','Events','Status'){$ui[$n]=$window.FindName($n);if(!$ui[$n]){throw "UI fehlt: $n"}}
$script:signal=$null;$script:events=@();$script:report=$null
function Clear-Result {
 $script:events=@();$script:report=$null;$ui.Events.ItemsSource=$null;$ui.SaveCsv.IsEnabled=$false;$ui.SaveJson.IsEnabled=$false
 $ui.Summary.Text='Keine Dekodierung.';$ui.Details.Text='';$ui.Status.Text=''
}
function Load-Signal([string]$file){
 Clear-Result;$script:signal=$null;$ui.Decode.IsEnabled=$false;$ui.SourceInfo.Text='Noch kein Signal geladen.'
 $script:signal=Import-Ds213SignalWindow $file
 $ui.SourceInfo.Text=("{0} • {1} Samples • C/D gemeinsam" -f [IO.Path]::GetFileName($file),$script:signal.Count)
 $ui.Decode.IsEnabled=$true
}
function Number([string]$s,[string]$name){
 if([string]::IsNullOrWhiteSpace($s)){return 0.0}
 $n=0.0
 if(![double]::TryParse($s.Trim().Replace(',','.'),[Globalization.NumberStyles]::AllowDecimalPoint,[Globalization.CultureInfo]::InvariantCulture,[ref]$n) -or ![double]::IsFinite($n) -or $n -le 0){throw "$name muss positiv sein."}
 return $n
}
function Decode-Signal {
 Clear-Result
 if(!$script:signal){return}
 try{
  $protocol=if($ui.Protocol.SelectedIndex -eq 1){'Can'}else{'Uart'}
  $channel=@('C','D','Both')[$ui.Channel.SelectedIndex]
  $sampleRate=Number $ui.SampleRate.Text 'Abtastrate';$baud=Number $ui.BaudRate.Text 'Baudrate';$spb=Get-Ds213BitSamples -SamplesPerBit (Number $ui.Samples.Text 'Samples/Bit') -SampleRateHz $sampleRate -Baud $baud
  $script:events=@(Read-Ds213SignalWindow -Window $script:signal -Protocol $protocol -Channel $channel -SamplesPerBit $spb -SampleRateHz $sampleRate -DataBits ($ui.DataBits.SelectedIndex+5) -Parity (@('None','Even','Odd')[$ui.Parity.SelectedIndex]) -StopBits ($ui.Stops.SelectedIndex+1) -Invert:([bool]$ui.Invert.IsChecked))
  $valid=@($script:events|Where-Object Valid).Count;$bad=$script:events.Count-$valid
  $ui.Events.ItemsSource=$script:events
  $ui.Summary.Text="{0} Ereignisse • {1} vollständig gültig • {2} Fehler/unvollständig" -f $script:events.Count,$valid,$bad
  $ui.Details.Text=("{0:F3} Samples/Bit. {1}" -f $spb,$(if($sampleRate -gt 0){'Zeiten relativ aus der eingegebenen Abtastrate.'}else{'Keine bestätigte Abtastrate: Zeitspalten leer.'}))
  $ui.Status.Text=if(!$script:events.Count){'Kein vollständig erkennbarer Start – Pegel, Bitrate und erfasste Fenster prüfen.'}elseif($protocol -eq 'Can'){'CAN: CRC, ACK und Format getrennt geprüft. CAN FD wird nicht als klassisches CAN ausgegeben.'}else{'UART: Daten werden nur für vollständig gültige Zeichen angezeigt.'}
  $summary=if($protocol -eq 'Can'){@(Get-Ds213CanSummary $script:events)}else{@(Get-Ds213UartBursts $script:events)}
  if($protocol -eq 'Can'){
      $ui.Details.Text+=' • '+$summary.Count+' beobachtete IDs/Rahmenarten.'
  }else{
      $ui.Details.Text+=' • '+$summary.Count+' beobachtete Zeichenfolgen (3,5 Bit Leerlauf; keine bestätigten Anwendungsrahmen).'
  }
  $script:report=[ordered]@{Protocol=$protocol;Channel=$channel;Count=$script:signal.Count;SamplesPerBit=$spb;SampleRateHz=if($sampleRate -gt 0){$sampleRate}else{$null};Events=$script:events;Summary=@($summary)}
  $ui.SaveCsv.IsEnabled=($script:events.Count -gt 0);$ui.SaveJson.IsEnabled=$true
 }catch{$ui.Status.Text=$_.Exception.Message}
}
function Save-Frames([string]$file,[bool]$json){
 if(!$script:report){throw 'Keine Auswertung.'}
 if(Test-Path -LiteralPath $file){throw 'Zieldatei existiert bereits.'}
 if($json){
  $stream=[IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
  try{$writer=[IO.StreamWriter]::new($stream,[Text.UTF8Encoding]::new($false));try{$writer.Write(($script:report|ConvertTo-Json -Depth 6))}finally{$writer.Dispose()}}finally{$stream.Dispose()}
 }else{
  if(!$script:events.Count){throw 'Keine Frames.'}
  $script:events|Export-Csv -LiteralPath $file -Encoding utf8 -NoTypeInformation -NoClobber
 }
}
$ui.OpenCapture.Add_Click({$dlg=[Microsoft.Win32.OpenFileDialog]::new();$dlg.Filter='Digitalaufnahme (*.ds213rec;*.csv)|*.ds213rec;*.csv';if($dlg.ShowDialog($window)){try{Load-Signal $dlg.FileName}catch{$ui.Status.Text=$_.Exception.Message}}})
$ui.Decode.Add_Click({Decode-Signal})
$ui.Protocol.Add_SelectionChanged({$can=$ui.Protocol.SelectedIndex -eq 1;$ui.UartOptions.Visibility=if($can){'Collapsed'}else{'Visible'};if($can -and $ui.Channel.SelectedIndex -eq 2){$ui.Channel.SelectedIndex=0};Clear-Result})
function Show-Export([bool]$json){
 $dlg=[Microsoft.Win32.SaveFileDialog]::new();$dlg.Filter=if($json){'JSON (*.json)|*.json'}else{'CSV (*.csv)|*.csv'}
 if($dlg.ShowDialog($window)){try{Save-Frames $dlg.FileName $json;$ui.Status.Text='Auswertung exportiert.'}catch{$ui.Status.Text=$_.Exception.Message}}
}
$ui.SaveCsv.Add_Click({Show-Export $false});$ui.SaveJson.Add_Click({Show-Export $true})
if($Path){Load-Signal $Path}
if($CanSelfTest){
 if(!$Path){throw 'CAN-Selbsttest benötigt synthetische CSV-Datei.'}
 $ui.Protocol.SelectedIndex=1;$ui.Samples.Text='8';Decode-Signal
 if($script:events.Count -ne 1 -or !$script:events[0].Valid -or $script:events[0].Identifier -ne 0x123 -or $script:events[0].DataHex -ne '12 34 FF 00'){throw ('Signalstudio CAN fehlgeschlagen: '+$ui.Status.Text)}
 'DS213_SIGNALSTUDIO_CAN_UI_OK';return
}
if($SelfTest){
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-signal-'+[Guid]::NewGuid().ToString('N'));$null=New-Item -ItemType Directory -Path $dir
 try{
  $csv=Join-Path $dir 'synthetic.csv';$row=0;$lines=[Collections.Generic.List[string]]::new();$lines.Add('sample_index,c_logic,d_logic')
  $c=@(1,1,0,1,0,1,0,0,1,0,1,1,1);$d=@(1,1,0,0,1,0,1,1,0,1,0,1,1)
  for($i=0;$i -lt $c.Count;$i++){for($k=0;$k -lt 8;$k++){$lines.Add("$row,$($c[$i]),$($d[$i])");$row++}}
  [IO.File]::WriteAllLines($csv,$lines)
  Load-Signal $csv;$ui.Channel.SelectedIndex=2;Decode-Signal
  if($script:events.Count -ne 2 -or @($script:events|Where-Object {!$_.Valid}).Count -or ($script:events.Channel -join ',') -ne 'C,D'){throw ('Signalstudio UART beide Spuren fehlgeschlagen: '+$ui.Status.Text)}
  if($script:events[0].DataHex -ne 'A5' -or $script:events[1].DataHex -ne '5A'){throw 'Signalstudio UART Werte falsch.'}
  $ui.SampleRate.Text='8000';Decode-Signal
  if($null -eq $script:events[0].TimeSeconds){throw 'Relative Zeit fehlt.'}
  $out=Join-Path $dir 'frames.csv';Save-Frames $out $false
  if((Import-Csv $out).Count -ne 2){throw 'CSV Ereignisse fehlen.'}
  $j=Join-Path $dir 'frames.json';Save-Frames $j $true
  if((Get-Content $j -Raw|ConvertFrom-Json).Events.Count -ne 2){throw 'JSON Ereignisse fehlen.'}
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
$null=$window.ShowDialog()
