$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'DS213-Recording.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-i2c-tail-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($dir)
$owned=[Collections.Generic.List[string]]::new();$count=0;$failed=0
function P([byte]$clock,[byte]$data){for($i=0;$i -lt 2;$i++){$script:c.Add($clock);$script:d.Add($data)}}
function Begin-I {$script:c=[Collections.Generic.List[byte]]::new();$script:d=[Collections.Generic.List[byte]]::new();P 1 1;P 0 1;P 1 1;P 1 0}
function Bit-I([byte]$bit){P 0 $script:d[-1];P 0 $bit;$script:lastRise=$script:c.Count;P 1 $bit;P 0 $bit}
function Byte-I([int]$value,[int]$ack){for($i=7;$i -ge 0;$i--){Bit-I (($value -shr $i) -band 1)};Bit-I $ack}
function Stop-I {P 0 0;P 1 0;P 1 1}
function Check([string]$name,[string]$expect,[Nullable[int]]$anchor=$null){
 $script:count++;$rec=Join-Path $dir "$count.ds213rec";$csv=Join-Path $dir "$count.csv";$owned.Add($rec);$owned.Add($csv)
 $n=$script:c.Count
 try {
  Export-Ds213Recording ([ordered]@{Format='ds213.raw-mixed.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=$n;TimebaseIndex=12;RangeA=6;CouplingA=1;RangeB=6;CouplingB=1;PositionA=95;PositionB=95;A=[byte[]]::new($n);B=[byte[]]::new($n);C=$script:c.ToArray();D=$script:d.ToArray()}) $rec
  $hash=(Get-FileHash $rec).Hash
  $j=(& (Join-Path $root 'DS213-Decode.ps1') -Path $rec -Protocol I2c7 -Channel C -CsvPath $csv)|ConvertFrom-Json
  $rows=@(Import-Csv $csv)
  if(($j.Events.Status -join ',') -cne $expect -or ($rows.Status -join ',') -cne $expect){throw ('Got '+($j.Events.Status -join ','))}
  if($null -ne $anchor){$e=@($j.Events|Where-Object Status -eq 'Partial');$ce=@($rows|Where-Object Status -eq 'Partial');if($e.Count -ne 1 -or $e[0].Start -ne $anchor -or $null -ne $e[0].Byte -or $null -ne $e[0].Ack -or $ce.Count -ne 1 -or [int]$ce[0].Start -ne $anchor -or $ce[0].Byte -ne '' -or $ce[0].Ack -ne ''){throw 'Wrong partial-byte evidence or invented content'}}
  if((Get-FileHash $rec).Hash -ne $hash){throw 'Source changed'}
  Write-Host "PASS $name"
 }catch{$script:failed++;Write-Host "FAIL $name $($_.Exception.Message)"}
}
try {
 Begin-I;Bit-I 1;$start=$lastRise;Bit-I 0;Bit-I 1;Check 'open partial address' 'Start,Partial,Open' $start
 Begin-I;Byte-I 0xA0 0;Bit-I 1;$start=$lastRise;Bit-I 0;Check 'open partial data byte' 'Start,Address,Partial,Open' $start
 Begin-I;Byte-I 0xA0 0;for($i=0;$i -lt 8;$i++){Bit-I ($i -band 1);if($i -eq 0){$start=$lastRise}};Check 'eight data bits without observed ACK' 'Start,Address,Partial,Open' $start
 Begin-I;Byte-I 0xF4 0;Bit-I 1;Bit-I 0;Check 'open incomplete ten-bit address remains distinct' 'Start,Address10Header,Address10Incomplete,Open'
 Begin-I;Byte-I 0xA0 0;Check 'byte complete and bus left open' 'Start,Address,Open'
 Begin-I;Byte-I 0xA0 0;Bit-I 1;$start=$lastRise;Bit-I 0;Stop-I;Check 'existing stopped partial byte' 'Start,Address,Partial,Stop' $start
 Begin-I;Byte-I 0xA0 0;Byte-I 0x55 0;Stop-I;Check 'complete transfer unchanged' 'Start,Address,Byte,Stop'
 Write-Host "DS213_I2C_TAIL_PARTIAL_CHECKS=$count FAILED=$failed"
 if($failed){exit 1}
 'DS213_I2C_TAIL_PARTIAL_7_CHECKS_OK'
}finally{foreach($p in $owned){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}};[IO.Directory]::Delete($dir,$false)}
