$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\DS213-Recording.ps1')
function Check-Period([byte[]]$x,[string]$status,$target=$null){
    $p=Get-Ds213PeriodHint $x 0 ($x.Count-1)
    if($p.Status -ne $status -or $p.Samples -ne $target){throw "Expected $status/$target, got $($p.Status)/$($p.Samples)"}
}
Check-Period (0..95|ForEach-Object { if($_ %12 -lt 6){20}else{80} }) Candidate 12
Check-Period (0..95|ForEach-Object { if($_ %6 -lt 3){20}else{80} }) Coarse
Check-Period (0..95|ForEach-Object { if($_ -eq 40){200}else{20} }) LowContrast
Check-Period (0..95|ForEach-Object { 90 }) LowContrast
Check-Period (0..95|ForEach-Object { if($_ -ge 35 -and $_ -lt 52){110}else{20} }) FewCycles
Check-Period (0..95|ForEach-Object { if($_ %12 -lt 6){0}else{250} }) AtLimit
Check-Period (0..95|ForEach-Object { if(($_ -lt 48 -and $_ %12 -lt 6) -or ($_ -ge 48 -and ($_-48) %20 -lt 10)){20}else{80} }) Irregular
$d=New-Ds213DemoRecording
$p=Get-Ds213PeriodHint $d.A 0 352
if($p.Status -ne 'Candidate' -or $p.Samples -ne 52){throw 'Isolated outlier distorted the demo'}
$p=Get-Ds213PeriodHint $d.A 15 34
if($p.Status -ne 'FewCycles' -or $null -ne $p.Samples){throw 'Cursor selection uses data outside its bounds'}
'DS213_PERIOD_HINT_OK'
