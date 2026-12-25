# Explicit, passive community profile; not a Bafang-certified or safety measurement.
function Convert-Ds213BafangPayload {
 param([uint32]$Identifier,[byte[]]$Data)
 $u16={param($i) [int]$Data[$i]+256*[int]$Data[$i+1]}
 $temp={param($i) if($Data[$i] -ne 255){[int]$Data[$i]-40}else{$null}}
 switch($Identifier){
  0x02F83201 {if($Data.Count -ne 8){return}; $raw=& $u16 2; [pscustomobject]@{
   Kind='ControllerStatus';SpeedKmh=(& $u16 0)/100.0;CurrentRaw=$raw;CurrentA=if($raw -lt 32768){$raw/100.0}else{$null};CurrentInterpretation=if($raw -lt 32768){'positive-magnitude candidate'}else{'sign/encoding unresolved'};
   VoltageV=(& $u16 4)/100.0;ControllerTempRaw=[int]$Data[6];MotorTempRaw=[int]$Data[7];ControllerTempC=(& $temp 6);MotorTempC=(& $temp 7);
   TemperatureNote=if($Data[6] -eq 255 -or $Data[7] -eq 255){'FF: possible absent sensor; no value'}elseif((& $temp 6) -gt 125 -or (& $temp 7) -gt 125){'Unusually high interpreted value: inspect raw data and model'}else{'Community offset, not calibrated'}};break}
  0x02F83200 {if($Data.Count -ne 8){return};[pscustomobject]@{Kind='BatteryCadence';BatteryPercent=if($Data[0] -le 100){[int]$Data[0]}else{$null};BatteryRaw=[int]$Data[0];DistanceCounter10m=[int]$Data[1];CadenceRpm=[int]$Data[3];TorqueSignalMv=(& $u16 4);RangeKm=(& $u16 6)/100.0};break}
  0x02FF1200 {if($Data.Count -ne 1){return};[pscustomobject]@{Kind='ControllerFlags';Brake=([bool]($Data[0] -band 1));MotorStopped=([bool]($Data[0] -band 2));BatteryUndervoltage=([bool]($Data[0] -band 4));OtherBits=[int]($Data[0] -band 248)};break}
  0x01F83100 {if($Data.Count -ne 4){return};[pscustomobject]@{Kind='TorqueSensor';TorqueRaw=(& $u16 0);CadenceRpm=[int]$Data[2];CounterRaw=[int]$Data[3]};break}
 }
}
function Get-Ds213BafangCanTelemetry {
 param([object[]]$Events)
 $rows=[Collections.Generic.List[object]]::new()
 $candidates=[Collections.Generic.List[object]]::new()
 for($i=0;$i -lt $Events.Count;$i++){
  $e=$Events[$i]
  if($e.Valid -ne $true -or $e.Extended -ne $true -or $e.Remote -ne $false -or $e.CrcOk -ne $true -or $e.Ack -ne $true -or $null -eq $e.Identifier){continue}
  if($e.Identifier -notin 0x02F83201,0x02F83200,0x02FF1200,0x01F83100){continue}
  if($e.DataHex -notmatch '^[0-9A-Fa-f]{2}( [0-9A-Fa-f]{2}){0,7}$'){continue}
  [byte[]]$bytes=@($e.DataHex.Split(' ')|ForEach-Object {[Convert]::ToByte($_,16)})
  # Classic CAN separates the raw four-bit DLC from the actual byte count.
  # Codes 9..15 carry 8 bytes but the proprietary application meaning is unverified.
  if($null -eq $e.Dlc -or $null -eq $e.PayloadLength -or $e.Dlc -lt 0 -or $e.Dlc -gt 15){continue}
  if($e.PayloadLength -ne $bytes.Count -or [Math]::Min([int]$e.Dlc,8) -ne $bytes.Count){continue}
  $value=Convert-Ds213BafangPayload -Identifier $e.Identifier -Data $bytes
  if($null -eq $value){continue}
  $row=[ordered]@{FrameIndex=$i;IdentifierHex=$e.IdentifierHex;Dlc=$e.Dlc;PayloadLength=$e.PayloadLength;StartSample=$e.Start;TimeSeconds=$e.TimeSeconds;DataHex=$e.DataHex}
  if($e.Dlc -gt 8){
   $row.Reason='Classic CAN 8-byte payload; proprietary high-DLC interpretation not verified.'
   $row.HypotheticalTelemetry=$value
   $candidates.Add([pscustomobject]$row)
  }else{
   $row.Telemetry=$value
   $rows.Add([pscustomobject]$row)
  }
 }
 [pscustomobject]@{Profile='Bafang-M500-M600-community-v1';Source='https://github.com/OpenSourceEBike/Bafang_M500_M600/blob/main/CANBUS/readme.md';Scope='Observed broadcast telemetry only, experimental; not manufacturer specification or calibrated measuring instrument.';DecodedCount=$rows.Count;OtherFrameCount=($Events.Count-$rows.Count);Rows=@($rows.ToArray());CandidateCount=$candidates.Count;CandidateRows=@($candidates.ToArray())}
}
