$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Transport.ps1')
. (Join-Path $PSScriptRoot '../DS213-LocalProtocol.ps1')
class TriggerDevice{
 [int]$Revision=0x27
 [int]$Source=0
 [int]$Type=0
 [int]$Sync=1
 [int]$Running=1
 [int]$Writes=0
 [bool]$Ignore=$false
 [byte[]]Exchange([byte[]]$q){
  switch($q[3]){
   1{return [byte[]](68,83,1,1,0,2,0,1,2)}
   18{
    if($q[4] -ne 255){
      $this.Writes++;if(!$this.Ignore){$this.Source=$q[4];$this.Type=$q[5]}
    }
    return [byte[]](68,83,1,18,0,4,0,$this.Source,$this.Type,$this.Sync,$this.Running)
   }
   default{throw 'Wrong opcode'}
  }
  throw 'No reply'
 }
}
$f=[TriggerDevice]::new()
Set-Ds213Control $f Trigger @{Source=2;Edge=1}
$now=Read-Ds213Trigger $f
if($f.Writes -ne 1 -or $now.Source -ne 2 -or $now.Type -ne 1 -or $now.Sync -ne 1){throw 'C rising not verified'}
Set-Ds213Control $f Trigger @{Source=3;Edge=0}
if($f.Writes -ne 2 -or (Read-Ds213Trigger $f).Source -ne 3){throw 'D falling not verified'}
function Rejected([scriptblock]$op){try{&$op;throw 'ACCEPTED_INVALID'}catch{if($_.Exception.Message -eq 'ACCEPTED_INVALID'){throw}}}
$f.Sync=3
Rejected {Set-Ds213Control $f Trigger @{Source=2;Edge=1}}
$f.Sync=1;$f.Running=0
Rejected {Set-Ds213Control $f Trigger @{Source=2;Edge=1}}
$f.Running=1
Rejected {Set-Ds213Control $f Trigger @{Source=4;Edge=1}}
Rejected {Set-Ds213Control $f Trigger @{Source=2;Edge=9}}
if($f.Writes -ne 2){throw 'Forbidden writes escaped'}
$f.Ignore=$true
Rejected {Set-Ds213Control $f Trigger @{Source=2;Edge=1}}
if($f.Writes -ne 3 -or $f.Source -ne 3){throw 'Invalid readback replayed'}
$c=ConvertFrom-Ds213LocalCommand '{"Action":"trigger","Arguments":{"Source":3,"Edge":1}}'
if($c.Kind -ne 'Trigger' -or $c.Arguments.Source -ne 3){throw 'Named pipe contract'}
Rejected {$null=ConvertFrom-Ds213LocalCommand '{"Action":"trigger","Arguments":{"Source":3,"Edge":2}}'}
Rejected {$null=ConvertFrom-Ds213LocalCommand '{"Action":"trigger","Arguments":{"Source":"3","Edge":1}}'}
'DS213_TRIGGER_READBACK_AND_GATES_OK'
