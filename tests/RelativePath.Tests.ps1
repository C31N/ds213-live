$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'DS213-Recording.ps1')
. (Join-Path $repo 'DS213-Series.ps1')
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('DS213-relative-'+[guid]::NewGuid().ToString('N'))
$actual=Join-Path $fixture 'provider [literal]';$wrong=Join-Path $fixture 'process'
[IO.Directory]::CreateDirectory($actual)|Out-Null;[IO.Directory]::CreateDirectory($wrong)|Out-Null
$oldProcess=[Environment]::CurrentDirectory;$oldLocation=Get-Location
$pass=0;$fail=0
function Check($name,[scriptblock]$body){try{& $body; $script:pass++;"PASS $name"}catch{$script:fail++;"FAIL $name $($_.Exception.Message)"}}
function Require($condition,$text){if(!$condition){throw $text}}
function In($folder,$name){Join-Path $folder $name}
$demo=New-Ds213DemoRecording;$demo.Publication=17
$other=New-Ds213DemoRecording;$other.Publication=99
$one=[ordered]@{Format='ds213.window-series.v1';Source='demo';RequestedSlots=1;Entries=@([pscustomobject]@{Slot=1;Status='captured';Capture=$demo})}
$two=[ordered]@{Format='ds213.window-series.v1';Source='demo';RequestedSlots=1;Entries=@([pscustomobject]@{Slot=1;Status='captured';Capture=$other})}
try{
 Export-Ds213Recording $demo (In $actual 'existing.ds213rec'); Export-Ds213Recording $other (In $wrong 'existing.ds213rec')
 Export-Ds213Series $one (In $actual 'existing.ds213series');Export-Ds213Series $two (In $wrong 'existing.ds213series')
 $bits=@(foreach($symbol in @(1,1,0,1,0,1,0,1,0,1,0,1,1)){for($i=0;$i -lt 8;$i++){[byte]$symbol}})
 [IO.File]::WriteAllLines((In $actual 'input.csv'),@('sample_index,c_logic,d_logic')+@(for($i=0;$i -lt $bits.Count;$i++){"$i,$($bits[$i]),1"}))
 Set-Location -LiteralPath $actual;[Environment]::CurrentDirectory=$wrong
 Check 'native recording input relative provider' { Require ((Import-Ds213Recording './existing.ds213rec').Publication -eq 17) 'read wrong directory' }
 Check 'native series input relative provider' { Require ((Import-Ds213Series './existing.ds213series').Entries[0].Capture.Publication -eq 17) 'read wrong directory' }
 Check 'recording export relative' { Export-Ds213Recording $demo './new.ds213rec';Require ([IO.File]::Exists((In $actual 'new.ds213rec')) -and ![IO.File]::Exists((In $wrong 'new.ds213rec'))) 'wrote wrong directory' }
 Check 'series export relative' { Export-Ds213Series $one './new.ds213series';Require ([IO.File]::Exists((In $actual 'new.ds213series')) -and ![IO.File]::Exists((In $wrong 'new.ds213series'))) 'wrote wrong directory' }
 Check 'actual VCD entry relative' { $null=& (In $repo 'DS213-ExportVcd.ps1') -Path './input.csv' -VcdPath './new.vcd' -SampleRateHz 8000;Require ([IO.File]::Exists((In $actual 'new.vcd')) -and ![IO.File]::Exists((In $wrong 'new.vcd'))) 'wrote wrong directory' }
 Check 'actual Decode CSV relative' { $j=& (In $repo 'DS213-Decode.ps1') -Path './input.csv' -Protocol Uart -SamplesPerBit 8 -SampleRateHz 8000 -CsvPath './decoded.csv';Require ([IO.File]::Exists((In $actual 'decoded.csv')) -and ![IO.File]::Exists((In $wrong 'decoded.csv'))) 'wrote wrong directory' }
 Check 'no clobber only actual relative destination' { $before=(Get-FileHash -LiteralPath (In $actual 'existing.ds213rec')).Hash; $otherHash=(Get-FileHash -LiteralPath (In $wrong 'existing.ds213rec')).Hash; $failed=$false;try{Export-Ds213Recording $demo './existing.ds213rec'}catch{$failed=$true}; Require ($failed -and (Get-FileHash -LiteralPath (In $actual 'existing.ds213rec')).Hash -eq $before -and (Get-FileHash -LiteralPath (In $wrong 'existing.ds213rec')).Hash -eq $otherHash) 'clobbered file' }
 Check 'non-filesystem location rejected' { Push-Location Env:;try{$failed=$false;try{Export-Ds213Recording $demo './nonfilesystem.ds213rec'}catch{$failed=$true};Require ($failed -and ![IO.File]::Exists((In $wrong 'nonfilesystem.ds213rec'))) 'unexpected write from provider'}finally{Pop-Location} }
 Check 'PSDrive alias preserves literal path' { New-PSDrive -Name Ds213TestDrive -PSProvider FileSystem -Root $actual -Scope Local | Out-Null;try{Export-Ds213Recording $demo 'Ds213TestDrive:\alias.ds213rec';Require ((Import-Ds213Recording 'Ds213TestDrive:\alias.ds213rec').Publication -eq 17 -and [IO.File]::Exists((In $actual 'alias.ds213rec'))) 'PSDrive alias not handled'}finally{Remove-PSDrive -Name Ds213TestDrive} }
 Check 'actual demo collector path and receipt' { $j=(& (In $repo 'DS213-Collect.ps1') -Path './demo.ds213series' -Count 1 -Demo | Out-String)|ConvertFrom-Json;Require ($j.Saved -and $j.Captured -eq 1 -and $j.Path -eq (In $actual 'demo.ds213series') -and ![IO.File]::Exists((In $wrong 'demo.ds213series'))) 'wrong demo collection path or receipt' }
 Check 'actual destination preexisting, wrong folder empty' { $full=In $actual 'sentinel.ds213rec';[IO.File]::WriteAllText($full,'sentinel');$failed=$false;try{Export-Ds213Recording $demo './sentinel.ds213rec'}catch{$failed=$true};Require ($failed -and [IO.File]::ReadAllText($full) -eq 'sentinel' -and ![IO.File]::Exists((In $wrong 'sentinel.ds213rec'))) 'no-clobber guard against wrong folder failed' }
 Check 'absolute write unaffected' { $full=In $actual 'absolute.ds213rec';Export-Ds213Recording $demo $full;Require ((Import-Ds213Recording $full).Publication -eq 17) 'absolute regression' }
}finally{[Environment]::CurrentDirectory=$oldProcess;Set-Location -LiteralPath $oldLocation.Path}
"DS213_RELATIVE_PATH_CHECKS $pass/$($pass+$fail) FIXTURE $fixture"
if($fail){exit 1}
'DS213_RELATIVE_PATH_12_CHECKS_OK'
