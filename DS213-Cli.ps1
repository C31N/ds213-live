[CmdletBinding()]
param(
 [ValidateSet('frame','capture','run','hold','timebase','input','position','trigger')][string]$Action='frame',
 [object]$Index=0,
 [object]$Channel=0,
 [object]$RangeIndex=7,
 [object]$CouplingCode=1,
 [object]$Source=-1,
 [object]$Edge=-1,
 [object]$Position=95,
 [switch]$ProbeSwitchMatches,[switch]$ViaDashboard
)
$ErrorActionPreference='Stop'
# Native CLI arguments arrive as strings. Parse decimal integers explicitly,
# before PowerShell can silently round a number such as 1.5 to 2.
function ConvertFrom-Ds213CliInteger($Value,[string]$Name,[int]$Min,[int]$Max){
    if($Value -is [string]){
        $parsed=0
        if($Value -cnotmatch '^[0-9]{1,10}$' -or
           ![int]::TryParse($Value,[Globalization.NumberStyles]::None,[Globalization.CultureInfo]::InvariantCulture,[ref]$parsed)){
            throw "Nur ganze Dezimalzahlen erlaubt: $Name"
        }
        $Value=$parsed
    }
    $integral=($Value -is [byte] -or $Value -is [sbyte] -or $Value -is [int16] -or $Value -is [uint16] -or
               $Value -is [int] -or $Value -is [uint32] -or $Value -is [long] -or $Value -is [uint64])
    if(!$integral -or $Value -lt $Min -or $Value -gt $Max){throw "Parameter ausserhalb des erlaubten ganzzahligen Bereichs: $Name"}
    [int]$Value
}
$Index=ConvertFrom-Ds213CliInteger $Index Index 0 21
$Channel=ConvertFrom-Ds213CliInteger $Channel Channel 0 1
$RangeIndex=ConvertFrom-Ds213CliInteger $RangeIndex RangeIndex 0 9
$CouplingCode=ConvertFrom-Ds213CliInteger $CouplingCode CouplingCode 1 4
$Position=ConvertFrom-Ds213CliInteger $Position Position 5 195
if($PSBoundParameters.ContainsKey('Source')){$Source=ConvertFrom-Ds213CliInteger $Source Source 0 3}
if($PSBoundParameters.ContainsKey('Edge')){$Edge=ConvertFrom-Ds213CliInteger $Edge Edge 0 1}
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
