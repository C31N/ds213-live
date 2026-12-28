$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'DS213-Recording.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-decode-options-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($dir)
$count=0;$failed=[Collections.Generic.List[string]]::new();$owned=[Collections.Generic.List[string]]::new()
function Check([bool]$ok,[string]$name){$script:count++;if(!$ok){$script:failed.Add($name);Write-Host "FAIL $name"}else{Write-Host "PASS $name"}}
function NewPath([string]$name){$f=Join-Path $dir $name;$owned.Add($f);return $f}
try{
 $file=NewPath 'uart.ds213rec';$bits=[byte[]]@(foreach($symbol in @(1,1,0,1,0,1,0,1,0,1,0,1,1)){for($i=0;$i -lt 8;$i++){[byte]$symbol}})
 $n=$bits.Count;$rec=ConvertTo-Ds213Recording @{Format='ds213.raw-mixed.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=$n;TimebaseIndex=0;RangeA=4;RangeB=4;CouplingA=1;CouplingB=1;PositionA=100;PositionB=100;A=[byte[]]::new($n);B=[byte[]]::new($n);C=$bits;D=$bits}
 Export-Ds213Recording $rec $file;$hash=(Get-FileHash $file -Algorithm SHA256).Hash
 $shell=Join-Path $PSHOME 'pwsh.exe';$cli=Join-Path $root 'DS213-Decode.ps1';$prefix=@('-NoLogo','-NoProfile','-NonInteractive','-File',$cli,'-Path',$file,'-Channel','C')
 $bad=@(
  @{Name='legacy UART inversion';Protocol='Uart8N1';Args=@('-SamplesPerBit','8','-Invert');Export=$true},
  @{Name='legacy UART parity';Protocol='Uart8N1';Args=@('-SamplesPerBit','8','-Parity','Odd');Export=$true},
  @{Name='legacy UART sample rate';Protocol='Uart8N1';Args=@('-SamplesPerBit','8','-SampleRateHz','8000');Export=$true},
  @{Name='legacy UART baud';Protocol='Uart8N1';Args=@('-SamplesPerBit','8','-Baud','1000');Export=$true},
  @{Name='modern digital ADC threshold';Protocol='Uart';Args=@('-SamplesPerBit','8','-AnalogLow','100');Export=$true},
  @{Name='modern UART SPI mode';Protocol='Uart';Args=@('-SamplesPerBit','8','-SpiMode','2');Export=$true},
  @{Name='CAN parity';Protocol='Can';Args=@('-SamplesPerBit','8','-Parity','Even');Export=$false},
  @{Name='CAN gap';Protocol='Can';Args=@('-SamplesPerBit','8','-GapBits','7');Export=$false},
  @{Name='I2C samples per bit';Protocol='I2c7';Args=@('-SamplesPerBit','8');Export=$false},
  @{Name='SPI sample rate';Protocol='Spi8';Args=@('-SelectLow','80','-SelectHigh','165','-SampleRateHz','8000');Export=$false}
 )
 foreach($c in $bad){
  $argsForCase=@($prefix)+@('-Protocol',$c.Protocol)+@($c.Args);$dest=$null
  if($c.Export){$dest=NewPath ('bad-'+$count+'.csv');$argsForCase+=@('-CsvPath',$dest)}
  $out=@(& $shell @argsForCase 2>&1);$rc=$LASTEXITCODE
  Check ($rc -ne 0 -and (!$dest -or ![IO.File]::Exists($dest)) -and (($out -join "`n") -notmatch '"Events"\s*:')) $c.Name
 }
 foreach($protocol in 'Uart','Uart8N1'){
  $dest=NewPath ($protocol+'.csv');$out=@(& $shell @prefix -Protocol $protocol -SamplesPerBit 8 -CsvPath $dest -ErrorAction Stop 2>&1);$rc=$LASTEXITCODE
  $j=$null;try{$j=($out -join "`n")|ConvertFrom-Json}catch{}
  $rows=@();if([IO.File]::Exists($dest)){$rows=@(Import-Csv $dest)}
  Check ($rc -eq 0 -and $j.Events.Count -eq 1 -and $rows.Count -eq 1 -and $(if($protocol -eq 'Uart'){$j.Events[0].DataHex -eq '55' -and $rows[0].DataHex -eq '55'}else{$j.Events[0].Byte -eq 85 -and $rows[0].Byte -eq '85'})) ("valid $protocol CSV matches JSON and common -ErrorAction")
 }
 $out=@(& $shell @prefix -Protocol Uart -Baud 1000 -SampleRateHz 8000 2>&1);$rc=$LASTEXITCODE;$j=$null;try{$j=($out -join "`n")|ConvertFrom-Json}catch{}
 Check ($rc -eq 0 -and $j.SamplesPerBit -eq 8 -and $j.SampleRateHz -eq 8000 -and $j.Events[0].DataHex -eq '55') 'valid modern baud and rate'
 Check ((Get-FileHash $file -Algorithm SHA256).Hash -eq $hash) 'source unchanged'
 Write-Host "DS213_DECODE_OPTIONS_CHECKS=$count FAILED=$($failed.Count)"
 if($failed.Count){exit 1}
 'DS213_DECODE_OPTION_CONTRACT_14_CHECKS_OK'
}finally{foreach($p in $owned){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}};[IO.Directory]::Delete($dir)}