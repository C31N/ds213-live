$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Logic.ps1')
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
function Reset-Capture {$script:c=[Collections.Generic.List[byte]]::new();$script:d=[Collections.Generic.List[byte]]::new(); P 1 1}
function P([byte]$clock,[byte]$data){for($i=0;$i -lt 2;$i++){$script:c.Add($clock);$script:d.Add($data)}}
function Start-I {P 0 1;P 1 1;P 1 0}
function Stop-I {P 0 0;P 1 0;P 1 1}
function Bit-I([byte]$bit){P 0 $script:d[-1];P 0 $bit;P 1 $bit;P 0 $bit}
function Byte-I([int]$value,[int]$ack){for($i=7;$i -ge 0;$i--){Bit-I (($value -shr $i) -band 1)};Bit-I $ack}
function Decode-I {@(Read-Ds213I2c7 $script:c.ToArray() $script:d.ToArray())}
function Has-Status($e,$expected){if(($e.Status -join ',') -cne $expected){throw ('Got '+($e.Status -join ','))}}
$checks=0;$failed=0
function Check($name,[scriptblock]$body){try{&$body;$script:checks++;Write-Host "PASS $name"}catch{$script:failed++;Write-Host "FAIL $name $($_.Exception.Message)"}}
Check 'seven-bit explicit address' {Reset-Capture;Start-I;Byte-I 0xA1 0;Byte-I 0x4C 1;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address,Byte,Stop';if($e[1].Address -ne 0x50 -or $e[1].AddressBits -ne 7 -or $e[1].Direction -cne 'Read' -or $e[1].Byte -ne 0xA1){throw '7-bit fields wrong'}}
Check 'ten-bit write' {Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 0;Byte-I 0x9A 0;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Header,Address10,Byte,Stop';if($e[1].Address -ne $null -or $e[2].Address -ne 0x255 -or $e[2].Direction -cne 'Write' -or $e[2].Byte -ne 0x55 -or $e[3].Byte -ne 0x9A){throw 'Address or bytes wrong'}}
Check 'ten-bit repeated read' {Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 0;Start-I;Byte-I 0xF5 0;Byte-I 0x7C 1;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Header,Address10,Restart,Address10Read,Byte,Stop';if($e[4].Address -ne 0x255 -or $e[4].Direction -cne 'Read' -or $e[5].Byte -ne 0x7C){throw 'Repeated read address wrong'}}
Check 'unresolved read prefix' {Reset-Capture;Start-I;Byte-I 0xF5 0;Byte-I 0x19 1;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Unresolved,UnaddressedByte,Stop';if($null -ne $e[1].Address -or $e[2].Byte -ne 0x19){throw 'Unresolved prefix guessed'}}
Check 'mismatched high bits' {Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 0;Start-I;Byte-I 0xF7 0;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Header,Address10,Restart,Address10Unresolved,Stop';if($null -ne $e[4].Address){throw 'High bits guessed'}}
Check 'prefix NACK' {Reset-Capture;Start-I;Byte-I 0xF4 1;Byte-I 0x55 0;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Header,UnaddressedByte,Stop';if($e[1].Ack -ne $false -or $null -ne $e[2].Address){throw 'NACK ignored'}}
Check 'second address NACK' {Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 1;Start-I;Byte-I 0xF5 0;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Header,Address10,Restart,Address10Unresolved,Stop';if($e[2].Ack -ne $false -or $e[2].Address -ne 0x255 -or $null -ne $e[4].Address){throw 'NACK address reused'}}
Check 'STOP clears address' {Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 0;Stop-I;Start-I;Byte-I 0xF5 0;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Header,Address10,Stop,Start,Address10Unresolved,Stop';if($null -ne $e[5].Address){throw 'Old address leaked'}}
Check 'incomplete second address' {Reset-Capture;Start-I;Byte-I 0xF4 0;Bit-I 0;Bit-I 1;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Header,Address10Incomplete,Stop';if($null -ne $e[2].Address){throw 'Partial address guessed'}}
Check 'capture ends after header' {Reset-Capture;Start-I;Byte-I 0xF4 0;$e=Decode-I;Has-Status $e 'Start,Address10Header,Address10Incomplete,Open';if($null -ne $e[2].Address){throw 'Open address guessed'}}
Check '7-bit address zero' {Reset-Capture;Start-I;Byte-I 0x00 0;Stop-I;$e=Decode-I;if($e[1].Address -ne 0 -or $null -eq $e[1].Address){throw 'Address zero missing'}}
Check 'stable CSV schema all rows' {Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 0;Stop-I;$e=Decode-I;$schema=$e[0].PSObject.Properties.Name -join ',';foreach($r in $e){if(($r.PSObject.Properties.Name -join ',') -cne $schema){throw 'Varying row schema'}};if($schema -cne 'Start,Status,Byte,Ack,AddressBits,Address,Direction'){throw "Schema $schema"}}
Check 'ordinary readdress invalidates 10-bit context' {Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 0;Start-I;Byte-I 0xA0 0;Start-I;Byte-I 0xF5 0;Stop-I;$e=Decode-I;Has-Status $e 'Start,Address10Header,Address10,Restart,Address,Restart,Address10Unresolved,Stop'}
Check 'ambiguous edge invalidates 10-bit context' {Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 0;P 1 1;Start-I;Byte-I 0xF5 0;Stop-I;$e=Decode-I;if($e.Status -notcontains 'Ambiguous' -or ($e | Where-Object Status -eq 'Address10Read')){throw 'Ambiguous edge kept context'}}
Check 'full zero 10-bit address' {Reset-Capture;Start-I;Byte-I 0xF0 0;Byte-I 0x00 0;Start-I;Byte-I 0xF1 0;Stop-I;$e=Decode-I;if($null -eq $e[2].Address -or $e[2].Address -ne 0 -or $e[4].Status -ne 'Address10Read' -or $null -eq $e[4].Address -or $e[4].Address -ne 0){throw 'Zero full address not resolved'}}
Check 'actual CLI JSON CSV and WPF decoder' {
 Reset-Capture;Start-I;Byte-I 0xF4 0;Byte-I 0x55 0;Start-I;Byte-I 0xF5 0;Byte-I 0x7C 1;Stop-I
 $folder=Join-Path ([IO.Path]::GetTempPath()) ('DS213-I2C-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($folder)>$null
 $rec=Join-Path $folder 'synthetic.ds213rec';$csv=Join-Path $folder 'events.csv';$n=$script:c.Count
 try{
  Export-Ds213Recording ([ordered]@{Format='ds213.raw-mixed.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=$n;TimebaseIndex=12;RangeA=6;CouplingA=1;RangeB=6;CouplingB=1;PositionA=95;PositionB=95;A=[byte[]]::new($n);B=[byte[]]::new($n);C=$script:c.ToArray();D=$script:d.ToArray()}) $rec
  $shell=Join-Path $PSHOME 'pwsh.exe'
  $j=(& $shell -NoLogo -NoProfile -File (Join-Path $PSScriptRoot '../DS213-Decode.ps1') -Path $rec -Protocol I2c7 -Channel C -CsvPath $csv)|ConvertFrom-Json
  if($LASTEXITCODE -or $j.Events[4].Address -ne 0x255 -or $j.Events[4].Direction -cne 'Read' -or $j.Events[5].Byte -ne 0x7C){throw 'CLI JSON wrong'}
  $rows=@(Import-Csv $csv);if($rows.Count -ne 7 -or $rows[4].Address -ne '597' -or $rows[4].Direction -cne 'Read' -or $rows[5].Byte -ne '124'){throw 'CLI CSV wrong'}
  $env:DS213_TEST_I2C_FIXTURE='1'
  $out=@(& $shell -NoLogo -NoProfile -STA -File (Join-Path $PSScriptRoot '../DS213-Analyse.ps1') -Path $rec -SelfTest)
  if($LASTEXITCODE -or $out -notcontains 'DS213_I2C_ADDRESS_GUI_OK'){throw 'WPF selftest wrong'}
  Write-Host 'DS213_I2C_ADDRESS_GUI_OK'
 }finally{Remove-Item Env:\DS213_TEST_I2C_FIXTURE -ErrorAction SilentlyContinue;[IO.File]::Delete($rec);[IO.File]::Delete($csv);[IO.Directory]::Delete($folder,$false)}
}
if($failed){throw "FAILED=$failed PASS=$checks"};Write-Host "DS213_I2C_ADDRESS_$($checks)_CHECKS_OK"
