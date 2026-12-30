# Passive decoding of one observed window. No communication with bus or device.
. (Join-Path $PSScriptRoot 'DS213-BafangCan.ps1')
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
if(-not ('Ds213.Protocol.Decoder' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'Ds213ProtocolDecoder.cs') -ErrorAction Stop}
function Get-Ds213BitSamples {
 param([double]$SamplesPerBit=0,[double]$SampleRateHz=0,[double]$Baud=0)
 if(![double]::IsFinite($SampleRateHz) -or $SampleRateHz -lt 0 -or ![double]::IsFinite($Baud) -or $Baud -lt 0){throw 'Abtastrate/Baudrate ungültig.'}
 if(![double]::IsFinite($SamplesPerBit) -or $SamplesPerBit -lt 0){throw 'Samples/Bit ungueltig.'}
 if($Baud -gt 0){
  if($SampleRateHz -le 0 -or $SamplesPerBit -ne 0){throw 'Baudrate erfordert eine verifizierte Abtastrate; alternativ Samples/Bit eingeben.'}
  $ratio=$SampleRateHz/$Baud
  if(![double]::IsFinite($ratio) -or $ratio -le 0){throw 'Berechnete Samples/Bit ungueltig.'}
  return $ratio
 }
 if(![double]::IsFinite($SamplesPerBit) -or $SamplesPerBit -le 0){throw 'Bitte Samples/Bit angeben.'}
 return $SamplesPerBit
}
function Read-Ds213Uart {
 param([byte[]]$Bits,[double]$SamplesPerBit,[ValidateRange(5,9)][int]$DataBits=8,[ValidateSet('None','Even','Odd')][string]$Parity='None',[ValidateRange(1,2)][int]$StopBits=1,[switch]$Invert,[ValidateSet('C','D','A','B','A-B')][string]$Channel='C',[double]$SampleRateHz=0)
 [Ds213.Protocol.Decoder]::Uart($Bits,$SamplesPerBit,$DataBits,$Parity,$StopBits,[bool]$Invert,$Channel,$SampleRateHz)
}
function Read-Ds213Can {
 param([byte[]]$Bits,[double]$SamplesPerBit,[switch]$Invert,[ValidateSet('C','D','A','B','A-B')][string]$Channel='C',[double]$SampleRateHz=0)
 [Ds213.Protocol.Decoder]::Can($Bits,$SamplesPerBit,[bool]$Invert,$Channel,$SampleRateHz)
}
# DS213-ECHO SaveBuf: 4096 interleaved A/B/C/D bytes, 512-byte trailer.
# No magic/version/checksum exists in this legacy file. Treat it as a
# structurally compatible capture, never as authenticated hardware metadata.
function Import-Ds213EchoBuf {
 param([Parameter(Mandatory)][IO.Stream]$Stream)
 if($Stream.Length -ne 0x4200){throw 'ECHO BUF: Dateigroesse muss exakt 16896 Byte sein.'}
 $Stream.Position=0
 [byte[]]$raw=[byte[]]::new(0x4200);$offset=0
 while($offset -lt $raw.Length){
  $read=$Stream.Read($raw,$offset,$raw.Length-$offset)
  if($read -le 0){throw 'ECHO BUF: Unvollstaendige Aufnahme.'}
  $offset+=$read
 }
 $a=[byte[]]::new(4096);$b=[byte[]]::new(4096);$c=[byte[]]::new(4096);$d=[byte[]]::new(4096)
 for($i=0;$i -lt 4096;$i++){
  $j=$i*4
  if($raw[$j+2] -gt 1 -or $raw[$j+3] -gt 1){throw 'ECHO BUF: Digitale Spur muss 0 oder 1 enthalten.'}
  $a[$i]=$raw[$j];$b[$i]=$raw[$j+1];$c[$i]=$raw[$j+2];$d[$i]=$raw[$j+3]
 }
 # Firmware stores five menu pairs and four position words (28 bytes).
 # The remaining trailer bytes are zeroed by SaveBuf; retain the raw
 # settings without guessing coupling, voltage scale or sample rate.
 for($i=0x401c;$i -lt $raw.Length;$i++){
  if($raw[$i] -ne 0){throw 'ECHO BUF: Unerwartete Daten in der Firmware-Nullauffuellung.'}
 }
 $trailer=[Convert]::ToHexString([byte[]]$raw[0x4000..0x401b]).ToLowerInvariant()
 [pscustomobject]@{Format='echo-buf-v1';Count=4096;A=$a;B=$b;C=$c;D=$d;FirmwareBufSettingsHex=$trailer}
}

function Import-Ds213SignalWindow {
 param([Parameter(Mandatory)][string]$Path)
 $file=Get-Item -LiteralPath $Path -ErrorAction Stop
 if($file.PSIsContainer){throw 'Aufnahmedatei erwartet.'}
 # Hold a read-only sharing lock across hashing and parsing: no concurrent writer can change the bytes.
 $lock=[IO.File]::Open($file.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
 try {
   if($lock.Length -gt 64MB){throw 'Aufnahme ist groesser als 64 MiB.'}
   $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($lock)).ToLowerInvariant()
   if($file.Extension -ieq '.csv'){
      $data=[Ds213.Protocol.Decoder]::ImportCsv($file.FullName)
      if($null -ne $data.FirmwareCsvHeader){
       $rec=[pscustomobject]@{Format='echo-csv-v1';Count=$data.Count;A=$data.A;B=$data.B;C=$data.C;D=$data.D;FirmwareCsvHeader=$data.FirmwareCsvHeader}
      }elseif($null -ne $data.A -and $null -ne $data.B -and $null -eq $data.C -and $null -eq $data.D){
       $rec=[pscustomobject]@{Format='analog-csv';Count=$data.Count;A=$data.A;B=$data.B}
      }elseif($null -ne $data.A -and $null -ne $data.B){
       $rec=[pscustomobject]@{Format='mixed-csv';Count=$data.Count;A=$data.A;B=$data.B;C=$data.C;D=$data.D}
      }else{$rec=[pscustomobject]@{Format='digital-csv';Count=$data.Count;C=$data.C;D=$data.D}}
   }elseif($file.Extension -ieq '.buf'){
      $rec=Import-Ds213EchoBuf -Stream $lock
   }else{
      . (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
      $rec=Import-Ds213Recording $file.FullName
   }
   $source=[ordered]@{FileName=$file.Name;Sha256=$hash;Bytes=$lock.Length;Format=$rec.Format}
   if($rec.Format -ceq 'echo-csv-v1'){$source.FirmwareCsvHeader=$rec.FirmwareCsvHeader}
   if($rec.Format -ceq 'echo-buf-v1'){$source.FirmwareBufSettingsHex=$rec.FirmwareBufSettingsHex;$source.FirmwareFormatVerified=$false}
   $rec|Add-Member -NotePropertyName Source -NotePropertyValue ([pscustomobject]$source)
   return $rec
 }finally{$lock.Dispose()}
}
# Export all observed lanes independently of decoded/filtered frames. Explicit rate only.
function Export-Ds213SignalVcd {
 param($Window,[Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][double]$SampleRateHz)
 if(!$Window -or !$Window.Source -or !$Window.Source.Sha256){throw 'Aufnahmeherkunft fehlt.'}
 $last=[Ds213.Protocol.Decoder]::ExportVcd((Resolve-Ds213FileSystemPath $Path),[byte[]]$Window.A,[byte[]]$Window.B,[byte[]]$Window.C,[byte[]]$Window.D,[int]$Window.Count,$SampleRateHz,[string]$Window.Source.Sha256)
 [pscustomobject]@{Ok=$true;Format='VCD';SampleCount=$Window.Count;SampleRateHz=$SampleRateHz;Timing='relative; supplied rate; 1 ps';LastTick=$last;SourceSha256=$Window.Source.Sha256}
}
# Save every input necessary for reproducible decoding. Source receipt time is not signal time.
function New-Ds213ProtocolReport {
 param($Window,[ValidateSet('Uart','Can')][string]$Protocol,[string]$Channel,
 [double]$SamplesPerBit,[double]$SampleRateHz=0,[double]$Baud=0,[bool]$Invert=$false,
 [int]$DataBits=8,[string]$Parity='None',[int]$StopBits=1,[double]$GapBits=3.5,
 [Nullable[int]]$AnalogLow,[Nullable[int]]$AnalogHigh,[object[]]$Events,[object[]]$Summary)
 if(!$Window.Source){throw 'Aufnahmeherkunft fehlt.'}
 $native=$null
 if($Window.Format -cin 'ds213.raw-pair.v1','ds213.raw-mixed.v1'){
  $native=[ordered]@{}
  foreach($name in 'Origin','ReceivedUtc','Publication','TimebaseIndex','RangeA','RangeB','CouplingA','CouplingB','PositionA','PositionB'){$native[$name]=$Window.$name}
 }
 $parameters=[ordered]@{
  Invert=$Invert;BitTimingInput=if($Baud -gt 0){'supplied-baud-and-sample-rate'}else{'supplied-samples-per-bit'}
  BaudEntered=if($Baud -gt 0){$Baud}else{$null}
  DataBits=if($Protocol -eq 'Uart'){$DataBits}else{$null}
  Parity=if($Protocol -eq 'Uart'){$Parity}else{$null}
  StopBits=if($Protocol -eq 'Uart'){$StopBits}else{$null}
  GapBits=if($Protocol -eq 'Uart'){$GapBits}else{$null}
  AnalogLow=if($Channel -in 'A','B','AnalogBoth','A-B'){$AnalogLow}else{$null}
  AnalogHigh=if($Channel -in 'A','B','AnalogBoth','A-B'){$AnalogHigh}else{$null}
 }
 [ordered]@{Format='ds213.protocol-report.v1';Protocol=$Protocol;Channel=$Channel;Count=$Window.Count
  IndexUnit='sample';SamplesPerBit=$SamplesPerBit;SampleRateHz=if($SampleRateHz -gt 0){$SampleRateHz}else{$null}
  Timing=if($SampleRateHz -gt 0){'relative; supplied rate'}else{'sample indices only'}
  Source=$Window.Source;NativeSettings=$native;Parameters=$parameters;Events=@($Events);Summary=@($Summary)}
}
function Convert-Ds213AnalogLogic {
 param($Window,[ValidateSet('A','B','A-B')][string]$Channel,[Nullable[int]]$Low,[Nullable[int]]$High)
 if($null -eq $Low -or $null -eq $High -or $High-$Low -lt 4){throw 'Zwei ausdrückliche ADC-Schwellen mit mindestens vier Counts Abstand nötig.'}
 if($Window.Format -cnotin 'ds213.raw-pair.v1','ds213.raw-mixed.v1'){throw 'Analogdecoder benötigt eine native Aufnahme mit Geräteeinstellungen.'}
 $differential=$Channel -eq 'A-B';$keys=if($differential){@('A','B')}else{@($Channel)}
 foreach($k in $keys){if($Window.('Coupling'+$k) -notin 1,3 -or $Window.$k.Count -ne $Window.Count){throw 'DC-Aufnahme mit vollständigen Analogspuren erforderlich.'}}
 if($differential){
    if($Window.RangeA -ne $Window.RangeB -or $Window.CouplingA -ne $Window.CouplingB -or $Window.PositionA -ne $Window.PositionB){throw 'A-B benötigt passende Bereichs-, DC- und Positionseinstellungen beider Kanäle.'}
    if($Low -lt -255 -or $High -gt 255){throw 'Differenzschwellen müssen zwischen -255 und +255 ADC-Counts liegen.'}
 }elseif($Low -lt 0 -or $High -gt 255){throw 'Analogschwellen müssen zwischen 0 und 255 ADC-Counts liegen.'}
 $bits=[byte[]]::new($Window.Count);$level=-1
 for($i=0;$i -lt $Window.Count;$i++){
    $v=if($differential){[int]$Window.A[$i]-[int]$Window.B[$i]}else{[int]$Window.$Channel[$i]}
    if($v -le $Low){$level=0}elseif($v -ge $High){$level=1}
    if($level -lt 0){throw 'Anfangspegel innerhalb der Hysterese; kein erfundener Logikzustand.'}
    $bits[$i]=[byte]$level
 }
 return ,$bits
}
function Read-Ds213SignalWindow {
 param($Window,[ValidateSet('Uart','Can')][string]$Protocol,[ValidateSet('C','D','Both','A','B','AnalogBoth','A-B')][string]$Channel='C',
 [double]$SamplesPerBit,[double]$SampleRateHz=0,[ValidateRange(5,9)][int]$DataBits=8,
 [ValidateSet('None','Even','Odd')][string]$Parity='None',[ValidateRange(1,2)][int]$StopBits=1,[switch]$Invert,
 [Nullable[int]]$AnalogLow,[Nullable[int]]$AnalogHigh)
 if(!$Window -or $Window.Count -lt 2){throw 'Kein gültiges Signalfenster.'}
 if($Protocol -eq 'Can' -and $Channel -in 'Both','AnalogBoth'){throw 'CAN benötigt genau eine logische RX-Spur oder eine A-B-Differenz.'}
 if($Protocol -eq 'Uart' -and $Channel -eq 'A-B'){throw 'A-B-Differenz wird nur für CAN analysiert.'}
 $channels=if($Channel -eq 'Both'){@('C','D')}elseif($Channel -eq 'AnalogBoth'){@('A','B')}else{@($Channel)}
 $events=@(foreach($ch in $channels){
    if($ch -in 'A','B','A-B'){$bits=Convert-Ds213AnalogLogic $Window $ch $AnalogLow $AnalogHigh}
    else{
       if($null -eq $Window.$ch -or $Window.$ch.Count -ne $Window.Count){throw 'Diese Aufnahme enthält keine vollständige C/D-Spur.'}
       $bits=$Window.$ch
    }
    if($Protocol -eq 'Can'){Read-Ds213Can $bits $SamplesPerBit -Channel $ch -SampleRateHz $SampleRateHz -Invert:$Invert}
    else{Read-Ds213Uart $bits $SamplesPerBit -Channel $ch -SampleRateHz $SampleRateHz -DataBits $DataBits -Parity $Parity -StopBits $StopBits -Invert:$Invert}
 })
 $events|Sort-Object Start,Channel
}
# Observed statistics, not a Bafang-specific application-layer interpretation.
function Get-Ds213CanSummary {
 param([object[]]$Events)
 foreach($g in ($Events|Where-Object {$null -ne $_.Identifier}|Group-Object IdentifierHex,Extended,Remote)){
    $items=@($g.Group|Sort-Object Start)
    $deltas=@(for($i=1;$i -lt $items.Count;$i++){$items[$i].Start-$items[$i-1].Start})
    # Header identification alone does not verify a CAN telegram. Keep the
    # historical observed intervals, and distinguish them from full-frame evidence.
    $verified=@($items|Where-Object {$_.Valid -is [bool] -and $_.Valid -and $_.Status -eq 'Frame' -and $_.CrcOk -is [bool] -and $_.CrcOk -and $_.Ack -is [bool] -and $_.Ack})
    $confirmedDeltas=@(for($i=1;$i -lt $verified.Count;$i++){$verified[$i].Start-$verified[$i-1].Start})
    [pscustomobject]@{IdentifierHex=$items[0].IdentifierHex;Extended=$items[0].Extended;Remote=$items[0].Remote;
        Frames=$items.Count;Valid=$verified.Count;Unconfirmed=($items.Count-$verified.Count);
        NoAck=@($items|Where-Object Status -eq 'NoAck').Count;CrcError=@($items|Where-Object Status -eq 'CrcError').Count;
        OtherUnconfirmed=($items.Count-$verified.Count-@($items|Where-Object Status -eq 'NoAck').Count-@($items|Where-Object Status -eq 'CrcError').Count);
        FirstSample=$items[0].Start;LastSample=$items[-1].Start;
        IntervalBasis='observed-decoded-headers-including-unconfirmed';
        MinIntervalSamples=if($deltas.Count){($deltas|Measure-Object -Minimum).Minimum}else{$null};
        MaxIntervalSamples=if($deltas.Count){($deltas|Measure-Object -Maximum).Maximum}else{$null};
        ConfirmedFirstSample=if($verified.Count){$verified[0].Start}else{$null};
        ConfirmedLastSample=if($verified.Count){$verified[-1].Start}else{$null};
        ConfirmedIntervalBasis='fully-valid-observed-frames-not-proven-period';
        ConfirmedMinIntervalSamples=if($confirmedDeltas.Count){($confirmedDeltas|Measure-Object -Minimum).Minimum}else{$null};
        ConfirmedMaxIntervalSamples=if($confirmedDeltas.Count){($confirmedDeltas|Measure-Object -Maximum).Maximum}else{$null}}
 }
}
function Get-Ds213UartBursts {
 param([object[]]$Events,[double]$GapBits=3.5)
 if(![double]::IsFinite($GapBits) -or $GapBits -le 0 -or $GapBits -gt 1000){throw 'Abstand für UART-Segmente muss >0 und <=1000 Bit sein.'}
 foreach($g in ($Events|Group-Object Channel)){
    $run=[Collections.Generic.List[object]]::new()
    foreach($e in (@($g.Group|Sort-Object Start)+@($null))){
        if($run.Count -and ($null -eq $e -or !$e.Valid -or ($e.Start-$run[-1].EndExclusive) -ge ($GapBits*$run[-1].SamplesPerBit))){
            [pscustomobject]@{Channel=$run[0].Channel;Start=$run[0].Start;EndExclusive=$run[-1].EndExclusive;CharacterCount=$run.Count;DataHex=($run.DataHex -join ' ');Framing='ObservedRun';GapBits=$GapBits}
            $run.Clear()
        }
        if($null -ne $e -and $e.Valid){$run.Add($e)}
    }
 }
}

function Find-Ds213SignalTiming {
 param($Window,[ValidateSet('C','D','A','B','A-B')][string]$Channel='C',[ValidateSet('Uart','Can')][string]$Protocol='Uart',[Nullable[int]]$AnalogLow,[Nullable[int]]$AnalogHigh)
 if($Channel -in 'A','B','A-B'){$bits=Convert-Ds213AnalogLogic $Window $Channel $AnalogLow $AnalogHigh}
 else{
    if($null -eq $Window.$Channel -or $Window.$Channel.Count -ne $Window.Count){throw 'Diese Aufnahme enthält keine vollständige C/D-Spur.'}
    $bits=$Window.$Channel
 }
 [Ds213.Protocol.Decoder]::Timing($bits,$(if($Protocol -eq 'Can'){4}else{8}))
}

# Explicit optional hypothesis; never supplied to a decoder or raw capture exporter.
function Find-Ds213SignalTimingAdvisory {
 param($Window,[ValidateSet('C','D','A','B','A-B')][string]$Channel='C',[ValidateSet('Uart','Can')][string]$Protocol='Uart',[Nullable[int]]$AnalogLow,[Nullable[int]]$AnalogHigh)
 if($Channel -eq 'A-B' -and $Protocol -ne 'Can'){throw 'A-B-Differenz wird nur fuer CAN analysiert.'}
 if($Channel -in 'A','B','A-B'){$bits=Convert-Ds213AnalogLogic $Window $Channel $AnalogLow $AnalogHigh}
 else{
  if($null -eq $Window.$Channel -or $Window.$Channel.Count -ne $Window.Count){throw 'Diese Aufnahme enthaelt keine vollstaendige C/D-Spur.'}
  $bits=$Window.$Channel
 }
 [Ds213.Protocol.Decoder]::TimingAdvisory($bits,$(if($Protocol -eq 'Can'){4}else{8}))
}
