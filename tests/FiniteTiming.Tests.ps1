$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Protocol.ps1')
function Assert($condition,[string]$message){if(!$condition){throw $message}}
$bits=[byte[]]@(foreach($symbol in @(1,1,0,1,0,1,0,1,0,1,0,1,1)){for($i=0;$i -lt 8;$i++){[byte]$symbol}})
foreach($protocol in 'UART','CAN'){
 foreach($bad in @([double]::Epsilon,1e-307,[double]::PositiveInfinity,[double]::NaN)){
  $rejected=$false
  try {if($protocol -eq 'UART'){$null=Read-Ds213Uart $bits 8 -SampleRateHz $bad}else{$null=Read-Ds213Can $bits 8 -SampleRateHz $bad}}catch{$rejected=$true}
  Assert $rejected "$protocol accepted invalid or overflowing sample rate"
 }
}
$unknown=@(Read-Ds213Uart $bits 8)
Assert ($unknown.Count -eq 1 -and $null -eq $unknown[0].TimeSeconds -and $null -eq $unknown[0].DurationSeconds) 'unknown rate lost'
$normal=@(Read-Ds213Uart $bits 8 -SampleRateHz 8000)
Assert ($normal.Count -eq 1 -and $normal[0].Valid -and [double]::IsFinite($normal[0].TimeSeconds) -and [double]::IsFinite($normal[0].DurationSeconds) -and [math]::Abs($normal[0].TimeSeconds - 0.002) -lt 1e-10 -and [math]::Abs($normal[0].DurationSeconds - 0.01) -lt 1e-10) 'normal UART timing changed'
'DS213_FINITE_TIMING_10_CHECKS_OK'
