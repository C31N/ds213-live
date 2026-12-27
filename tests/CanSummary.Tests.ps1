$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Protocol.ps1')
$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'SerialCan.Tests.ps1'),[ref]$null,[ref]$null)
foreach($name in 'Samples','Bits','CRC','WireCan','Wrap'){
 $fn=$ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
 if(!$fn){throw "Missing independent fixture function $name"}
 . ([scriptblock]::Create($fn.Extent.Text))
}
function Assert($ok,$msg){if(!$ok){throw $msg}}
# One CRC error and one NoAck under the same ID between valid frames,
# followed by a separate tentative ID with no confirmed transmission.
$bits=Wrap ((WireCan 0x123 @(0x10))+(WireCan 0x123 @(0x10) -BadCrc)+(WireCan 0x123 @(0x10) -NoAck)+(WireCan 0x123 @(0x10))+(WireCan 0x124 @(0x20) -BadCrc))
$events=@(Read-Ds213Can (Samples $bits 8) 8 -SampleRateHz 4000000)
Assert ($events.Count -eq 5) 'fixture frame count'
Assert (($events.Status -join ',') -eq 'Frame,CrcError,NoAck,Frame,CrcError') 'fixture actual decoder status'
$r=@(Get-Ds213CanSummary $events)
$good=$r|Where-Object IdentifierHex -eq '123';$only=$r|Where-Object IdentifierHex -eq '124'
Assert ($good.Frames -eq 4 -and $good.Valid -eq 2) 'observed counts changed'
Assert ($good.Unconfirmed -eq 2 -and $good.NoAck -eq 1 -and $good.CrcError -eq 1) 'unconfirmed counters missing'
Assert ($good.MinIntervalSamples -lt ($events[3].Start-$events[0].Start)) 'observed intervals not preserved'
Assert ($good.ConfirmedMinIntervalSamples -eq ($events[3].Start-$events[0].Start)) 'confirmed interval wrong'
Assert ($good.ConfirmedMaxIntervalSamples -eq $good.ConfirmedMinIntervalSamples) 'confirmed max interval wrong'
Assert ($good.ConfirmedFirstSample -eq $events[0].Start -and $good.ConfirmedLastSample -eq $events[3].Start) 'confirmed extent wrong'
Assert ($only.Valid -eq 0 -and $only.Unconfirmed -eq 1) 'tentative-only identifier lost'
Assert ($null -eq $only.ConfirmedFirstSample -and $null -eq $only.ConfirmedLastSample -and $null -eq $only.ConfirmedMinIntervalSamples) 'tentative-only id claims evidence'
Assert ($good.IntervalBasis -eq 'observed-decoded-headers-including-unconfirmed' -and $good.ConfirmedIntervalBasis -eq 'fully-valid-observed-frames-not-proven-period') 'basis missing'
# Retain a unique ID/header group even if no valid frame and do not invent a period on singleton.
$singleton=@(Get-Ds213CanSummary @($events[0]))[0]
Assert ($singleton.Valid -eq 1 -and $null -eq $singleton.ConfirmedMinIntervalSamples -and $singleton.ConfirmedFirstSample -eq $singleton.ConfirmedLastSample) 'singleton interval invented'
Assert (@(Get-Ds213CanSummary @()).Count -eq 0) 'empty fabricated group'
# Verify the actual CLI JSON path rather than just the helper.
$dir=Join-Path ([IO.Path]::GetTempPath()) ('DS213-can-summary-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($dir)|Out-Null
$csv=Join-Path $dir 'can.csv'
try{
 $wave=Samples $bits 8
 $writer=[IO.StreamWriter]::new($csv,$false,[Text.UTF8Encoding]::new($false))
 try{$writer.WriteLine('sample_index,c_logic,d_logic');for($i=0;$i -lt $wave.Count;$i++){$writer.WriteLine("$i,$($wave[$i]),1")}}finally{$writer.Dispose()}
 $raw=& pwsh -NoLogo -NoProfile -File (Join-Path $PSScriptRoot '../DS213-Decode.ps1') -Path $csv -Protocol Can -Channel C -SamplesPerBit 8
 if($LASTEXITCODE){throw 'CLI decode failed'}
 $report=$raw|ConvertFrom-Json
 $r=$report.Summary|Where-Object IdentifierHex -eq '123'
 Assert ($r.Valid -eq 2 -and $r.Unconfirmed -eq 2 -and $r.ConfirmedMinIntervalSamples -eq $good.ConfirmedMinIntervalSamples) 'CLI summary mismatch'
 Assert ($report.Events.Count -eq 5) 'CLI lost raw errors'
}finally{if([IO.File]::Exists($csv)){[IO.File]::Delete($csv)};[IO.Directory]::Delete($dir)}
'DS213_CAN_SUMMARY_12_CHECKS_OK'
'DS213_CAN_SUMMARY_CLI_OK' 
