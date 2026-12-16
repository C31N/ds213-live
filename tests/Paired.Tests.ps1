$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'DS213-Transport.ps1')
class FakePaired {
 [int]$Revision=0x24
 [int]$Calls=0
 [bool]$Locked=$false
 [bool]$Invalid=$false
 [byte[]] Exchange([byte[]]$req){
   if($req[3] -ne 15 -or $req[4] -ne 240){throw 'Host made additional transactions'}
   $this.Calls++
   if($this.Locked){return [byte[]](68,83,1,15,2,0,0)}
   [byte[]]$r=[byte[]]::new(508)
   [byte[]]$h=@(68,83,1,15,0,245,1,1,15,7,1,6,2,95,96,3,184,23,254,255,128,26,6,0,240,0,97,1)
   [array]::Copy($h,$r,$h.Length)
   if($this.Invalid){$r[24]=239}
   for($i=0;$i -lt 240;$i++){$r[28+$i]=[byte]$i;$r[268+$i]=[byte](255-$i)}
   return $r
 }
}
$d=[FakePaired]::new()
$r=Read-Ds213Frame $d
if($d.Calls -ne 1 -or $r.State -ne 'Live' -or !$r.CableMode -or $r.A.Count -ne 240 -or $r.B.Count -ne 240 -or $r.OriginalSamples -ne 353 -or $r.A[0] -ne 0 -or $r.B[0] -ne 255 -or $r.VavgA -ne -0.125 -or $r.InputA.CouplingCode -ne 1){throw "One-call paired frame mismatch"}
$d.Locked=$true
$r=Read-Ds213Frame $d
if($r.State -ne 'Locked' -or $r.A.Count -or $r.B.Count -or $null -ne $r.VavgA){throw 'Locked leaked frame'}
$d.Locked=$false;$d.Invalid=$true;$failed=$false
try{Read-Ds213Frame $d}catch{$failed=$true}
if(!$failed){throw 'Inconsistent count was accepted'}
'PAIRED_TRANSPORT_OK'
