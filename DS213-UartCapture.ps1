[CmdletBinding(DefaultParameterSetName='Save')]
param(
    [Parameter(Mandatory,ParameterSetName='Save')][string]$Path,
    [Parameter(Mandatory,ParameterSetName='Memory')][switch]$ReturnRecording,
    [Parameter(Mandatory,ParameterSetName='Probe')][switch]$ProbeWindow,
    [ValidateSet('A','B','C','D')][string]$Channel='C',
    [Parameter(Mandatory)][double]$SamplesPerBit,
    [ValidateRange(0,255)][int]$Low,
    [ValidateRange(0,255)][int]$High,
    [ValidateRange(1,120)][int]$TimeoutSeconds=20,
    [ValidateRange(1,256)][int]$MaxWindows=60
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Logic.ps1')
if(!$ReturnRecording -and !$ProbeWindow){
    if([IO.Path]::GetExtension($Path) -ine '.ds213rec'){throw 'Das Ziel braucht die Endung .ds213rec.'}
    $target=[IO.Path]::GetFullPath($Path)
    if([IO.File]::Exists($target)){throw 'Die Zieldatei existiert bereits.'}
}
if(![double]::IsFinite($SamplesPerBit) -or $SamplesPerBit -lt 8 -or $SamplesPerBit -gt 512){throw 'Ungültige Samples/Bit.'}
if(!(Get-Ds213UartWindowBudget 512 $SamplesPerBit).Fits){throw 'Vorlauf und Byte passen bei dieser Abtastrate nicht in einen Messblock.'}
$analog=$Channel -in 'A','B'
if($analog -and (!$PSBoundParameters.ContainsKey('Low') -or !$PSBoundParameters.ContainsKey('High') -or $High-$Low -lt 4)){throw 'Analoge UART-Spur braucht zwei gültige ADC-Schwellen.'}
Add-Type -Path (Join-Path $PSScriptRoot 'Ds213LocalPipe.cs')
function Take-Block {
    $q=[Ds213LocalPipe]::Call('{"Action":"capture","Arguments":{}}') | ConvertFrom-Json -DateKind String
    if(!$q.Ok -or $q.Demo -or !$q.Capture -or !$q.Frame.Running){throw ('Keine laufende Live-Aufnahme: '+$q.Error)}
    $raw=ConvertTo-Ds213Recording $q.Capture
    if($raw.Format -cne 'ds213.raw-mixed.v1' -or $raw.Origin -cne 'device-window'){throw 'Echte A/B/C/D-Messaufnahme erforderlich.'}
    if($analog -and $raw.('Coupling'+$Channel) -notin 1,3){throw ('CH '+$Channel+' muss auf DC stehen.')}
    $raw
}
$mutex=[Threading.Mutex]::new($false,'Local\DS213-Studio-Series-v1')
$locked=$false
try {
    try{$locked=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$locked=$true}
    if(!$locked){throw 'Es läuft bereits eine DS213-Aufnahme in dieser Windows-Sitzung.'}
    $baseline=Take-Block
    $largest=[int]$baseline.Count
    $budget=Get-Ds213UartWindowBudget $largest $SamplesPerBit
    # Short windows do occur transiently. Check bounded observations rather than
    # trusting either the schema maximum or one oddly short initial frame.
    for($probe=0;!$budget.Fits -and $probe -lt 4;$probe++){
        $sample=Take-Block
        if($sample.Publication -lt $baseline.Publication){throw 'Messzähler zurückgesetzt. Aufnahme neu starten.'}
        foreach($key in 'TimebaseIndex','RangeA','RangeB','CouplingA','CouplingB','PositionA','PositionB'){
            if($sample.$key -ne $baseline.$key){throw 'Die Einstellungen wurden während der Vorprüfung geändert.'}
        }
        $baseline=$sample
        $largest=[Math]::Max($largest,[int]$sample.Count)
        $budget=Get-Ds213UartWindowBudget $largest $SamplesPerBit
    }
    if(!$budget.Fits -or $ProbeWindow){
        [ordered]@{Saved=$false;Checked=$true;Channel=$Channel;Budget=$budget}|ConvertTo-Json -Depth 4 -Compress
        if(!$budget.Fits){exit 3}
        exit 0
    }
    $last=$baseline.Publication
    $deadline=[Diagnostics.Stopwatch]::StartNew()
    $windows=0;$short=0
    for($i=0;$i -lt $MaxWindows -and $deadline.Elapsed.TotalSeconds -lt $TimeoutSeconds;$i++){
        $rec=Take-Block
        if($deadline.Elapsed.TotalSeconds -ge $TimeoutSeconds){break}
        if($rec.Publication -lt $last){throw 'Messzähler zurückgesetzt. Aufnahme neu starten.'}
        if($rec.Publication -eq $last){Start-Sleep -Milliseconds 100;continue}
        $last=$rec.Publication;$windows++
        foreach($key in 'TimebaseIndex','RangeA','RangeB','CouplingA','CouplingB','PositionA','PositionB'){
            if($rec.$key -ne $baseline.$key){throw 'Die Einstellungen wurden während der Suche geändert.'}
        }
        $largest=[Math]::Max($largest,[int]$rec.Count)
        if($rec.Count -lt $budget.Required){$short++;continue}
        $bits=[byte[]]$rec.$Channel
        if($analog){$bits=[byte[]]@(Convert-Ds213UartAnalogBits $bits $Low $High)}
        $hit=Find-Ds213UartStartWindow -Bits $bits -SamplesPerBit $SamplesPerBit
        if(!$hit){continue}
        if($ReturnRecording){
            [ordered]@{Saved=$false;Found=$true;Channel=$Channel;Windows=$windows;Capture=$rec}|ConvertTo-Json -Depth 6 -Compress
            exit 0
        }
        Export-Ds213Recording $rec $target
        $saved=Import-Ds213Recording $target
        if($saved.Publication -ne $rec.Publication -or ($saved.$Channel -join ',') -cne ($rec.$Channel -join ',')){throw 'Gespeicherte Aufnahme konnte nicht bestätigt werden.'}
        [ordered]@{Saved=$true;Channel=$Channel;Windows=$windows;Publication=$rec.Publication;Count=$rec.Count;Start=$hit.Start;IdleBefore=$hit.IdleBefore;SamplesAfter=$hit.SamplesAfter;FirstByte=$hit.Byte;Path=$target}|ConvertTo-Json -Compress
        exit 0
    }
    [ordered]@{Saved=$false;Channel=$Channel;Windows=$windows;TooShort=$short;Budget=(Get-Ds213UartWindowBudget $largest $SamplesPerBit);Reason='Kein vollständiger UART-Start mit Leerlauf im selben Messblock.'}|ConvertTo-Json -Compress
    exit 2
}finally{
    if($locked){$mutex.ReleaseMutex()}
    $mutex.Dispose()
}