[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [ValidateRange(1,64)][int]$Count=10,
    [ValidateRange(350,10000)][int]$PauseMs=800,
    [switch]$Demo
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Series.ps1')
$Path=Resolve-Ds213FileSystemPath $Path
if([IO.Path]::GetExtension($Path) -ine '.ds213series'){throw 'Das Ziel braucht die Endung .ds213series.'}
if([IO.File]::Exists($Path)){throw 'Die Zieldatei existiert bereits.'}
if(!$Demo){Add-Type -Path (Join-Path $PSScriptRoot 'Ds213LocalPipe.cs')}
$mutex=[Threading.Mutex]::new($false,'Local\DS213-Studio-Series-v1')
try {
    try{$locked=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$locked=$true}
    if(!$locked){throw 'Es läuft bereits eine DS213-Aufnahmeserie in dieser Windows-Sitzung.'}
$entries=[Collections.Generic.List[object]]::new()
$series=[ordered]@{Format='ds213.window-series.v1';Source=$(if($Demo){'demo'}else{'device-window'});RequestedSlots=$Count;Entries=$entries}
$previous=$null
$written=$false
for($i=1;$i -le $Count;$i++){
    $capture=$null;$status='not-read';$stop=$false
    if($Demo){
        if($i -ne 3){$capture=New-Ds213DemoRecording; $capture.Publication=$i}
    }else{
        try{
            $json=[Ds213LocalPipe]::Call('{"Action":"capture","Arguments":{}}')
            # Keep JSON's original UTC text on PowerShell versions that parse dates automatically.
            $doc=[Text.Json.JsonDocument]::Parse($json)
            try {
                Assert-Ds213UniqueJsonProperties $doc.RootElement
                $root=$doc.RootElement
                if($root.ValueKind -ne 'Object' -or $root.GetProperty('Ok').ValueKind -ne 'True' -or $root.GetProperty('Demo').ValueKind -ne 'False'){$stop=$true}
                else {
                    $r=ConvertFrom-Json $json -Depth 9 -ErrorAction Stop
                    if(!$r.Capture){$stop=$true}
                    else {
                        $stamp=$root.GetProperty('Capture').GetProperty('ReceivedUtc')
                        if($stamp.ValueKind -ne 'String'){throw 'Invalid receipt time in local capture.'}
                        $r.Capture.ReceivedUtc=$stamp.GetString()
                        $capture=ConvertTo-Ds213Recording $r.Capture
                        if($capture.Origin -cne 'device-window'){throw 'Invalid origin in local capture.'}
                    }
                }
            }finally{$doc.Dispose()}
        }catch{$stop=$true;$capture=$null}
    }
    if($capture){
        if($null -ne $previous -and $capture.Publication -lt $previous){$capture=$null;$status='counter-reset';$stop=$true}
        elseif($null -ne $previous -and $capture.Publication -eq $previous){$capture=$null;$status='same-publication'}
        else{$previous=$capture.Publication;$status='captured'}
    }
    $entries.Add([pscustomobject][ordered]@{Slot=$i;Status=$status;Capture=$capture})
    Export-Ds213Series $series $Path -Overwrite:$written
    $written=$true
    if($stop){break}
    if($i -lt $Count -and !$Demo){Start-Sleep -Milliseconds $PauseMs}
}
$result=Import-Ds213Series $Path
$captured=@($result.Entries | Where-Object Status -eq 'captured').Count
[pscustomobject]@{Saved=$true;Captured=$captured;Entries=$result.Entries.Count;Requested=$Count;Path=$Path} | ConvertTo-Json -Compress
if($stop -or $captured -eq 0 -or $result.Entries.Count -lt $Count){exit 2}

}finally{
    if($locked){$mutex.ReleaseMutex()}
    $mutex.Dispose()
}