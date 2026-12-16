$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'DS213-Transport.ps1')
class FakeDs213 {
 [int]$Revision=0x23
 [bool]$Armed=$false
 [bool]$Running=$true
 [byte]$Timebase=15
 [byte[]]$Ranges=@(6,7)
 [byte[]]$Couplings=@(2,1)
 [byte[]]$Positions=@(95,102)
 [int]$Writes=0
 [bool]$ExpireDuringRead=$false
 [bool]$CaptureBusy=$false
 [byte[]] Exchange([byte[]]$r){
   [byte]$op=$r[3]; [byte]$ch=$r[4]; [byte[]]$payload=@()
   if($op -eq 1){$payload=@([byte]$this.Armed,2)}
   elseif(!$this.Armed){return [byte[]](68,83,1,$op,2,0,0)}
   else{
     switch($op){
       2 {$payload=@([byte]$this.Running,$this.Timebase,16,0)}
       3 {if($this.ExpireDuringRead){$this.Armed=$false;return [byte[]](68,83,1,$op,2,0,0)};if($this.CaptureBusy){return [byte[]](68,83,1,$op,4,0,0)};$payload=[byte[]](1..16);if($ch){$payload=[byte[]](17..32)}}
       4 {$this.Running=$true;$this.Writes++}
       5 {$this.Running=$false;$this.Writes++}
       9 {$this.Timebase=$ch;$this.Writes++}
       11 {$this.Ranges[$ch]=$r[5];$this.Couplings[$ch]=$r[6];$this.Writes++}
       12 {$payload=@($this.Ranges[$ch],$this.Couplings[$ch])}
       13 {$this.Positions[$ch]=$r[5];$this.Writes++}
       14 {$p=[BitConverter]::GetBytes([int]-125000);$payload=[byte[]](@(1,$this.Positions[$ch])+$p)}
       default {throw "Unknown test opcode $op"}
     }
   }
   return [byte[]](@(68,83,1,$op,0,$payload.Length,0)+$payload)
 }
}
$d=[FakeDs213]::new()
$a=Read-Ds213Frame $d
if($a.State -ne 'Locked' -or $a.A.Length -or $null -ne $a.VavgA){throw 'Locked leaked frame'}
$blocked=$false
try{Set-Ds213Control $d Input @{Channel=0;RangeIndex=8;CouplingCode=1}}catch{$blocked=$true}
if(!$blocked -or $d.Writes){throw 'Unauthorized write'}
$d.Armed=$true
Set-Ds213Control $d Input @{Channel=0;RangeIndex=8;CouplingCode=1}
Set-Ds213Control $d Position @{Channel=0;Position=100}
Set-Ds213Control $d Timebase @{Index=14}
$f=Read-Ds213Frame $d
if($f.State -ne 'Live' -or $f.InputA.RangeIndex -ne 8 -or $f.InputB.RangeIndex -ne 7 -or $f.A[0] -ne 1 -or $f.B[0] -ne 17 -or $f.PositionA -ne 100 -or $f.PositionB -ne 102 -or $f.VavgA -ne -0.125 -or $f.TimebaseIndex -ne 14){throw 'Live frame mismatch'}
Set-Ds213Control $d Hold
$f=Read-Ds213Frame $d
if($f.State -ne 'Ready' -or $f.Running -or $f.A.Length -or $null -ne $f.VavgA){throw 'Hold exposed stale frame'}
Set-Ds213Control $d Run
$d.CaptureBusy=$true
$f=Read-Ds213Frame $d
if($f.State -ne 'Ready' -or $f.A.Length -or $f.B.Length -or $null -ne $f.VavgA){throw 'Busy exposed old data'}
$d.CaptureBusy=$false
$d.ExpireDuringRead=$true
$f=Read-Ds213Frame $d
if($f.State -ne 'Locked' -or $f.A.Length -or $f.B.Length -or $null -ne $f.VavgA){throw 'Mid-frame expiry exposed old data'}
'TRANSPORT_TEST_OK'
