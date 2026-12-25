$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Logic.ps1')
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
function Assert($condition,[string]$message){if(!$condition){throw $message}}
function Wire([int]$value,[bool]$bad=$false){@(0;for($k=0;$k -lt 8;$k++){($value -shr $k) -band 1};[int](!$bad))}
function Wave([int[]]$symbols,[double]$spb){[byte[]]@(for($i=0;$i -lt [Math]::Floor($symbols.Count*$spb);$i++){[byte]$symbols[[int][Math]::Floor($i/$spb)]})}
$errors=[Collections.Generic.List[string]]::new()
foreach($spb in 8,10.8,12){
 try{
  $wave=Wave (@(1,1)+(Wire 0x15 $true)+(@(1)*14)+(Wire 0xA5)+@(1,1)) $spb
  $e=@(Read-Ds213Uart8N1 $wave $spb)
  Assert ($e.Count -eq 2 -and $e[0].Status -eq 'FramingError' -and $null -eq $e[0].Byte -and $e[1].Status -eq 'Byte' -and $e[1].Byte -eq 0xA5) "Legacy recovery spb=$spb"
  Assert (($e[1].PSObject.Properties.Name -join ',') -ceq 'Start,Status,Byte') 'Legacy shape changed'
 }catch{$errors.Add($_.Exception.Message)}
}
try{
 $e=@(Read-Ds213Uart8N1 (Wave (@(1,1)+(Wire 0x15 $true)+@(1,1)+(Wire 0xA5)+@(1,1)) 8) 8)
 Assert ($e.Count -eq 1 -and $e[0].Status -eq 'FramingError' -and $null -eq $e[0].Byte) 'No early false recovery'
}catch{$errors.Add($_.Exception.Message)}
try{
 $e=@(Read-Ds213Uart8N1 ([byte[]]@(1)) 8);Assert ($e.Count -eq 0) 'Short legacy window contract'
 $e=@(Read-Ds213Uart8N1 ([byte[]]@()) 8);Assert ($e.Count -eq 0) 'Empty legacy window contract'
 foreach($bad in 7.9,513,[double]::NaN){$passed=$false;try{Read-Ds213Uart8N1 ([byte[]]@(1,0)) $bad|Out-Null;$passed=$true}catch{};Assert (!$passed) 'Legacy bounds changed'}
}catch{$errors.Add($_.Exception.Message)}
try{
 [byte[]]$wave=Wave (@(1,1)+(Wire 0x15 $true)+(@(1)*14)+(Wire 0xA5)+@(1,1)) 8
 $n=$wave.Count;$rec=ConvertTo-Ds213Recording @{Format='ds213.raw-mixed.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=$n;TimebaseIndex=0;RangeA=4;RangeB=4;CouplingA=1;CouplingB=1;PositionA=100;PositionB=100;A=[byte[]]::new($n);B=[byte[]]::new($n);C=$wave;D=$wave}
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-legacy-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($dir)|Out-Null
 try{
  $file=Join-Path $dir 'fixture.ds213rec';Export-Ds213Recording $rec $file
  foreach($channel in 'C','D'){
   $csv=Join-Path $dir ($channel+'.csv')
   $raw=& pwsh -NoLogo -NoProfile -File (Join-Path $PSScriptRoot '../DS213-Decode.ps1') -Path $file -Protocol Uart8N1 -Channel $channel -SamplesPerBit 8 -CsvPath $csv
   Assert ($LASTEXITCODE -eq 0) "Legacy CLI exit $channel"
   $data=($raw -join "`n") | ConvertFrom-Json;$rows=@(Import-Csv $csv)
   Assert ($data.Events.Count -eq 2 -and $data.Events[0].Status -eq 'FramingError' -and $data.Events[1].Byte -eq 165 -and $rows.Count -eq 2 -and $rows[1].Byte -eq '165') "Legacy CLI recovery $channel"
  }
  $old=$env:DS213_TEST_LEGACY_UART_FIXTURE
  try{
   $env:DS213_TEST_LEGACY_UART_FIXTURE='1'
   $gui=@(& pwsh -NoLogo -NoProfile -STA -File (Join-Path $PSScriptRoot '../DS213-Analyse.ps1') -Path $file -SelfTest)
   Assert ($LASTEXITCODE -eq 0 -and $gui -contains 'DS213_LEGACY_UART_GUI_OK' -and $gui -contains 'DS213_MIXED_ANALYSE_SELFTEST_OK') 'Legacy GUI recovery'
  }finally{$env:DS213_TEST_LEGACY_UART_FIXTURE=$old}
 } finally {foreach($name in 'fixture.ds213rec','C.csv','D.csv'){[IO.File]::Delete((Join-Path $dir $name))};[IO.Directory]::Delete($dir)}
}catch{$errors.Add($_.Exception.Message)}
if($errors.Count){$errors|ForEach-Object{Write-Host "FAIL: $_"};throw "$($errors.Count) legacy recovery suites failed"}
Write-Host 'DS213_LEGACY_UART_RECOVERY_OK'
