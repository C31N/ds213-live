$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Logic.ps1')
function Serial($ticks,[int[]]$bytes,[switch]$BadStop,[int]$IdleBits=11){
 $logical=[Collections.Generic.List[byte]]::new()
 for($i=0;$i -lt $IdleBits;$i++){$logical.Add(1)}
 foreach($v in $bytes){
  $logical.Add(0)
  for($b=0;$b -lt 8;$b++){$logical.Add([byte](($v -shr $b) -band 1))}
  $logical.Add([byte](!$BadStop))
 }
 $logical.Add(1)
 [byte[]]@(for($i=0;$i -lt [Math]::Floor($logical.Count*$ticks);$i++){$logical[[int][Math]::Floor($i/$ticks)]})
}
foreach($ticks in 10.78,11.0,11.22){
 $tx=Serial $ticks (0x4D,0x93,0x00)
 $results=@(Read-Ds213Uart8N1 $tx 11.0)
 if(($results.Byte -join ',') -cne '77,147,0' -or @($results.Where({$_.Status -ne 'Byte'})).Count){throw "UART clock error $ticks"}
}
$broken=Serial 12.0 (0x55) -BadStop
if((Read-Ds213Uart8N1 $broken 12).Status -ne 'FramingError'){throw 'Bad UART stop'}
$short=Serial 12.0 (0x57)
if((Read-Ds213Uart8N1 $short[0..200] 12).Status -ne 'Partial'){throw 'Truncated UART frame'}
$dense=Serial 15.625 (0x55,0xA6,0x55) -IdleBits 0
foreach($offset in 0..79){
 $events=@(Read-Ds213Uart8N1 $dense[$offset..($dense.Count-1)] 15.625)
 if(@($events.Where({$null -ne $_.Byte})).Count -or $events.Status -notcontains 'Unsynced'){throw "False lock at offset $offset"}
}
$nine=Serial 15.625 (0xFF,0x96) -IdleBits 0
if((Read-Ds213Uart8N1 $nine 15.625).Status -ne 'Unsynced'){throw 'Exactly 9 high bit times must not lock'}
$fixture=Serial 15.625 (0x96,0x2D)
$adc=[byte[]]@(foreach($bit in $fixture){if($bit){238}else{149}})
$logic=[byte[]]@(Convert-Ds213UartAnalogBits $adc 170 210)
if((@(Read-Ds213Uart8N1 $logic 15.625).Byte -join ',') -cne '150,45'){throw 'Analog Schmitt path changed bits'}
if((@(Convert-Ds213UartAnalogBits ([byte[]](180,220,180,150,180)) 170 210) -join ',') -cne '0,1,1,0,0'){throw 'Schmitt hysteresis or initial state'}
$budget=Get-Ds213UartWindowBudget 353 15.625
if(!$budget.Fits -or $budget.Required -ne 306 -or $budget.Pre -ne 149 -or $budget.Post -ne 157){throw 'Real capture geometry'}
if((Get-Ds213UartWindowBudget 305 15.625).Fits -or !(Get-Ds213UartWindowBudget 306 15.625).Fits){throw 'One-sample boundary'}
if((Get-Ds213UartWindowBudget 353 20).Fits -or !(Get-Ds213UartWindowBudget 512 20).Fits){throw 'Schema maximum hid an impossible capture'}
foreach($n in 16,59,305,306,353,359,512){
 $limit=(Get-Ds213UartWindowBudget $n 15.625).MaxRate
 if([Math]::Ceiling(9.5*$limit)+[Math]::Ceiling(10*$limit) -gt $n){throw 'Recommended upper bound cannot fit'}
}
$single=Serial 15.625 (0x96)
$hit=Find-Ds213UartStartWindow $single 15.625
if($hit.Byte -ne 0x96 -or $hit.IdleBefore -lt 149 -or $hit.SamplesAfter -lt 157 -or $hit.Start -ne $hit.IdleBefore){throw 'Wrong trigger window geometry'}
$cutBack=$single[0..($hit.Start+155)]
$cutFront=$single[($hit.Start-148)..($single.Count-1)]
if((Find-Ds213UartStartWindow $cutBack 15.625) -or (Find-Ds213UartStartWindow $cutFront 15.625)){throw 'Truncated trigger block accepted'}
if((Find-Ds213UartStartWindow ([byte[]](,1 * 359)) 15.625) -or (Find-Ds213UartStartWindow $dense 15.625)){throw 'Idle-only or unaligned window accepted'}

$ck=[Collections.Generic.List[byte]]::new();$dt=[Collections.Generic.List[byte]]::new()
function P([byte]$c,[byte]$d,[int]$count=2){for($i=0;$i -lt $count;$i++){$ck.Add($c);$dt.Add($d)}}
function B([byte]$x) {P 0 $dt[-1];P 0 $x;P 1 $x;P 0 $x}
function ByteI([int]$x,[int]$ack){for($i=7;$i -ge 0;$i--){B (($x -shr $i) -band 1)};B $ack}
P 1 1;P 1 0;ByteI 0xA0 0;ByteI 0x6B 1
P 0 0;P 1 0;P 1 1
$out=@(Read-Ds213I2c7 $ck.ToArray() $dt.ToArray())
if(($out.Status -join ',') -cne 'Start,Address,Byte,Stop' -or $out[1].Byte -ne 160 -or !$out[1].Ack -or $out[2].Byte -ne 107 -or $out[2].Ack){throw 'I2C framing, address, payload or ACK'}
$short=@(Read-Ds213I2c7 $ck.ToArray()[0..35] $dt.ToArray()[0..35])
if($short[-1].Status -ne 'Open' -or @($short.Where({$null -ne $_.Byte})).Count){throw 'Truncated I2C byte leaked'}
$ambiguity=@(Read-Ds213I2c7 ([byte[]](1,1,0,1,0)) ([byte[]](1,0,0,1,1)))
if($ambiguity[-1].Status -ne 'Ambiguous'){throw 'I2C ambiguous edge accepted'}
'DS213_UART_AND_I2C_DECODE_OK'
