# Passive decoding of one observed window. No communication with bus or device.
if(-not ('Ds213.Protocol.Decoder' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'Ds213ProtocolDecoder.cs') -ErrorAction Stop}
function Get-Ds213BitSamples {
 param([double]$SamplesPerBit=0,[double]$SampleRateHz=0,[double]$Baud=0)
 if(![double]::IsFinite($SampleRateHz) -or $SampleRateHz -lt 0 -or ![double]::IsFinite($Baud) -or $Baud -lt 0){throw 'Abtastrate/Baudrate ungültig.'}
 if($Baud -gt 0){if($SampleRateHz -le 0 -or $SamplesPerBit -gt 0){throw 'Baudrate erfordert eine verifizierte Abtastrate; alternativ Samples/Bit eingeben.'};return $SampleRateHz/$Baud}
 if(![double]::IsFinite($SamplesPerBit) -or $SamplesPerBit -le 0){throw 'Bitte Samples/Bit angeben.'}
 return $SamplesPerBit
}
function Read-Ds213Uart {
 param([byte[]]$Bits,[double]$SamplesPerBit,[ValidateRange(5,9)][int]$DataBits=8,[ValidateSet('None','Even','Odd')][string]$Parity='None',[ValidateRange(1,2)][int]$StopBits=1,[switch]$Invert,[ValidateSet('C','D')][string]$Channel='C',[double]$SampleRateHz=0)
 [Ds213.Protocol.Decoder]::Uart($Bits,$SamplesPerBit,$DataBits,$Parity,$StopBits,[bool]$Invert,$Channel,$SampleRateHz)
}
function Read-Ds213Can {
 param([byte[]]$Bits,[double]$SamplesPerBit,[switch]$Invert,[ValidateSet('C','D')][string]$Channel='C',[double]$SampleRateHz=0)
 [Ds213.Protocol.Decoder]::Can($Bits,$SamplesPerBit,[bool]$Invert,$Channel,$SampleRateHz)
}
function Import-Ds213SignalWindow {
 param([Parameter(Mandatory)][string]$Path)
 $file=Get-Item -LiteralPath $Path -ErrorAction Stop
 if($file.Extension -ieq '.csv'){
    $data=[Ds213.Protocol.Decoder]::ImportCsv($file.FullName)
    return [pscustomobject]@{Format='digital-csv';Count=$data.Count;C=$data.C;D=$data.D}
 }
 . (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
 $rec=Import-Ds213Recording $file.FullName
 if($rec.Format -cne 'ds213.raw-mixed.v1'){throw 'Diese Aufnahme enthält keine C/D-Spuren.'}
 return $rec
}
function Read-Ds213SignalWindow {
 param($Window,[ValidateSet('Uart','Can')][string]$Protocol,[ValidateSet('C','D','Both')][string]$Channel='C',
 [double]$SamplesPerBit,[double]$SampleRateHz=0,[ValidateRange(5,9)][int]$DataBits=8,
 [ValidateSet('None','Even','Odd')][string]$Parity='None',[ValidateRange(1,2)][int]$StopBits=1,[switch]$Invert)
 if(!$Window -or $Window.Count -lt 2){throw 'Kein gültiges Signalfenster.'}
 if($Protocol -eq 'Can' -and $Channel -eq 'Both'){throw 'CAN benötigt genau eine logische RX-Spur.'}
 if($Protocol -eq 'Can'){
    Read-Ds213Can $Window.$Channel $SamplesPerBit -Channel $Channel -SampleRateHz $SampleRateHz -Invert:$Invert
 }else{
    $channels=if($Channel -eq 'Both'){@('C','D')}else{@($Channel)}
    @(foreach($ch in $channels){Read-Ds213Uart $Window.$ch $SamplesPerBit -Channel $ch -SampleRateHz $SampleRateHz -DataBits $DataBits -Parity $Parity -StopBits $StopBits -Invert:$Invert}) | Sort-Object Start,Channel
 }
}
# Observed statistics, not a Bafang-specific application-layer interpretation.
function Get-Ds213CanSummary {
 param([object[]]$Events)
 foreach($g in ($Events|Where-Object {$null -ne $_.Identifier}|Group-Object IdentifierHex,Extended,Remote)){
    $items=@($g.Group|Sort-Object Start); $deltas=@(for($i=1;$i -lt $items.Count;$i++){$items[$i].Start-$items[$i-1].Start})
    [pscustomobject]@{IdentifierHex=$items[0].IdentifierHex;Extended=$items[0].Extended;Remote=$items[0].Remote;
        Frames=$items.Count;Valid=@($items|Where-Object Valid).Count;FirstSample=$items[0].Start;LastSample=$items[-1].Start;
        MinIntervalSamples=if($deltas.Count){($deltas|Measure-Object -Minimum).Minimum}else{$null};
        MaxIntervalSamples=if($deltas.Count){($deltas|Measure-Object -Maximum).Maximum}else{$null}}
 }
}
function Get-Ds213UartBursts {
 param([object[]]$Events,[double]$GapBits=3.5)
 if(![double]::IsFinite($GapBits) -or $GapBits -le 0 -or $GapBits -gt 1000){throw 'Abstand für UART-Segmente muss >0 und <=1000 Bit sein.'}
 foreach($g in ($Events|Group-Object Channel)){
    $run=[Collections.Generic.List[object]]::new()
    foreach($e in (@($g.Group|Sort-Object Start)+@($null))){
        if($run.Count -and ($null -eq $e -or !$e.Valid -or ($e.Start-$run[-1].EndExclusive) -ge ($GapBits*$run[-1].SamplesPerBit))){
            [pscustomobject]@{Channel=$run[0].Channel;Start=$run[0].Start;EndExclusive=$run[-1].EndExclusive;CharacterCount=$run.Count;DataHex=($run.DataHex -join ' ');Framing='ObservedRun';GapBits=$GapBits}
            $run.Clear()
        }
        if($null -ne $e -and $e.Valid){$run.Add($e)}
    }
 }
}
