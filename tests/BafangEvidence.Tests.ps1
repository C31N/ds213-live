$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-BafangCan.ps1')
$script:bad=0; $script:count=0
function Check($condition,[string]$name){$script:count++;if(!$condition){$script:bad++;"FAIL $name"}else{"PASS $name"}}
function Event { [pscustomobject]@{Valid=$true;Extended=$true;Remote=$false;CrcOk=$true;Ack=$true;Identifier=[int]0x02F83201;IdentifierHex='02F83201';Dlc=8;PayloadLength=8;Start=100;TimeSeconds=0.25;DataHex='C4 09 E8 03 E2 14 32 3C'} }
$valid=Event
$r=Get-Ds213BafangCanTelemetry @($valid)
Check ($r.DecodedCount -eq 1 -and $r.Rows[0].Telemetry.VoltageV -eq 53.46) 'normal typed observed frame'
$x=Event;$x.Dlc=15;$r=Get-Ds213BafangCanTelemetry @($x)
Check ($r.DecodedCount -eq 0 -and $r.CandidateCount -eq 1 -and $r.CandidateRows[0].HypotheticalTelemetry.VoltageV -eq 53.46) 'raw high DLC stays hypothesis'
foreach($case in @(
 @('Valid','true'),@('Extended',1),@('Remote','False'),@('CrcOk','true'),@('Ack',1),
 @('Dlc','8'),@('Dlc',8.1),@('PayloadLength','8'),@('PayloadLength',8.1),
 @('Identifier','49820161'),@('IdentifierHex','02F83200'),@('Start',-1),@('Start',3.3),
 @('TimeSeconds',([double]::NaN)),@('TimeSeconds',-0.1),@('TimeSeconds','0.25'),
 @('DataHex',@('C4 09 E8 03 E2 14 32 3C'))
)){
 $x=Event;$x.($case[0])=$case[1];$r=$null
 try{$r=Get-Ds213BafangCanTelemetry @($x);Check ($r.DecodedCount -eq 0 -and $r.CandidateCount -eq 0) ('malformed '+$case[0]+' '+$case[1].GetType().Name)}catch{Check $false ('malformed '+$case[0]+' must be skipped, not throw')}
}
$other=Event;$other.Identifier=0x123;$other.IdentifierHex='00000123'
$high=Event;$high.Dlc=15
$invalid=Event;$invalid.Valid=$false
$r=Get-Ds213BafangCanTelemetry @($valid,$high,$other,$invalid)
Check ($r.TotalFrameCount -eq 4 -and $r.DecodedCount -eq 1 -and $r.CandidateCount -eq 1 -and $r.UnclassifiedFrameCount -eq 2 -and $r.OtherFrameCount -eq 3) 'complete mutually exclusive coverage (old OtherFrameCount retained)'
$x=Event;$x.TimeSeconds=$null;$r=Get-Ds213BafangCanTelemetry @($x)
Check ($r.DecodedCount -eq 1 -and $null -eq $r.Rows[0].TimeSeconds) 'unknown time retained as absent'
if($script:bad -gt 0){throw "$script:bad/$script:count checks failed"}
"DS213_BAFANG_EVIDENCE_${script:count}_CHECKS_OK"