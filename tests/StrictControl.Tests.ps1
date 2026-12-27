$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Transport.ps1')
. (Join-Path $PSScriptRoot '../DS213-LocalProtocol.ps1')
class FakeControlInputGuard {
 [int]$Revision=0x27
 [int]$Reads=0
 [int]$Writes=0
 [byte]$Timebase=15
 [byte]$Range=7
 [byte]$Coupling=1
 [byte]$Position=95
 [byte[]] Exchange([byte[]]$r){
   [byte]$op=$r[3]; [byte[]]$payload=@()
   switch($op){
    1 {$this.Reads++;$payload=@(1,2)}
    2 {$this.Reads++;$payload=@(1,$this.Timebase,16,0)}
    9 {$this.Writes++;$this.Timebase=$r[4]}
    11 {$this.Writes++;$this.Range=$r[5];$this.Coupling=$r[6]}
    12 {$this.Reads++;$payload=@($this.Range,$this.Coupling)}
    13 {$this.Writes++;$this.Position=$r[5]}
    14 {$this.Reads++;$payload=[byte[]](@(1,$this.Position)+[BitConverter]::GetBytes([int]-125000))}
    4 {$this.Writes++}
    5 {$this.Writes++}
    default {throw "Unknown fake opcode $op"}
   }
   return [byte[]](@(68,83,1,$op,0,$payload.Length,0)+$payload)
 }
}
$fail=[Collections.Generic.List[string]]::new()
$n=0
function Check([bool]$ok,[string]$name){$script:n++;if(!$ok){$fail.Add($name)}}
function RejectControl([string]$kind,[hashtable]$args0,[string]$label){
 $d=[FakeControlInputGuard]::new();$rejected=$false
 try{Set-Ds213Control $d $kind $args0}catch{$rejected=$true}
 Check ($rejected -and $d.Writes -eq 0) $label
}
RejectControl Timebase @{Index=1.5} 'fractional timebase'
RejectControl Timebase @{Index='14'} 'string timebase'
RejectControl Timebase @{Index=$true} 'boolean timebase'
RejectControl Timebase @{Index=14;Extra=1} 'unexpected timebase key'
RejectControl Timebase @{Index=$null} 'null timebase'
RejectControl Input @{Channel=0.25;RangeIndex=7;CouplingCode=1} 'fractional channel'
RejectControl Input @{Channel=0;RangeIndex='7';CouplingCode=1} 'string range'
RejectControl Input @{Channel=0;RangeIndex=7;CouplingCode=3;ProbeSwitchMatches='false'} 'string false probe acknowledgment'
RejectControl Input @{Channel=0;RangeIndex=7;CouplingCode=3;ProbeSwitchMatches=1} 'numeric probe acknowledgment'
RejectControl Input @{Channel=0;RangeIndex=7;CouplingCode=3;ProbeSwitchMatches=$false} 'real false does not allow attenuation switch'
RejectControl Position @{Channel=0;Position=96.4} 'fractional position'
RejectControl Position @{Channel=0;Position='96'} 'string position'
RejectControl Run @{Unexpected=$true} 'unexpected run parameters'
RejectControl Hold @{Unexpected=$true} 'unexpected hold parameters'
function RejectJson([string]$json,[string]$label){$rejected=$false;try{$null=ConvertFrom-Ds213LocalCommand $json}catch{$rejected=$true};Check $rejected $label}
RejectJson '{"Action":"hold","Action":"run","Arguments":{}}' 'duplicate action'
RejectJson '{"Action":"timebase","Arguments":{"Index":2,"Index":16}}' 'duplicate setting'
RejectJson '{"Action":"input","Arguments":{"Channel":0,"RangeIndex":7,"CouplingCode":3,"ProbeSwitchMatches":false,"ProbeSwitchMatches":true}}' 'duplicate probe acknowledgment'
RejectJson '{"Action":"hold","Arguments":{},"Arguments":{}}' 'duplicate arguments map'
RejectJson '{"Action":"run","Arguments":{},"action":"hold"}' 'case-variant duplicate'
$d=[FakeControlInputGuard]::new()
Set-Ds213Control $d Timebase @{Index=14}
Set-Ds213Control $d Input @{Channel=[byte]0;RangeIndex=[long]8;CouplingCode=3;ProbeSwitchMatches=$true}
Set-Ds213Control $d Position @{Channel=0;Position=[int16]96}
Check ($d.Writes -eq 3 -and $d.Timebase -eq 14 -and $d.Range -eq 8 -and $d.Coupling -eq 3 -and $d.Position -eq 96) 'valid integer values and true acknowledgment work'
$clean=ConvertFrom-Ds213LocalCommand '{"Action":"input","Arguments":{"Channel":0,"RangeIndex":7,"CouplingCode":1,"ProbeSwitchMatches":false}}'
Check ($clean.Kind -eq 'Input' -and $clean.Arguments.ProbeSwitchMatches -is [bool] -and !$clean.Arguments.ProbeSwitchMatches) 'valid false remains false'
[pscustomobject]@{Checks=$n;Failed=$fail.Count;Failures=@($fail);PhysicalDeviceUsed=$false}|ConvertTo-Json -Compress
if($fail.Count){exit 1}
'DS213_STRICT_CONTROL_21_CHECKS_OK'
