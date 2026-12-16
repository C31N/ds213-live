[CmdletBinding()]
param(
 [ValidateSet('frame','capture','run','hold','timebase','input','position','trigger')][string]$Action='frame',
 [ValidateRange(0,21)][int]$Index=0,
 [ValidateSet(0,1)][int]$Channel=0,
 [ValidateRange(0,9)][int]$RangeIndex=7,
 [ValidateRange(1,4)][int]$CouplingCode=1,
 [ValidateRange(0,3)][int]$Source=-1,
 [ValidateSet(0,1)][int]$Edge=-1,
 [ValidateRange(5,195)][int]$Position=95,
 [switch]$ProbeSwitchMatches,[switch]$ViaDashboard
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'DS213-Transport.ps1')
if($Action -eq 'trigger' -and (!$PSBoundParameters.ContainsKey('Source') -or !$PSBoundParameters.ContainsKey('Edge'))){throw 'Trigger benötigt Source und Edge.'}
if($ViaDashboard){
 try {
  Add-Type -Path (Join-Path $PSScriptRoot 'Ds213LocalPipe.cs')
  $argsForDashboard=switch($Action){
    timebase { @{Index=$Index} }
    input { @{Channel=$Channel;RangeIndex=$RangeIndex;CouplingCode=$CouplingCode;ProbeSwitchMatches=[bool]$ProbeSwitchMatches} }
    trigger { @{Source=$Source;Edge=$Edge} }
    position { @{Channel=$Channel;Position=$Position} }
    default { @{} }
  }
  $request=@{Action=$Action.ToLowerInvariant();Arguments=$argsForDashboard} | ConvertTo-Json -Compress -Depth 4
  $answer=[Ds213LocalPipe]::Call($request)
  $answer
  if(!($answer | ConvertFrom-Json).Ok){exit 1}
  exit 0
 }catch{
  @{Ok=$false;Error='Lokale Schnittstelle nicht erreichbar. Kein automatischer USB-Ersatzversuch.'} | ConvertTo-Json -Compress
  exit 1
 }
}
$device=$null
try{
 $device=Open-Ds213
 switch($Action){
  frame { Read-Ds213Frame $device | ConvertTo-Json -Depth 6 -Compress; break }
  capture { Read-Ds213Capture $device | ConvertTo-Json -Depth 6 -Compress; break }
  run {Set-Ds213Control $device Run}
  hold {Set-Ds213Control $device Hold}
  timebase {Set-Ds213Control $device Timebase @{Index=$Index}}
  input {Set-Ds213Control $device Input @{Channel=$Channel;RangeIndex=$RangeIndex;CouplingCode=$CouplingCode;ProbeSwitchMatches=[bool]$ProbeSwitchMatches}}
  trigger {Set-Ds213Control $device Trigger @{Source=$Source;Edge=$Edge}}
  position {Set-Ds213Control $device Position @{Channel=$Channel;Position=$Position}}
 }
 if($Action -notin 'frame','capture'){[pscustomobject]@{Ok=$true;Action=$Action} | ConvertTo-Json -Compress}
}catch{
 [pscustomobject]@{Ok=$false;Action=$Action;Error=$_.Exception.Message} | ConvertTo-Json -Compress
 exit 1
}finally{Close-Ds213 $device}
