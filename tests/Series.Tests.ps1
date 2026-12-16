$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
. (Join-Path $PSScriptRoot '../DS213-Series.ps1')
$demo=New-Ds213DemoRecording
$short=ConvertTo-Ds213Recording $demo
$short.Count=60;$short.Publication=7
$short.A=[byte[]]$short.A[0..59];$short.B=[byte[]]$short.B[0..59]
$rows=@(
    [pscustomobject]@{Slot=1;Status='captured';Capture=$demo},
    [pscustomobject]@{Slot=2;Status='same-publication';Capture=$null},
    [pscustomobject]@{Slot=3;Status='captured';Capture=$short}
)
$set=[ordered]@{Format='ds213.window-series.v1';Source='demo';RequestedSlots=5;Entries=$rows}
$base=Join-Path $env:TEMP ('DS213-series-test-'+[guid]::NewGuid().ToString('N'))
$paths=@(($base+'.ds213series'),($base+'a.ds213rec'),($base+'b.ds213rec'))
try{
    Export-Ds213Series $set $paths[0]
    $r=Import-Ds213Series $paths[0]
    if($r.Entries.Count -ne 3 -or $r.RequestedSlots -ne 5 -or $r.Entries[0].Capture.Count -ne 353 -or $r.Entries[2].Capture.Count -ne 60 -or $r.Entries[0].Capture.A[139] -ne 255 -or $r.Entries[1].Capture){throw 'Series changed the data, order or gap'}
    $demo.ReceivedUtc='2026-01-03T03:04:05.0000000Z'; $short.ReceivedUtc='2026-01-02T03:04:05.0000000Z'
    Export-Ds213Recording $demo $paths[1]; Export-Ds213Recording $short $paths[2]
    $files=New-Ds213SeriesFromFiles $paths[1..2]
    if($files.Source -ne 'files' -or $files.Entries[0].Capture.Count -ne 60 -or $files.Entries[1].Capture.Count -ne 353){throw 'Selected files not sorted as documented'}
    $r.Entries[1].Capture=$demo
    try{$null=ConvertTo-Ds213Series $r;throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}
    $r.Entries[1].Capture=$null;$r.Entries[2].Slot=4
    try{$null=ConvertTo-Ds213Series $r;throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}
    $r.Entries[2].Slot=3;$r.Source='device-window'
    try{$null=ConvertTo-Ds213Series $r;throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}
    [IO.File]::WriteAllText($paths[0],(' '*524289))
    try{$null=Import-Ds213Series $paths[0];throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}
}finally{foreach($p in $paths){[IO.File]::Delete($p)}}
'DS213_SERIES_FORMAT_OK'
