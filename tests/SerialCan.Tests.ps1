$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Protocol.ps1')
function Assert($condition,[string]$message){if(!$condition){throw $message}}
function Samples([int[]]$symbols,[double]$step,[switch]$Invert){
 [byte[]]@(for($i=0;$i -lt [Math]::Floor($symbols.Count*$step);$i++){[byte]($symbols[[int][Math]::Floor($i/$step)] -bxor [int][bool]$Invert)})
}
function Uart([int[]]$values,[int]$width=8,[string]$parity='None',[int]$stop=1,[switch]$BadParity,[switch]$BadStop){
 $bits=[Collections.Generic.List[int]]::new();$bits.Add(1);$bits.Add(1)
 foreach($v in $values){
  $bits.Add(0);$ones=0
  for($k=0;$k -lt $width;$k++){$x=($v -shr $k) -band 1;$bits.Add($x);$ones+=$x}
  if($parity -ne 'None'){$x=($ones -band 1) -bxor [int]($parity -eq 'Odd');$bits.Add($x -bxor [int][bool]$BadParity)}
  for($k=0;$k -lt $stop;$k++){$bits.Add([int](!$BadStop))}
 }
 $bits.Add(1);return $bits.ToArray()
}
foreach($spb in 10.78,11,11.22){
 $x=Samples (Uart @(77,147,0,255)) $spb
 $events=@(Read-Ds213Uart $x 11)
 Assert (($events.Value -join ',') -eq '77,147,0,255') "UART fractional clock $spb"
 Assert (@($events|Where-Object {!$_.Valid}).Count -eq 0) 'UART valid frames'
}
$x=Samples (Uart @(0x12,0x55) 7 Even 2) 12 -Invert
$e=@(Read-Ds213Uart $x 12 -DataBits 7 -Parity Even -StopBits 2 -Invert -Channel D -SampleRateHz 120000)
Assert (($e.Value -join ',') -eq '18,85' -and $e[0].ParityOk -and $e[0].TimeSeconds -gt 0 -and $e[0].Channel -eq 'D') 'UART 7E2/inverted/timing'
$x=Samples (Uart @(0x1A5) 9 Odd 1) 8
$e=@(Read-Ds213Uart $x 8 -DataBits 9 -Parity Odd);Assert ($e[0].Value -eq 0x1A5 -and $e[0].DataHex -eq '1A5') 'UART 9 bits'
$x=Samples (Uart @(0x15) 8 Even 1 -BadParity) 8
$e=@(Read-Ds213Uart $x 8 -Parity Even);Assert ($e[0].Status -eq 'ParityError' -and !$e[0].Valid -and $null -eq $e[0].Value) 'UART parity rejection'
$x=Samples (Uart @(0x15) 8 None 1 -BadStop) 8
Assert ((Read-Ds213Uart $x 8).Status -eq 'FramingError') 'UART framing rejection'
$x=Samples (Uart @(0x15)) 8;Assert ((Read-Ds213Uart $x[0..45] 8).Status -eq 'Partial') 'UART partial rejection'
'DS213_UART_EXTENDED_FORMATS_OK'
function Bits([int]$value,[int]$width){
 for($k=$width-1;$k -ge 0;$k--){($value -shr $k) -band 1}
}
# Independent long polynomial division, not a copy of the decoder register.
function CRC([int[]]$src){
 [int[]]$v=@($src)+[int[]]::new(15)
 [int[]]$pol=@(Bits 0xC599 16)
 for($i=0;$i -lt $src.Count;$i++){if($v[$i]){for($k=0;$k -lt 16;$k++){$v[$i+$k]=$v[$i+$k] -bxor $pol[$k]}}}
 $ret=0;for($i=$src.Count;$i -lt $v.Count;$i++){$ret=($ret -shl 1) -bor $v[$i]}
 return $ret
}
function WireCan([int]$id,[int[]]$data,[switch]$Extended,[switch]$Remote,[switch]$NoAck,[switch]$BadCrc,[switch]$BadStuff,[switch]$BadEof,[switch]$Fd,[int]$Dlc=-1){
 if($Dlc -lt 0){$Dlc=$data.Count}
 $body=@(0)
 if($Extended){$body+=@(Bits ($id -shr 18) 11)+@(1,1)+@(Bits ($id -band 0x3ffff) 18)+@([int][bool]$Remote,[int][bool]$Fd,0)}
 else{$body+=@(Bits $id 11)+@([int][bool]$Remote,0,[int][bool]$Fd)}
 $body+=@(Bits $Dlc 4)
 if(!$Remote){foreach($v in $data){$body+=@(Bits $v 8)}}
 $crc=CRC $body;if($BadCrc){$crc=$crc -bxor 1}
 $body+=@(Bits $crc 15)
 $wire=[Collections.Generic.List[int]]::new();$last=-1;$run=0;$stuffed=0
 foreach($x in $body){
  $wire.Add($x);if($x -eq $last){$run++}else{$run=1;$last=$x}
  if($run -eq 5){$bit=1-$x;if($BadStuff -and $stuffed -eq 0){$bit=$x};$wire.Add($bit);$last=$bit;$run=1;$stuffed++}
 }
 $wire.Add(1);$wire.Add([int][bool]$NoAck);$wire.Add(1)
 for($i=0;$i -lt 7;$i++){$wire.Add($(if($BadEof -and $i -eq 5){0}else{1}))}
 for($i=0;$i -lt 3;$i++){$wire.Add(1)}
 return $wire.ToArray()
}
function Wrap([int[]]$bits){ @(1,1,1,1,1,1,1,1,1,1,1,1)+$bits+@(1,1,1,1) }
$x=Samples (Wrap (WireCan 0x123 @(0x12,0x34,0xFF,0x00))) 8
$e=@(Read-Ds213Can $x 8 -SampleRateHz 4000000)
Assert ($e.Count -eq 1 -and $e[0].Valid -and $e[0].Identifier -eq 0x123 -and $e[0].DataHex -eq '12 34 FF 00' -and $e[0].CrcOk -and $e[0].Ack -and $e[0].TimeSeconds -gt 0) 'CAN standard frame, payload, CRC, ACK/time'
$x=Samples (Wrap (WireCan 0x1ABCDEEF @(0,255,1,2,3,4,5,6) -Extended)) 6 -Invert
$e=@(Read-Ds213Can $x 6 -Invert -Channel D)
Assert ($e.Count -eq 1 -and $e[0].Valid -and $e[0].Extended -and $e[0].Identifier -eq 0x1ABCDEEF -and $e[0].Dlc -eq 8 -and $e[0].DataHex -eq '00 FF 01 02 03 04 05 06') 'CAN extended eight-byte inverted'
$x=Samples (Wrap (WireCan 0x45 @() -Remote -Dlc 4)) 5
$e=@(Read-Ds213Can $x 5);Assert ($e.Count -eq 1 -and $e[0].Valid -and $e[0].Remote -and $e[0].Dlc -eq 4 -and $e[0].DataHex -eq '') 'CAN remote'
$x=Samples (Wrap (WireCan 0x000 @() -NoAck)) 8
$e=@(Read-Ds213Can $x 8);Assert ($e[0].Status -eq 'NoAck' -and !$e[0].Valid -and $e[0].CrcOk) 'CAN missing ACK'
$x=Samples (Wrap (WireCan 0x100 @(1,2) -BadCrc)) 8
$e=@(Read-Ds213Can $x 8);Assert ($e[0].Status -eq 'CrcError' -and !$e[0].Valid -and $null -eq $e[0].DataHex) 'CAN bad CRC'
$x=Samples (Wrap (WireCan 0x000 @(0,0) -BadStuff)) 8
$e=@(Read-Ds213Can $x 8);Assert ($e[0].Status -eq 'StuffError' -and !$e[0].Valid) 'CAN bit stuffing error'
$x=Samples (Wrap (WireCan 0x200 @(1) -BadEof)) 8
$e=@(Read-Ds213Can $x 8);Assert ($e[0].Status -eq 'FormError' -and !$e[0].Valid) 'CAN form error'
$x=Samples (Wrap (WireCan 0x200 @(1) -Fd)) 8
$e=@(Read-Ds213Can $x 8);Assert ($e[0].Status -eq 'UnsupportedFdOrReserved') 'CAN FD not reported as classical'
$x=Samples (Wrap (WireCan 0x200 @() -Dlc 9)) 8
$e=@(Read-Ds213Can $x 8);Assert (@($e|Where-Object Valid).Count -eq 0) 'CAN DLC 9 without expected eight-byte payload invalid'
$x=Samples (Wrap (WireCan 0x200 @(1,2))) 8
$e=@(Read-Ds213Can $x[0..130] 8);Assert ($e[0].Status -eq 'Partial' -and !$e[0].Valid) 'CAN partial frame'
$x=Samples (Wrap ((WireCan 0x201 @(1))+(WireCan 0x202 @(2)))) 4
$e=@(Read-Ds213Can $x 4);Assert ($e.Count -eq 2 -and ($e.Identifier -join ',') -eq '513,514' -and @($e|Where-Object {!$_.Valid}).Count -eq 0) 'CAN adjacent frames and minimum sample ratio'
try{Read-Ds213Can ([byte[]](0,1,2)) 4|Out-Null;throw 'invalid input accepted'}catch{Assert ($_.Exception.Message -notmatch 'invalid input accepted') 'invalid logic validation'}
try{Read-Ds213Can ([byte[]](0,1,0)) 3|Out-Null;throw 'undersampled accepted'}catch{Assert ($_.Exception.Message -notmatch 'undersampled accepted') 'under-sampling validation'}
Assert ((Get-Ds213BitSamples -SampleRateHz 4000000 -Baud 500000) -eq 8) 'verified sample rate conversion'
'DS213_CLASSIC_CAN_FRAME_AND_ERRORS_OK'
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-protocol-'+[Guid]::NewGuid().ToString('N'));$null=New-Item -ItemType Directory -Path $dir
try{
 $csv=Join-Path $dir 'can.csv';$wave=Samples (Wrap (WireCan 0x123 @(0x12,0x34,0xFF,0x00))) 8
 $writer=[IO.StreamWriter]::new($csv,$false,[Text.UTF8Encoding]::new($false))
 try{$writer.WriteLine('sample_index,c_logic,d_logic');for($i=0;$i -lt $wave.Count;$i++){$writer.WriteLine("$i,$($wave[$i]),1")}}finally{$writer.Dispose()}
 $decoded=Join-Path $dir 'can-result.csv'
 $cli=Join-Path $PSScriptRoot '../DS213-Decode.ps1'
 $result=& pwsh -NoLogo -NoProfile -File $cli -Path $csv -Protocol Can -Channel C -SamplesPerBit 8 -CsvPath $decoded
 Assert ($LASTEXITCODE -eq 0) 'CAN CLI failed'
 $result=$result|ConvertFrom-Json
 Assert ($result.Events.Count -eq 1 -and $result.Events[0].DataHex -eq '12 34 FF 00' -and $result.Events[0].Identifier -eq 0x123 -and (Import-Csv $decoded).Count -eq 1 -and $null -eq $result.Events[0].TimeSeconds) 'CAN CLI / relative sample indices / export mismatch'
 Assert ($result.Format -eq 'ds213.protocol-report.v1' -and $result.Channel -eq 'C' -and $result.Count -eq $wave.Count -and $result.SamplesPerBit -eq 8 -and $result.Source.Sha256 -eq (Get-FileHash $csv -Algorithm SHA256).Hash -and $null -eq $result.Parameters.DataBits -and !$result.Parameters.Invert -and $null -eq $result.SampleRateHz) 'CLI report provenance or parameter mismatch'

 $rateResult=& pwsh -NoLogo -NoProfile -File $cli -Path $csv -Protocol Can -Channel C -SampleRateHz 4000000 -Baud 500000
 Assert ($LASTEXITCODE -eq 0) 'CAN CLI Baud-based report failed'
 $rateResult=$rateResult|ConvertFrom-Json
 Assert ($rateResult.SamplesPerBit -eq 8 -and $rateResult.Parameters.BaudEntered -eq 500000 -and $rateResult.Parameters.BitTimingInput -eq 'supplied-baud-and-sample-rate' -and $rateResult.SampleRateHz -eq 4000000 -and $rateResult.Events[0].TimeSeconds -gt 0) 'CLI baud/relative time report mismatch'
 $before=Import-Ds213SignalWindow $csv
 $exclusive=[IO.File]::Open($csv,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
 try{
  $rejected=$false;try{Import-Ds213SignalWindow $csv|Out-Null}catch{$rejected=$true}
  Assert $rejected 'Concurrent exclusive writer not rejected'
 }finally{$exclusive.Dispose()}
 # Change a single valid sample in a new fixture; original imported evidence must remain identical.
 $changed=Join-Path $dir 'changed.csv'
 $lines=[IO.File]::ReadAllLines($csv);$lines[1]='0,1,0';[IO.File]::WriteAllLines($changed,$lines)
 $after=Import-Ds213SignalWindow $changed
 Assert ($after.Source.Sha256 -ne $before.Source.Sha256 -and $after.Source.Bytes -gt 0 -and $before.D[0] -eq 1 -and $after.D[0] -eq 0) 'Source fingerprint or imported snapshot mismatch'
 'DS213_REPORT_SOURCE_PROVENANCE_OK'
 $gui=Join-Path $PSScriptRoot '../DS213-Signalstudio.ps1'
 $result=& pwsh -NoLogo -NoProfile -STA -File $gui -Path $csv -CanSelfTest
 Assert ($LASTEXITCODE -eq 0 -and $result -contains 'DS213_SIGNALSTUDIO_CAN_UI_OK') 'CAN GUI failed'
 'DS213_SIGNAL_CLI_AND_CAN_GUI_OK'
 # Community documentation's worked example; wire bits reconstructed, not a physical recording.
 $bafang=Join-Path $dir 'bafang.csv'
 $wave=Samples (Wrap (WireCan 0x02F83201 @(0xC4,9,0xE8,3,0xE2,0x14,0x32,0x3C) -Extended)) 8
 $writer=[IO.StreamWriter]::new($bafang,$false,[Text.UTF8Encoding]::new($false))
 try{$writer.WriteLine('sample_index,c_logic,d_logic');for($i=0;$i -lt $wave.Count;$i++){$writer.WriteLine("$i,$($wave[$i]),1")}}finally{$writer.Dispose()}
 $report=(& pwsh -NoLogo -NoProfile -File $cli -Path $bafang -Protocol Can -SamplesPerBit 8 -BafangCan)|ConvertFrom-Json
 Assert ($LASTEXITCODE -eq 0 -and $report.Events.Count -eq 1 -and $report.Events[0].Valid -and $report.Application.DecodedCount -eq 1) 'Bafang CLI frame/profile'
 $v=$report.Application.Rows[0].Telemetry
 Assert ($v.SpeedKmh -eq 25 -and $v.CurrentA -eq 10 -and $v.VoltageV -eq 53.46 -and $v.ControllerTempC -eq 10 -and $v.MotorTempC -eq 20) 'Bafang documented telemetry example'
 $r=(& pwsh -NoLogo -NoProfile -STA -File $gui -Path $bafang -BafangCanSelfTest)
 Assert ($LASTEXITCODE -eq 0 -and $r -contains 'DS213_BAFANG_GUI_OK') 'Bafang GUI/profile invalidation'
 # Other broadcasts plus negative controls; no transmission or configuration commands.
 $e=@(Read-Ds213Can (Samples (Wrap (WireCan 0x02F83201 @(0,0,0,128,0,0,255,255) -Extended)) 8) 8)
 $v=(Get-Ds213BafangCanTelemetry $e).Rows[0].Telemetry
 Assert ($null -eq $v.CurrentA -and $v.CurrentRaw -eq 32768 -and $null -eq $v.ControllerTempC -and $null -eq $v.MotorTempC) 'Unknown sign/sensor not guessed'
 $e=@(Read-Ds213Can (Samples (Wrap (WireCan 0x02F83200 @(101,1,0,54,0xEE,2,0x2C,0x27) -Extended)) 8) 8)
 $v=(Get-Ds213BafangCanTelemetry $e).Rows[0].Telemetry
 Assert ($null -eq $v.BatteryPercent -and $v.CadenceRpm -eq 54 -and $v.TorqueSignalMv -eq 750 -and $v.RangeKm -eq 100.28) 'Bafang battery/cadence units'
 $v=Convert-Ds213BafangPayload 0x02FF1200 ([byte[]]@(7));Assert ($v.Brake -and $v.MotorStopped -and $v.BatteryUndervoltage) 'Bafang observed flags'
 $v=Convert-Ds213BafangPayload 0x01F83100 ([byte[]]@(0xEE,2,0,0xE2));Assert ($v.TorqueRaw -eq 750 -and $v.CounterRaw -eq 226) 'Bafang observed torque raw'
 foreach($bad in @((WireCan 0x02F83201 @(1,2) -Extended),(WireCan 0x02F83201 @(0,0,0,0,0,0,0,0) -Extended -BadCrc),(WireCan 0x02F83201 @(0,0,0,0,0,0,0,0) -Extended -NoAck),(WireCan 0x02F83201 @() -Extended -Remote -Dlc 8),(WireCan 0x123 @(0,0,0,0,0,0,0,0)))){
   $ev=@(Read-Ds213Can (Samples (Wrap $bad) 8) 8);Assert ((Get-Ds213BafangCanTelemetry $ev).DecodedCount -eq 0) 'Invalid, non-data or unknown frame must stay raw'
 }
 'DS213_BAFANG_PASSIVE_PROFILE_OK'

}finally{
 $actual=Get-Item -LiteralPath $dir;$temp=Get-Item -LiteralPath ([IO.Path]::GetTempPath())
 if($actual.Parent.FullName -eq $temp.FullName -and $actual.Name -match '^ds213-protocol-[0-9a-f]{32}$'){Remove-Item -LiteralPath $actual.FullName -Recurse -Force}
}
# Native analog and passive difference decoding. All values are synthetic ADC counts, not voltages.
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
function Pair([byte[]]$Logic){
 $a=[byte[]]@(foreach($bit in $Logic){if($bit){170}else{80}})
 $b=[byte[]]@(foreach($bit in $Logic){if($bit){80}else{170}})
 ConvertTo-Ds213Recording @{
  Format='ds213.raw-pair.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1
  Count=$a.Count;TimebaseIndex=0;RangeA=4;RangeB=4;CouplingA=1;CouplingB=1;PositionA=100;PositionB=100;A=$a;B=$b
 }
}
$pair=Pair (Samples (Uart @(0xA5)) 8)
$ea=@(Read-Ds213SignalWindow -Window $pair -Protocol Uart -Channel A -SamplesPerBit 8 -AnalogLow 110 -AnalogHigh 140)
Assert ($ea.Count -eq 1 -and $ea[0].Valid -and $ea[0].Value -eq 0xA5 -and $ea[0].Channel -eq 'A') 'Analog UART A'
$pair=Pair (Samples (Wrap (WireCan 0x277 @(0x43))) 4)
$ec=@(Read-Ds213SignalWindow -Window $pair -Protocol Can -Channel A-B -SamplesPerBit 4 -AnalogLow -30 -AnalogHigh 30)
Assert ($ec.Count -eq 1 -and $ec[0].Valid -and $ec[0].Identifier -eq 0x277 -and $ec[0].DataHex -eq '43') 'Differential raw CAN'
try{Read-Ds213SignalWindow -Window $pair -Protocol Can -Channel A-B -SamplesPerBit 4|Out-Null;throw 'missing thresholds accepted'}catch{Assert ($_.Exception.Message -notmatch 'missing thresholds accepted') 'Analog missing thresholds'}
$pair.RangeB=3
try{Read-Ds213SignalWindow -Window $pair -Protocol Can -Channel A-B -SamplesPerBit 4 -AnalogLow -30 -AnalogHigh 30|Out-Null;throw 'mismatched ranges accepted'}catch{Assert ($_.Exception.Message -notmatch 'mismatched ranges accepted') 'Analog mismatched raw range'}
$pair.RangeB=4;$pair.CouplingA=2
try{Read-Ds213SignalWindow -Window $pair -Protocol Can -Channel A-B -SamplesPerBit 4 -AnalogLow -30 -AnalogHigh 30|Out-Null;throw 'AC accepted'}catch{Assert ($_.Exception.Message -notmatch 'AC accepted') 'Analog AC rejection'}
$pair.CouplingA=1;$pair.A[0]=125;$pair.B[0]=125
try{Read-Ds213SignalWindow -Window $pair -Protocol Can -Channel A-B -SamplesPerBit 4 -AnalogLow -30 -AnalogHigh 30|Out-Null;throw 'ambiguous initial state accepted'}catch{Assert ($_.Exception.Message -notmatch 'ambiguous initial state accepted') 'Analog hysteresis initialization'}
'DS213_ANALOG_UART_AND_DIFFERENTIAL_CAN_OK'
$timingWave=Samples (Uart @(0x55,0x33,0xA1,0xFE)) 12
$est=@([Ds213.Protocol.Decoder]::Timing($timingWave,8))
Assert (@($est|Where-Object {[Math]::Abs($_.SamplesPerBit-12) -lt 0.7}).Count -ge 1) 'Timing candidate 12 samples missing'
Assert (@([Ds213.Protocol.Decoder]::Timing([byte[]](1,1,1,1,1,1),8)).Count -eq 0) 'No idle-only timing hypothesis'
'DS213_BIT_TIMING_HYPOTHESES_OK'
