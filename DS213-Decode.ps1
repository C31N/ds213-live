[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$Path,
 [Parameter(Mandatory)][ValidateSet('Uart8N1','I2c7','Spi8')][string]$Protocol,
 [ValidateSet('A','B','C','D')][string]$Channel='C',
 [double]$SamplesPerBit=0,
 [ValidateRange(0,255)][int]$UartLow=0,
 [ValidateRange(0,255)][int]$UartHigh=0,
 [ValidateRange(0,3)][int]$SpiMode=0,
 [ValidateSet('A','B')][string]$SelectChannel='A',
 [ValidateRange(0,255)][int]$SelectLow=0,
 [ValidateRange(0,255)][int]$SelectHigh=0,
 [switch]$ActiveHigh,[switch]$LsbFirst
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Logic.ps1')
$r=Import-Ds213Recording $Path
if($r.Format -cne 'ds213.raw-mixed.v1'){throw 'Diese Aufnahme enthält keine C/D-Spuren.'}
$data=if($Channel -eq 'C'){'D'}else{'C'}
if($Protocol -ne 'Uart8N1' -and $Channel -notin 'C','D'){throw 'I2C und SPI brauchen eine digitale Spur C oder D.'}
switch($Protocol){
    I2c7 {$events=@(Read-Ds213I2c7 -Clock $r.$Channel -Data $r.$data)}
    Uart8N1 {
        $bits=$r.$Channel
        if($Channel -in 'A','B'){
            if($r.('Coupling'+$Channel) -notin 1,3){throw 'UART über A/B braucht eine DC-Aufnahme.'}
            if(!$PSBoundParameters.ContainsKey('UartLow') -or !$PSBoundParameters.ContainsKey('UartHigh')){throw 'UART über A/B braucht zwei explizite ADC-Schwellen.'}
            $bits=[byte[]]@(Convert-Ds213UartAnalogBits $bits $UartLow $UartHigh)
        }
        $events=@(Read-Ds213Uart8N1 -Bits $bits -SamplesPerBit $SamplesPerBit)
    }
    Spi8 {
        if(!$PSBoundParameters.ContainsKey('SelectLow') -or !$PSBoundParameters.ContainsKey('SelectHigh')){throw 'SPI benötigt zwei explizite CS-Schwellen in ADC-Counts.'}
        $coupling=$r.('Coupling'+$SelectChannel)
        if($coupling -notin 1,3){throw 'CS als Analogspur braucht eine Aufnahme mit DC-Kopplung.'}
        $events=@(Read-Ds213Spi -Clock $r.$Channel -Data $r.$data -SelectRaw $r.$SelectChannel -Mode $SpiMode -SelectLow $SelectLow -SelectHigh $SelectHigh -ActiveHigh:$ActiveHigh -LsbFirst:$LsbFirst)
    }
}
[ordered]@{Protocol=$Protocol;Count=$r.Count;IndexUnit='sample';Events=$events}|ConvertTo-Json -Depth 4
