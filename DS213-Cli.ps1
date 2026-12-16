[CmdletBinding()]
param(
 [ValidateSet('frame','run','hold','timebase','input','position')][string]$Action='frame',
 [ValidateRange(0,21)][int]$Index=0,
 [ValidateSet(0,1)][int]$Channel=0,
 [ValidateRange(0,9)][int]$RangeIndex=7,
 [ValidateRange(1,4)][int]$CouplingCode=1,
 [ValidateRange(5,195)][int]$Position=95,
 [switch]$ProbeSwitchMatches
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'DS213-Transport.ps1')
$device=$null
try{
 $device=Open-Ds213
 switch($Action){
  frame { Read-Ds213Frame $device | ConvertTo-Json -Depth 6 -Compress; break }
  run {Set-Ds213Control $device Run}
  hold {Set-Ds213Control $device Hold}
  timebase {Set-Ds213Control $device Timebase @{Index=$Index}}
  input {Set-Ds213Control $device Input @{Channel=$Channel;RangeIndex=$RangeIndex;CouplingCode=$CouplingCode;ProbeSwitchMatches=[bool]$ProbeSwitchMatches}}
  position {Set-Ds213Control $device Position @{Channel=$Channel;Position=$Position}}
 }
 if($Action -ne 'frame'){[pscustomobject]@{Ok=$true;Action=$Action} | ConvertTo-Json -Compress}
}catch{
 [pscustomobject]@{Ok=$false;Action=$Action;Error=$_.Exception.Message} | ConvertTo-Json -Compress
 exit 1
}finally{Close-Ds213 $device}
