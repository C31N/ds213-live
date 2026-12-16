$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Logic.ps1')
function Serial($ticks,[int[]]$bytes,[switch]$BadStop){
 $logical=[Collections.Generic.List[byte]]::new()
 $logical.Add(1);$logical.Add(1)
 foreach($v in $bytes){
  $logical.Add(0)
  for($b=0;$b -lt 8;$b++){$logical.Add([byte](($v -shr $b) -band 1))}
  $logical.Add([byte](!$BadStop))
 }
 $logical.Add(1)
 [byte[]]@(for($i=0;$i -lt [Math]::Floor($logical.Count*$ticks);$i++){$logical[[int][Math]::Floor($i/$ticks)]})
}
foreach($ticks in 10.78,11.0,11.22){
 $tx=Serial $ticks (0x4D,0x93,0x00,0xFF)
 $results=@(Read-Ds213Uart8N1 $tx 11.0)
 if(($results.Byte -join ',') -cne '77,147,0,255' -or @($results.Where({$_.Status -ne 'Byte'})).Count){throw "UART clock error $ticks"}
}
$broken=Serial 12.0 (0x55) -BadStop
if((Read-Ds213Uart8N1 $broken 12).Status -ne 'FramingError'){throw 'Bad UART stop'}
$short=Serial 12.0 (0x57)
if((Read-Ds213Uart8N1 $short[0..80] 12).Status -ne 'Partial'){throw 'Truncated UART frame'}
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
