param([string]$Root=(Split-Path -Parent $PSScriptRoot))
$ErrorActionPreference='Stop'
. (Join-Path $Root 'DS213-Recording.ps1')
. (Join-Path $Root 'DS213-Series.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-scalar-meta-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($dir)
$owned=[Collections.Generic.List[string]]::new();$script:count=0;$script:failed=0
function PathFor([string]$ext){$p=Join-Path $dir ([guid]::NewGuid().ToString('N')+$ext);$owned.Add($p);$p}
function Fixture([bool]$mixed=$false){
 $r=[ordered]@{Format=if($mixed){'ds213.raw-mixed.v1'}else{'ds213.raw-pair.v1'};Origin='demo';ReceivedUtc='2026-04-03T02:01:00.0000000Z';Publication=7;Count=16;TimebaseIndex=12;RangeA=6;CouplingA=1;RangeB=6;CouplingB=1;PositionA=95;PositionB=95;A=[byte[]](0..15);B=[byte[]](16..31)}
 if($mixed){$r.C=[byte[]]@(for($i=0;$i -lt 16;$i++){$i%2});$r.D=[byte[]]@(for($i=0;$i -lt 16;$i++){($i+1)%2})}
 $r
}
function Series($capture){[ordered]@{Format='ds213.window-series.v1';Source='demo';RequestedSlots=1;Entries=@([ordered]@{Slot=1;Status='captured';Capture=$capture})}}
function Write-Json($obj,[string]$p){[IO.File]::WriteAllText($p,(ConvertTo-Json $obj -Depth 8 -Compress),[Text.UTF8Encoding]::new($false))}
function Reject([scriptblock]$cmd){$rejected=$false;try{&$cmd|Out-Null}catch{$rejected=$true};if(!$rejected){throw 'Malformed scalar metadata accepted'}}
function Check([string]$name,[scriptblock]$body){$script:count++;try{&$body;Write-Host "PASS $name"}catch{$script:failed++;Write-Host "FAIL $name $($_.Exception.Message)"}}
function ValidRec($r,[bool]$mixed){if($r.Format -isnot [string] -or $r.Origin -isnot [string] -or $r.Origin -cne 'demo' -or $r.Count -ne 16 -or $r.A[15] -ne 15 -or $r.B[0] -ne 16){throw 'Valid round trip changed'};if($mixed -and ($r.C.Count -ne 16 -or $r.D[0] -ne 1)){throw 'Mixed data lost'}}
try {
 foreach($mixed in $false,$true){
  Check "valid pair/mixed round trip $mixed" { $r=Fixture $mixed;$p=PathFor '.ds213rec';Export-Ds213Recording $r $p;$a=Import-Ds213Recording $p;ValidRec $a $mixed;if($a.Format -cne $r.Format){throw 'Format changed'} }
  foreach($field in 'Format','Origin'){
   Check "JSON import rejects singleton $field array; mixed=$mixed" { $r=Fixture $mixed;$r[$field]=@($r[$field]);$p=PathFor '.ds213rec';Write-Json $r $p;$hash=(Get-FileHash -LiteralPath $p).Hash;Reject {Import-Ds213Recording $p};if((Get-FileHash -LiteralPath $p).Hash -ne $hash){throw 'Source mutated'} }
   Check "recording export rejects singleton $field array; mixed=$mixed" { $r=Fixture $mixed;$r[$field]=@($r[$field]);$p=PathFor '.ds213rec';Reject {Export-Ds213Recording $r $p};if([IO.File]::Exists($p)){throw 'Rejected export published file'} }
  }
 }
 foreach($field in 'Format','Origin'){
  Check "nested series import rejects singleton $field array" { $r=Fixture $true;$r[$field]=@($r[$field]);$p=PathFor '.ds213series';Write-Json (Series $r) $p;Reject {Import-Ds213Series $p} }
  Check "nested series export rejects singleton $field array" { $r=Fixture $true;$r[$field]=@($r[$field]);$p=PathFor '.ds213series';Reject {Export-Ds213Series (Series $r) $p};if([IO.File]::Exists($p)){throw 'Rejected series export published file'} }
  Check "direct one-element typed list $field rejected" { $r=Fixture; $list=[Collections.Generic.List[string]]::new();$list.Add($r[$field]);$r[$field]=$list;Reject {ConvertTo-Ds213Recording $r} }
  Check "malformed $field cannot overwrite existing valid file" { $r=Fixture;$p=PathFor '.ds213rec';Export-Ds213Recording $r $p;$hash=(Get-FileHash -LiteralPath $p).Hash;$r[$field]=@($r[$field]);Reject {Export-Ds213Recording $r $p -Overwrite};if((Get-FileHash -LiteralPath $p).Hash -ne $hash){throw 'Existing valid file clobbered'} }
  Check "multiple metadata values rejected for $field" { $r=Fixture;$r[$field]=@($r[$field],'unsupported');$p=PathFor '.ds213rec';Write-Json $r $p;Reject {Import-Ds213Recording $p} }
  Check "null metadata rejected for $field" { $r=Fixture;$r[$field]=$null;$p=PathFor '.ds213rec';Write-Json $r $p;Reject {Import-Ds213Recording $p} }
 }
 Check 'valid series roundtrip stays canonical' { $r=Fixture $true;$p=PathFor '.ds213series';Export-Ds213Series (Series $r) $p;$s=Import-Ds213Series $p;if($s.Source -cne 'demo' -or $s.Entries.Count -ne 1){throw 'Series changed'};ValidRec $s.Entries[0].Capture $true }
 Check 'ReceivedUtc singleton rejected as before' { $r=Fixture;$r.ReceivedUtc=@($r.ReceivedUtc);$p=PathFor '.ds213rec';Write-Json $r $p;Reject {Import-Ds213Recording $p} }
 Check 'case-mismatched recording format remains invalid' { $r=Fixture;$r.Format='DS213.raw-pair.v1';$p=PathFor '.ds213rec';Write-Json $r $p;Reject {Import-Ds213Recording $p} }
 Check 'no orphan atomic temporary files' {if(@(Get-ChildItem -LiteralPath $dir -Force -Filter '.ds213-*.tmp').Count){throw 'Temporary file remains'}}
 Write-Host "DS213_SCALAR_METADATA_CHECKS=$script:count FAILED=$script:failed"
 if($script:failed){exit 1}
}finally{
 foreach($p in $owned){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}}
 [IO.Directory]::Delete($dir,$false)
}
