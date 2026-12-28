[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$Path,
 [Parameter(Mandatory)][ValidateSet('Uart8N1','Uart','Can','I2c7','Spi8')][string]$Protocol,
 [ValidateSet('C','D','Both','A','B','AnalogBoth','A-B')][string]$Channel='C',
 [double]$SamplesPerBit=0,[double]$SampleRateHz=0,[double]$Baud=0,
 [ValidateRange(5,9)][int]$DataBits=8,[ValidateSet('None','Even','Odd')][string]$Parity='None',
 [ValidateRange(1,2)][int]$StopBits=1,[switch]$Invert,[double]$GapBits=3.5,[string]$CsvPath,[Nullable[int]]$AnalogLow,[Nullable[int]]$AnalogHigh,
 [ValidateRange(0,3)][int]$SpiMode=0,
 [ValidateSet('A','B')][string]$SelectChannel='A',
 [ValidateRange(0,255)][int]$SelectLow=0,
 [ValidateRange(0,255)][int]$SelectHigh=0,
 [switch]$ActiveHigh,[switch]$LsbFirst,[switch]$BafangCan,[switch]$TimingAdvisory
)
$ErrorActionPreference='Stop'
# An explicitly supplied option must actually influence this protocol/channel.
# Reject unused settings before importing a recording or publishing output.
$protocolOptions=@('SamplesPerBit','SampleRateHz','Baud','DataBits','Parity','StopBits','Invert','GapBits',
 'AnalogLow','AnalogHigh','SpiMode','SelectChannel','SelectLow','SelectHigh','ActiveHigh','LsbFirst','BafangCan','TimingAdvisory')
$supported=@(switch($Protocol){
 Uart {'SamplesPerBit';'SampleRateHz';'Baud';'DataBits';'Parity';'StopBits';'Invert';'GapBits';'TimingAdvisory'}
 Can {'SamplesPerBit';'SampleRateHz';'Baud';'Invert';'BafangCan';'TimingAdvisory'}
 Uart8N1 {'SamplesPerBit'}
 Spi8 {'SpiMode';'SelectChannel';'SelectLow';'SelectHigh';'ActiveHigh';'LsbFirst'}
})
if($Protocol -in 'Uart','Can' -and $Channel -in 'A','B','AnalogBoth','A-B'){$supported+=@('AnalogLow','AnalogHigh')}
foreach($name in $protocolOptions){
 if($PSBoundParameters.ContainsKey($name) -and $name -notin $supported){
  throw "Parameter -$name wird bei $Protocol auf Kanal $Channel nicht ausgewertet. Bitte passende Protokolloptionen verwenden."
 }
}
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Logic.ps1')
. (Join-Path $PSScriptRoot 'DS213-Protocol.ps1')
if($BafangCan -and $Protocol -ne 'Can'){throw 'Bafang-CAN-Profil erfordert klassisches CAN.'}
$r=Import-Ds213SignalWindow $Path
if($Protocol -in 'Uart','Can'){
    $step=Get-Ds213BitSamples -SamplesPerBit $SamplesPerBit -SampleRateHz $SampleRateHz -Baud $Baud
    $events=@(Read-Ds213SignalWindow -Window $r -Protocol $Protocol -Channel $Channel -SamplesPerBit $step -SampleRateHz $SampleRateHz -DataBits $DataBits -Parity $Parity -StopBits $StopBits -Invert:$Invert -AnalogLow $AnalogLow -AnalogHigh $AnalogHigh)
    $summary=if($Protocol -eq 'Can'){@(Get-Ds213CanSummary $events)}else{@(Get-Ds213UartBursts $events -GapBits $GapBits)}
    $report=New-Ds213ProtocolReport -Window $r -Protocol $Protocol -Channel $Channel -SamplesPerBit $step -SampleRateHz $SampleRateHz -Baud $Baud -Invert ([bool]$Invert) -DataBits $DataBits -Parity $Parity -StopBits $StopBits -GapBits $GapBits -AnalogLow $AnalogLow -AnalogHigh $AnalogHigh -Events $events -Summary @($summary)
    if($BafangCan){$report.Application=Get-Ds213BafangCanTelemetry $events}
    if($TimingAdvisory){
       $advisoryChannels=if($Channel -eq 'Both'){@('C','D')}elseif($Channel -eq 'AnalogBoth'){@('A','B')}else{@($Channel)}
       $report.TimingAdvisory=@(foreach($ch in $advisoryChannels){
          [ordered]@{Channel=$ch;Analysis=(Find-Ds213SignalTimingAdvisory -Window $r -Channel $ch -Protocol $Protocol -AnalogLow $AnalogLow -AnalogHigh $AnalogHigh)}
       })
    }
    $json=$report|ConvertTo-Json -Depth 8 -ErrorAction Stop
    if($CsvPath){
       if(Test-Path -LiteralPath $CsvPath){throw 'CSV-Zieldatei existiert bereits.'}
       if(!$events.Count){throw 'Keine Ereignisse für CSV.'}
       Export-Ds213ProtocolCsv $events $CsvPath
    }
    $json
    return
}
if($r.Format -cne 'ds213.raw-mixed.v1' -or $Channel -notin 'C','D'){throw 'Ältere Protokolle benötigen eine native C/D-Aufnahme und einen Kanal.'}
$data=if($Channel -eq 'C'){'D'}else{'C'}
switch($Protocol){
    I2c7 {$events=@(Read-Ds213I2c7 -Clock $r.$Channel -Data $r.$data)}
    Uart8N1 {$events=@(Read-Ds213Uart8N1 -Bits $r.$Channel -SamplesPerBit $SamplesPerBit)}
    Spi8 {
        if(!$PSBoundParameters.ContainsKey('SelectLow') -or !$PSBoundParameters.ContainsKey('SelectHigh')){throw 'SPI benötigt zwei explizite CS-Schwellen in ADC-Counts.'}
        $coupling=$r.('Coupling'+$SelectChannel)
        if($coupling -notin 1,3){throw 'CS als Analogspur braucht eine Aufnahme mit DC-Kopplung.'}
        $events=@(Read-Ds213Spi -Clock $r.$Channel -Data $r.$data -SelectRaw $r.$SelectChannel -Mode $SpiMode -SelectLow $SelectLow -SelectHigh $SelectHigh -ActiveHigh:$ActiveHigh -LsbFirst:$LsbFirst)
    }
}
$json=[ordered]@{Protocol=$Protocol;Count=$r.Count;IndexUnit='sample';Events=$events}|ConvertTo-Json -Depth 4 -ErrorAction Stop
if($CsvPath){
    if(Test-Path -LiteralPath $CsvPath){throw 'CSV-Zieldatei existiert bereits.'}
    if(!$events.Count){throw 'Keine Ereignisse für CSV.'}
    Export-Ds213ProtocolCsv $events $CsvPath
}
$json
