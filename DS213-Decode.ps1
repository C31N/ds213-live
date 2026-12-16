[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$Path,
 [Parameter(Mandatory)][ValidateSet('Uart8N1','I2c7')][string]$Protocol,
 [ValidateSet('C','D')][string]$Channel='C',
 [double]$SamplesPerBit=0
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Logic.ps1')
$r=Import-Ds213Recording $Path
if($r.Format -cne 'ds213.raw-mixed.v1'){throw 'Diese Aufnahme enthält keine C/D-Spuren.'}
if($Protocol -eq 'I2c7'){
    $data=if($Channel -eq 'C'){'D'}else{'C'}
    $events=@(Read-Ds213I2c7 -Clock $r.$Channel -Data $r.$data)
}else{$events=@(Read-Ds213Uart8N1 -Bits $r.$Channel -SamplesPerBit $SamplesPerBit)}
[ordered]@{Protocol=$Protocol;Count=$r.Count;IndexUnit='sample';Events=$events}|ConvertTo-Json -Depth 4
