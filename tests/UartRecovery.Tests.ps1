$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../DS213-Protocol.ps1')
function Assert($Condition,[string]$Message){if(!$Condition){throw $Message}}
function Wire([int]$Value,[bool]$BadStop=$false){
 @((0); for($k=0;$k -lt 8;$k++){($Value -shr $k) -band 1}; [int](!$BadStop))
}
function Wave([int[]]$Symbols,[double]$Spb,[bool]$Invert=$false){
 [byte[]]@(for($i=0;$i -lt [Math]::Floor($Symbols.Count*$Spb);$i++){[byte]($Symbols[[int][Math]::Floor($i/$Spb)] -bxor [int]$Invert)})
}
$checks=[Collections.Generic.List[string]]::new()
foreach($spb in 8,10.8,12){
 foreach($invert in $false,$true){
  try{
   $bits=@(1,1)+(Wire 0x15 $true)+(@(1)*14)+(Wire 0xA5)+(Wire 0x55)+@(1,1)
   $ev=@(Read-Ds213Uart (Wave $bits $spb $invert) $spb -Invert:$invert)
   Assert ($ev.Count -eq 3 -and $ev[0].Status -eq 'FramingError' -and !$ev[0].Valid -and $ev[1].Value -eq 0xA5 -and $ev[2].Value -eq 0x55) "Recovered frames after verified idle spb=$spb invert=$invert"
  }catch{$checks.Add($_.Exception.Message)}
 }
}
try{
 $bits=@(1,1)+(Wire 0x15 $true)+@(1,1)+(Wire 0xA5)+@(1,1)
 $ev=@(Read-Ds213Uart (Wave $bits 8) 8)
 Assert ($ev.Count -eq 1 -and $ev[0].Status -eq 'FramingError') 'Decoder falsely recovered without a complete idle interval'
}catch{$checks.Add($_.Exception.Message)}
try{
 $bits=@(1,1)+(Wire 0x15 $true)+(@(1)*12)+@(0)+(@(1)*3)+(Wire 0xA5)+@(1,1)
 # Replace the narrow pulse by a one-sample glitch after the long idle.
 [byte[]]$wave=Wave (@(1,1)+(Wire 0x15 $true)+(@(1)*20)+(Wire 0xA5)+@(1,1)) 8
 $wave[12*8+12*8]=0
 $ev=@(Read-Ds213Uart $wave 8)
 Assert ($ev.Count -eq 1 -and $ev[0].Status -eq 'FramingError') 'Noise pulse must not silently restore phase'
}catch{$checks.Add($_.Exception.Message)}
foreach($invalid in [double]::NaN,-1,[double]::PositiveInfinity){
 try{
   $accepted=$false
   try{Get-Ds213BitSamples -SamplesPerBit $invalid -SampleRateHz 1000 -Baud 100|Out-Null;$accepted=$true}catch{}
   Assert (!$accepted) "Invalid samples-per-bit accepted: $invalid"
 }catch{$checks.Add($_.Exception.Message)}
}
if($checks.Count){$checks|ForEach-Object{Write-Host "FAIL: $_"};throw "$($checks.Count) recovery/validation cases failed"}
Write-Host 'DS213_UART_RECOVERY_11_CASES_OK'
