$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Recording.ps1')
. (Join-Path $PSScriptRoot '../DS213-Series.ps1')
$demo=New-Ds213DemoRecording
$series=[ordered]@{Format='ds213.window-series.v1';Source='demo';RequestedSlots=1;Entries=@([ordered]@{Slot=1;Status='captured';Capture=$demo})}
$base=Join-Path ([IO.Path]::GetTempPath()) ('ds213-json-'+[guid]::NewGuid().ToString('N'))
$rec=$base+'.ds213rec';$ser=$base+'.ds213series'
$ok=0;$bad=0
function Check-Rejected([string]$Path,[string]$Json,[scriptblock]$Importer,[string]$Label){
 [IO.File]::WriteAllText($Path,$Json)
 try{$null=& $Importer $Path;Write-Host "FAIL $Label accepted";$script:bad++}
 catch{Write-Host "PASS $Label rejected";$script:ok++}
}
try{
 Export-Ds213Recording $demo $rec;Export-Ds213Series $series $ser
 $raw=[IO.File]::ReadAllText($rec);$multi=[IO.File]::ReadAllText($ser)
 if((Import-Ds213Recording $rec).Count -ne $demo.Count){throw 'Normal capture roundtrip'}
 if((Import-Ds213Series $ser).Entries[0].Capture.Count -ne $demo.Count){throw 'Normal series roundtrip'}
 $ok+=2
 Check-Rejected $rec ($raw.Replace('"Origin":"demo"','"Origin":"device-window","Origin":"demo"')) {param($p) Import-Ds213Recording $p} 'duplicate origin'
 Check-Rejected $rec ($raw.Replace('"Count":353','"Count":16,"Count":353')) {param($p) Import-Ds213Recording $p} 'duplicate count'
 Check-Rejected $rec ($raw.Replace('"Origin":"demo"','"\u004frigin":"device-window","Origin":"demo"')) {param($p) Import-Ds213Recording $p} 'escaped duplicate'
 Check-Rejected $rec ($raw.Replace('"Origin":"demo"','"origin":"device-window","Origin":"demo"')) {param($p) Import-Ds213Recording $p} 'case duplicate'
 Check-Rejected $ser ($multi.Replace('"Status":"captured"','"Status":"not-read","Status":"captured"')) {param($p) Import-Ds213Series $p} 'nested status duplicate'
 Check-Rejected $ser ($multi.Replace('"Origin":"demo"','"Origin":"device-window","Origin":"demo"')) {param($p) Import-Ds213Series $p} 'nested source duplicate'
 Check-Rejected $ser ($multi.Replace('"RequestedSlots":1','"RequestedSlots":5,"RequestedSlots":1')) {param($p) Import-Ds213Series $p} 'series header duplicate'
}finally{[IO.File]::Delete($rec);[IO.File]::Delete($ser)}
"JSON_UNAMBIGUOUS $ok passed, $bad failed"
if($bad){exit 1}
'DS213_UNAMBIGUOUS_JSON_9_CHECKS_OK'
