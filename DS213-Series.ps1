# Ordered requests, not a sampled continuous time axis.
function ConvertTo-Ds213Series($Data){
    $keys=@('Format','Source','RequestedSlots','Entries')
    function As-Map($obj){
        if($obj -is [Collections.IDictionary]){return $obj}
        if($obj -isnot [pscustomobject]){throw 'Ungültiges Serienobjekt.'}
        $m=[ordered]@{};foreach($p in $obj.PSObject.Properties){$m[$p.Name]=$p.Value};$m
    }
    function Check-Keys($map,$expected){
        if($map.psbase.Count -ne $expected.Count){throw 'Unerwartete Serienfelder.'}
        foreach($k in $expected){if(!$map.Contains($k)){throw "Fehlendes Serienfeld: $k"}}
    }
    $d=As-Map $Data
    Check-Keys $d $keys
    if($d.Format -isnot [string] -or $d.Format -cne 'ds213.window-series.v1' -or
       $d.Source -isnot [string] -or $d.Source -cnotin 'device-window','demo','files' -or
       ($d.RequestedSlots -isnot [int] -and $d.RequestedSlots -isnot [long]) -or $d.RequestedSlots -notin 1..64 -or
       $d.Entries -isnot [Collections.IList] -or $d.Entries.Count -lt 1 -or $d.Entries.Count -gt $d.RequestedSlots){throw 'Ungültiger Serienkopf.'}
    $list=[Collections.Generic.List[object]]::new()
    $slot=0
    foreach($entry in $d.Entries){
        $m=As-Map $entry
        Check-Keys $m @('Slot','Status','Capture')
        $slot++
        if(($m.Slot -isnot [int] -and $m.Slot -isnot [long]) -or $m.Slot -ne $slot -or
           $m.Status -isnot [string] -or $m.Status -cnotin 'captured','not-read','same-publication','counter-reset'){
            throw 'Ungültige Reihenfolge oder ungültiger Abrufstatus.'
        }
        $c=$null
        if($m.Status -ceq 'captured'){
            $c=ConvertTo-Ds213Recording $m.Capture
            if($d.Source -ne 'files' -and $c.Origin -cne $d.Source){throw 'Demo und reale Messdaten vermischt.'}
        }elseif($null -ne $m.Capture){throw 'Ein fehlender Abruf darf keine Samples enthalten.'}
        $list.Add([pscustomobject][ordered]@{Slot=$slot;Status=$m.Status;Capture=$c})
    }
    [pscustomobject][ordered]@{Format='ds213.window-series.v1';Source=$d.Source;RequestedSlots=[int]$d.RequestedSlots;Entries=$list.ToArray()}
}
function Import-Ds213Series([string]$Path) {
    $stream=[IO.File]::Open((Resolve-Ds213FileSystemPath $Path),'Open','Read','Read')
    try{
        if($stream.Length -lt 2 -or $stream.Length -gt 524288){throw 'Dateigröße der Serie ist ungültig.'}
        $sr=[IO.StreamReader]::new($stream,[Text.UTF8Encoding]::new($false,$true))
        try{$json=$sr.ReadToEnd()}finally{$sr.Dispose()}
    }finally{$stream.Dispose()}
    $doc=[Text.Json.JsonDocument]::Parse($json)
    try{
        Assert-Ds213UniqueJsonProperties $doc.RootElement
        $d=ConvertFrom-Json $json -AsHashtable -Depth 7 -ErrorAction Stop
        if($d -is [Collections.IDictionary] -and $d.Entries -is [Collections.IList] -and $d.Entries.Count -le 64){
            $raw=$doc.RootElement.GetProperty('Entries')
            for($i=0;$i -lt $d.Entries.Count;$i++){
                if($d.Entries[$i] -isnot [Collections.IDictionary] -or $d.Entries[$i].Capture -isnot [Collections.IDictionary]){continue}
                $ts=$raw[$i].GetProperty('Capture').GetProperty('ReceivedUtc')
                if($ts.ValueKind -ne 'String'){throw 'Ungültige Empfangszeit in der Serie.'}
                $d.Entries[$i].Capture.ReceivedUtc=$ts.GetString()
            }
        }
        ConvertTo-Ds213Series $d
    }finally{$doc.Dispose()}
}
function Export-Ds213Series($Series,[string]$Path,[switch]$Overwrite){
    $clean=ConvertTo-Ds213Series $Series
    Write-Ds213AtomicText $Path (ConvertTo-Json $clean -Compress -Depth 8) -Overwrite:$Overwrite
}
function New-Ds213SeriesFromFiles([string[]]$Paths){
    if($Paths.Count -notin 1..64){throw 'Wähle zwischen 1 und 64 Aufnahmedateien.'}
    $captures=@(foreach($p in $Paths){Import-Ds213Recording $p})
    $i=0
    $result=@(foreach($c in ($captures | Sort-Object ReceivedUtc -Stable)){
        $i++;[pscustomobject]@{Slot=$i;Status='captured';Capture=$c}
    })
    ConvertTo-Ds213Series ([ordered]@{Format='ds213.window-series.v1';Source='files';RequestedSlots=$result.Count;Entries=$result})
}
