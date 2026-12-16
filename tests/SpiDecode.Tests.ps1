$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Logic.ps1')
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
function New-TestSpi([int]$Mode=0,[switch]$MsbOff,[switch]$HighActive,[int]$Prefix=175,[int]$Bits=16,[switch]$Open){
 $ck=[Collections.Generic.List[byte]]::new();$dt=[Collections.Generic.List[byte]]::new();$cs=[Collections.Generic.List[byte]]::new()
 $idle=$Mode -shr 1;$other=1-$idle;$phase=$Mode -band 1
 $enable=if($HighActive){210}else{36};$disable=if($HighActive){36}else{210}
 function Fill([int]$clk,[int]$data,[int]$select,[int]$count=3){
  for($j=0;$j -lt $count;$j++){$ck.Add([byte]$clk);$dt.Add([byte]$data);$cs.Add([byte]$select)}
 }
 Fill $idle 0 $disable $Prefix
 Fill $idle 0 $enable 4
 for($i=0;$i -lt $Bits;$i++){
  $b=if($i -lt 8){0x96}else{0x2D}
  $shift=if($MsbOff){$i%8}else{7-$i%8}
  $v=($b -shr $shift) -band 1
  $prior=$dt[$dt.Count-1]
  if($phase){
     Fill $other $prior $enable; Fill $other $v $enable; Fill $idle $v $enable
  }else{
     Fill $idle $v $enable; Fill $other $v $enable; Fill $idle $v $enable
  }
 }
 if(!$Open){Fill $idle 0 $disable 8}
 [pscustomobject]@{C=$ck.ToArray();D=$dt.ToArray();A=$cs.ToArray()}
}
foreach($mode in 0..3){foreach($pol in $false,$true){foreach($lsb in $false,$true){
 $s=New-TestSpi $mode -HighActive:$pol -MsbOff:$lsb
 $events=@(Read-Ds213Spi $s.C $s.D $s.A $mode 80 165 -ActiveHigh:$pol -LsbFirst:$lsb)
 if(($events.Status -join ',') -cne 'SpiFrame,Byte,Byte' -or ($events.Where({$_.Status -eq 'Byte'}).Byte -join ',') -cne '150,45'){throw "SPI mode $mode active-high $pol lsb $lsb values=$($s.A[0]),$($s.A[175]),$($s.A[-1]) events=$($events | ConvertTo-Json -Compress)"}
 if($events[1].Start -ge 208 -or $events[1].End -lt 208){throw 'First byte must cross the 208-sample USB page'}
}}}
$s=New-TestSpi -Bits 15
if((Read-Ds213Spi $s.C $s.D $s.A 0 80 165).Status -ne 'SpiIncomplete'){throw 'Partial transfer returned bytes'}
$s=New-TestSpi -Open
if((Read-Ds213Spi $s.C $s.D $s.A 0 80 165).Status -ne 'SpiOpen'){throw 'Open transfer returned bytes'}
$s=New-TestSpi
if((Read-Ds213Spi $s.C[175..($s.C.Count-1)] $s.D[175..($s.D.Count-1)] $s.A[175..($s.A.Count-1)] 0 80 165).Status -ne 'SpiNoFrame'){throw 'Start before recording was not refused'}
$edge=182;$s.D[$edge]=1-$s.D[$edge]
if((Read-Ds213Spi $s.C $s.D $s.A 0 80 165).Status -ne 'SpiAmbiguous'){throw 'Simultaneous data transition was not refused'}
$s=New-TestSpi
try{$null=Read-Ds213Spi $s.C $s.D $s.A 0 80 82;throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}
$base=Join-Path ([IO.Path]::GetTempPath()) ('DS213-spi-'+[guid]::NewGuid().ToString('N')+'.ds213rec')
$r=[ordered]@{
 Format='ds213.raw-mixed.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1
 Count=$s.A.Length;TimebaseIndex=12;RangeA=6;CouplingA=1;RangeB=6;CouplingB=2;PositionA=95;PositionB=95
 A=$s.A;B=[byte[]]::new($s.A.Length);C=$s.C;D=$s.D
}
try{
 Export-Ds213Recording $r $base
 $p=Join-Path $PSScriptRoot '../DS213-Decode.ps1'
 $j=(& pwsh -NoLogo -NoProfile -File $p -Path $base -Protocol Spi8 -SelectLow 80 -SelectHigh 165)|ConvertFrom-Json
 if($LASTEXITCODE -or ($j.Events.Where({$_.Status -eq 'Byte'}).Byte -join ',') -cne '150,45'){throw 'SPI CLI roundtrip'}
 $env:DS213_TEST_SPI_FIXTURE='1'
 & pwsh -NoLogo -NoProfile -STA -File (Join-Path $PSScriptRoot '../DS213-Analyse.ps1') -Path $base -SelfTest
 if($LASTEXITCODE){throw 'SPI WPF test failed'}
}finally{[IO.File]::Delete($base); Remove-Item Env:\DS213_TEST_SPI_FIXTURE -ErrorAction SilentlyContinue}
'DS213_SPI_ALL_MODES_POLARITIES_BIT_ORDERS_AND_REJECTIONS_OK'
