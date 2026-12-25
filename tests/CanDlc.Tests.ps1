$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Protocol.ps1')
function Samples([int[]]$symbols,[double]$step,[switch]$Invert){
 [byte[]]@(for($i=0;$i -lt [Math]::Floor($symbols.Count*$step);$i++){[byte]($symbols[[int][Math]::Floor($i/$step)] -bxor [int][bool]$Invert)})
}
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
$fail=[Collections.Generic.List[string]]::new()
function Check($ok,[string]$name){if(!$ok){$fail.Add($name)}}
$data=@(0x10,0x20,0x30,0x40,0x50,0x60,0x70,0x80)
foreach($dlc in 9..15){
 foreach($extended in $false,$true){
  $id=if($extended){0x1ABCDEEF}else{0x321};$spb=if($extended){6}else{8}
  $wire=WireCan $id $data -Extended:$extended -Dlc $dlc
  $events=@(Read-Ds213Can (Samples (Wrap $wire) $spb -Invert:$extended) $spb -Invert:$extended)
  Check ($events.Count -eq 1 -and $events[0].Valid -and $events[0].Dlc -eq $dlc -and $events[0].PayloadLength -eq 8 -and $events[0].Identifier -eq $id -and $events[0].DataHex -eq '10 20 30 40 50 60 70 80') "classic DLC $dlc extended=$extended"
 }
 $events=@(Read-Ds213Can (Samples (Wrap (WireCan 0x45 @() -Remote -Dlc $dlc)) 8) 8)
 Check ($events.Count -eq 1 -and $events[0].Valid -and $events[0].Remote -and $events[0].Dlc -eq $dlc -and $events[0].PayloadLength -eq 0 -and $events[0].DataHex -eq '') "remote DLC $dlc"
}
$events=@(Read-Ds213Can (Samples (Wrap ((WireCan 0x100 $data -Dlc 15)+(WireCan 0x200 @(0xAB)))) 8) 8)
Check ($events.Count -eq 2 -and $events[0].Valid -and $events[1].Valid -and $events[1].Identifier -eq 0x200 -and $events[1].PayloadLength -eq 1) 'adjacent DLC 15 then ordinary frame'
$events=@(Read-Ds213Can (Samples (Wrap (WireCan 0x100 $data -Dlc 15 -BadCrc)) 8) 8)
Check ($events.Count -eq 1 -and $events[0].Status -eq 'CrcError' -and !$events[0].Valid -and $null -eq $events[0].DataHex) 'high DLC bad CRC never exposes payload'
$events=@(Read-Ds213Can (Samples (Wrap (WireCan 0x100 @() -Dlc 15)) 8) 8)
Check (@($events|Where-Object Valid).Count -eq 0) 'high DLC missing expected payload never valid'
$events=@(Read-Ds213Can (Samples (Wrap (WireCan 0x100 $data -Dlc 15 -Fd)) 8) 8)
Check ($events[0].Status -eq 'UnsupportedFdOrReserved' -and !$events[0].Valid) 'FD remains unsupported'
$events=@(Read-Ds213Can (Samples (Wrap (WireCan 0x100 $data -Dlc 12 -NoAck)) 8) 8)
Check ($events[0].Status -eq 'NoAck' -and !$events[0].Valid -and $events[0].Dlc -eq 12 -and $events[0].PayloadLength -eq 8) 'no ACK stays unconfirmed'
if($fail.Count){$fail|ForEach-Object {"FAIL: $_"};throw "$($fail.Count) CAN DLC cases failed"}
'DS213_CAN_DLC_26_CASES_OK'
