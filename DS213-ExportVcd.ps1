[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][string]$VcdPath,[Parameter(Mandatory)][double]$SampleRateHz)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Protocol.ps1')
$r=Import-Ds213SignalWindow $Path
Export-Ds213SignalVcd -Window $r -Path $VcdPath -SampleRateHz $SampleRateHz | ConvertTo-Json -Compress
