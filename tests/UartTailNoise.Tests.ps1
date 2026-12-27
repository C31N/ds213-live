$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Protocol.ps1')
. (Join-Path $PSScriptRoot '../DS213-Logic.ps1')
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
function Wire([int]$value){@(0;for($i=0;$i -lt 8;$i++){($value -shr $i) -band 1};1)}
function Wave([int[]]$symbols,[double]$spb){[byte[]]@(for($i=0;$i -lt [Math]::Floor($symbols.Count*$spb);$i++){[byte]($symbols[[int][Math]::Floor($i/$spb)])})}
function Fixture([double]$spb,[string]$tail){
 [byte[]]$prefix=Wave (@(1,1)+(Wire 0xA5)+@(1,1)) $spb
 [int]$mid=[Math]::Floor(.5*$spb)
 $extra=switch($tail){
  'noise' {@(0)+(@(1)*($mid+2))}
  'start' {@(0)*($mid+3)}
  'unknown' {@(0)}
  'noiseThenStart' { @(0)+(@(1)*([int][Math]::Ceiling($spb)))+(@(0)*($mid+3)) }
 }
 [byte[]](@($prefix)+@($extra))
}
$script:pass=0;$script:fail=0
function Check([string]$name,[scriptblock]$run){try{&$run;$script:pass++;Write-Host "PASS $name"}catch{$script:fail++;Write-Host "FAIL $name -- $($_.Exception.Message)"}}
function Assert($condition,[string]$message){if(!$condition){throw $message}}
foreach($spb in 8,10.8,12){
 foreach($invert in $false,$true){
  foreach($tail in 'noise','start','unknown','noiseThenStart'){
   Check "modern ratio=$spb invert=$invert $tail" {
    [byte[]]$data=Fixture $spb $tail
    if($invert){for($i=0;$i -lt $data.Count;$i++){$data[$i]=$data[$i] -bxor 1}}
    $e=@(Read-Ds213Uart $data $spb -Invert:$invert)
    $expected=if($tail -eq 'noise'){'Frame'}else{'Frame,Partial'}
    Assert (($e.Status -join ',') -ceq $expected) "actual=$($e.Status -join ',') expected=$expected"
    Assert ($e[0].Valid -and $e[0].Value -eq 0xA5) 'confirmed byte lost'
    if($tail -ne 'noise'){Assert (!$e[-1].Valid -and $e[-1].EndExclusive -eq $data.Count -and $null -eq $e[-1].Value) 'partial evidence wrong'}
    if($tail -eq 'noiseThenStart'){Assert ($e[-1].Start -eq $data.Count-([int][Math]::Floor(.5*$spb)+3)) 'noise hid actual later start'}
   }
  }
 }
 Check "legacy ratio=$spb suppresses noise" {
  $e=@(Read-Ds213Uart8N1 (Fixture $spb 'noise') $spb)
  Assert ($e.Count -eq 1 -and $e[0].Status -ceq 'Byte' -and $e[0].Byte -eq 0xA5) "legacy actual=$($e.Status -join ',')"
 }
}
$dir=Join-Path ([IO.Path]::GetTempPath()) ('DS213-tail-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($dir)>$null
try{
 $file=Join-Path $dir 'fixture.ds213rec'
 [byte[]]$c=Fixture 8 'noise';[byte[]]$d=Fixture 8 'start'
 Assert ($c.Count -eq $d.Count) 'fixture length different'
 $n=$c.Count
 Export-Ds213Recording ([ordered]@{Format='ds213.raw-mixed.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=$n;TimebaseIndex=12;RangeA=6;CouplingA=1;RangeB=6;CouplingB=1;PositionA=95;PositionB=95;A=[byte[]]::new($n);B=[byte[]]::new($n);C=$c;D=$d}) $file
 foreach($mode in 'Uart','Uart8N1'){
  foreach($ch in 'C','D'){
   $csv=Join-Path $dir "$mode-$ch.csv"
   Check "actual CLI $mode/$ch JSON and CSV" {
    $out=& pwsh -NoLogo -NoProfile -File (Join-Path $PSScriptRoot '../DS213-Decode.ps1') -Path $file -Protocol $mode -Channel $ch -SamplesPerBit 8 -CsvPath $csv
    Assert ($LASTEXITCODE -eq 0) 'CLI failed'
    $j=($out -join "`n")|ConvertFrom-Json;$rows=@(Import-Csv $csv)
    $expected=if($mode -eq 'Uart'){'Frame'}else{'Byte'}
    if($ch -eq 'D'){$expected+=',Partial'}
    Assert (($j.Events.Status -join ',') -ceq $expected -and ($rows.Status -join ',') -ceq $expected) "JSON=$($j.Events.Status -join ',') CSV=$($rows.Status -join ',')"
   }
  }
 }
 Check 'actual CLI Both retains C noise suppression and D partial' {
  $csv=Join-Path $dir 'both.csv'
  $out=& pwsh -NoLogo -NoProfile -File (Join-Path $PSScriptRoot '../DS213-Decode.ps1') -Path $file -Protocol Uart -Channel Both -SamplesPerBit 8 -CsvPath $csv
  Assert ($LASTEXITCODE -eq 0) 'CLI failed'
  $j=($out -join "`n")|ConvertFrom-Json;$rows=@(Import-Csv $csv)
  Assert ((@($j.Events|Where-Object Channel -eq C).Status -join ',') -ceq 'Frame' -and (@($j.Events|Where-Object Channel -eq D).Status -join ',') -ceq 'Frame,Partial' -and $rows.Count -eq 3) 'Both stream incorrect'
 }
}finally{
 foreach($p in [IO.Directory]::GetFiles($dir)){[IO.File]::Delete($p)}
 [IO.Directory]::Delete($dir)
}
if($script:fail){throw "FAILED=$script:fail PASS=$script:pass"}
Write-Host "DS213_UART_TAIL_NOISE_$($script:pass)_CHECKS_OK"
