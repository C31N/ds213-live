# Resolve paths against PowerShell's current provider location, never the process working directory.
function Resolve-Ds213FileSystemPath([string]$Path) {
    if([string]::IsNullOrWhiteSpace($Path)){throw 'Dateipfad fehlt.'}
    $provider=$null;$drive=$null
    $resolved=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path,[ref]$provider,[ref]$drive)
    if(!$provider -or $provider.Name -ne 'FileSystem'){throw 'Ein Dateisystempfad ist erforderlich.'}
    if(![IO.Path]::IsPathFullyQualified($resolved)){throw 'Dateipfad ist nicht eindeutig.'}
    $resolved
}
# Single-window recordings. The raw counts and host receipt time are not calibration.
function ConvertTo-Ds213Recording {
    param([Parameter(Mandatory)]$Data)
    $d=if($Data -is [Collections.IDictionary]){$Data}else{
        $t=[ordered]@{}; foreach($p in $Data.PSObject.Properties){$t[$p.Name]=$p.Value};$t
    }
    $keys=@('Format','Origin','ReceivedUtc','Publication','Count','TimebaseIndex','RangeA','CouplingA','RangeB','CouplingB','PositionA','PositionB','A','B')
    $mixed=$d.Format -ceq 'ds213.raw-mixed.v1'
    if($mixed){$keys+=@('C','D')}
    if($d.psbase.Count -ne $keys.Count){throw 'Unerwartete Aufnahmedaten.'}
    foreach($k in $keys){if(!$d.Contains($k)){throw ('Fehlendes Feld: '+$k)}}
    if($d.Format -isnot [string] -or $d.Origin -isnot [string] -or
       $d.Format -cnotin 'ds213.raw-pair.v1','ds213.raw-mixed.v1' -or $d.Origin -cnotin 'device-window','demo' -or $d.ReceivedUtc -isnot [string]){
        throw 'Unbekanntes Aufnahmeformat.'
    }
    $time=[datetimeoffset]::MinValue
    if(![datetimeoffset]::TryParseExact($d.ReceivedUtc,'O',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$time) -or $time.Offset -ne [timespan]::Zero){throw 'Ungültige UTC-Empfangszeit.'}
    function N($v,[long]$lo,[long]$hi) {
        if(($v -isnot [int] -and $v -isnot [long] -and $v -isnot [byte] -and $v -isnot [uint16]) -or $v -lt $lo -or $v -gt $hi){throw 'Aufnahme enthält einen Wert außerhalb des Formats.'}
        [long]$v
    }
    $n=N $d.Count 16 512
    $o=[ordered]@{
        Format=$d.Format; Origin=$d.Origin; ReceivedUtc=$time.UtcDateTime.ToString('O')
        Publication=(N $d.Publication 0 4294967295); Count=$n; TimebaseIndex=(N $d.TimebaseIndex 0 21)
        RangeA=(N $d.RangeA 0 9); CouplingA=(N $d.CouplingA 0 4)
        RangeB=(N $d.RangeB 0 9); CouplingB=(N $d.CouplingB 0 4)
        PositionA=(N $d.PositionA 5 195); PositionB=(N $d.PositionB 5 195)
    }
    foreach($k in $keys.Where({$_ -cin 'A','B','C','D'})){
        if(($d[$k] -isnot [Array] -and $d[$k] -isnot [Collections.IList]) -or $d[$k].Count -ne $n){throw 'Kanal ist unvollständig.'}
        $max=if($k -cin 'C','D'){1}else{255}; $o[$k]=[byte[]]@(foreach($x in $d[$k]){N $x 0 $max})
    }
    [pscustomobject]$o
}
# Reject ambiguous JSON before PowerShell silently collapses duplicate fields.
function Assert-Ds213UniqueJsonProperties([Text.Json.JsonElement]$Element) {
    if($Element.ValueKind -eq [Text.Json.JsonValueKind]::Object) {
        $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($prop in $Element.EnumerateObject()){
            if(!$names.Add($prop.Name)){throw 'Doppeltes JSON-Feld in der Aufnahme oder Serie.'}
            Assert-Ds213UniqueJsonProperties $prop.Value
        }
    }elseif($Element.ValueKind -eq [Text.Json.JsonValueKind]::Array){
        foreach($value in $Element.EnumerateArray()){Assert-Ds213UniqueJsonProperties $value}
    }
}
function Import-Ds213Recording([string]$Path) {
    $stream=[IO.File]::Open((Resolve-Ds213FileSystemPath $Path),'Open','Read','Read')
    try{
        if($stream.Length -lt 2 -or $stream.Length -gt 32768){throw 'Dateigröße der Aufnahme ist ungültig.'}
        $sr=[IO.StreamReader]::new($stream,[Text.UTF8Encoding]::new($false,$true))
        try{$json=$sr.ReadToEnd()}finally{$sr.Dispose()}
    }finally{$stream.Dispose()}
    $doc=[Text.Json.JsonDocument]::Parse($json)
    try{
        Assert-Ds213UniqueJsonProperties $doc.RootElement
        $d=ConvertFrom-Json $json -AsHashtable -Depth 4 -ErrorAction Stop
        if($d -is [Collections.IDictionary] -and $d.Contains('ReceivedUtc')){
            # Recover exact string: older PowerShell auto-converts ISO timestamps.
            $prop=$doc.RootElement.GetProperty('ReceivedUtc')
            if($prop.ValueKind -ne 'String'){throw 'Ungültige Empfangszeit.'}
            $d.ReceivedUtc=$prop.GetString()
        }
    }finally{$doc.Dispose()}
    if($d -isnot [Collections.IDictionary]){throw 'Aufnahme ist kein JSON-Objekt.'}
    ConvertTo-Ds213Recording $d
}
function Write-Ds213AtomicText([string]$Path,[string]$Value,[switch]$Overwrite){
    $dest=Resolve-Ds213FileSystemPath $Path
    $temp=[IO.Path]::Combine([IO.Path]::GetDirectoryName($dest),'.ds213-'+[guid]::NewGuid().ToString('N')+'.tmp')
    try{
        $f=[IO.FileStream]::new($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{
            $bytes=[Text.UTF8Encoding]::new($false).GetBytes($Value)
            $f.Write($bytes,0,$bytes.Length)
            $f.Flush($true)
        }finally{$f.Dispose()}
        [IO.File]::Move($temp,$dest,[bool]$Overwrite)
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}
# Protocol exports use the same no-clobber atomic writer as raw captures.
function Export-Ds213ProtocolCsv([object[]]$Events,[string]$Path){
    if(!$Events.Count){throw 'Keine Ereignisse fuer CSV.'}
    $text=($Events | ConvertTo-Csv -NoTypeInformation -ErrorAction Stop) -join [Environment]::NewLine
    Write-Ds213AtomicText $Path ($text+[Environment]::NewLine)
}
function Export-Ds213Recording($Data,[string]$Path,[switch]$Overwrite){
    $p=ConvertTo-Ds213Recording $Data
    Write-Ds213AtomicText $Path (ConvertTo-Json $p -Depth 4 -Compress) -Overwrite:$Overwrite
}
function Export-Ds213RecordingCsv($Data,[string]$Path,[switch]$Overwrite){
    $p=ConvertTo-Ds213Recording $Data
    $s=[Text.StringBuilder]::new()
    $mixed=$p.Format -ceq 'ds213.raw-mixed.v1'
    $null=$s.AppendLine($(if($mixed){'sample_index,a_adc_count,b_adc_count,c_logic,d_logic'}else{'sample_index,a_adc_count,b_adc_count'}))
    for($i=0;$i -lt $p.Count;$i++){
        $line='{0},{1},{2}' -f $i,$p.A[$i],$p.B[$i]
        if($mixed){$line+=(',{0},{1}' -f $p.C[$i],$p.D[$i])}
        $null=$s.AppendLine($line)
    }
    Write-Ds213AtomicText $Path $s.ToString() -Overwrite:$Overwrite
}
function Get-Ds213RawStats([byte[]]$Values,[int]$Start,[int]$End){
    if($Start -lt 0 -or $End -lt $Start -or $End -ge $Values.Count){throw 'Ungültiger Analysebereich.'}
    $lo=255;$hi=0;$sum=0.0;$sq=0.0
    for($i=$Start;$i -le $End;$i++){
        $v=[int]$Values[$i]; $lo=[Math]::Min($lo,$v); $hi=[Math]::Max($hi,$v);$sum+=$v;$sq+=$v*$v
    }
    $n=$End-$Start+1
    [pscustomobject]@{Minimum=$lo;Maximum=$hi;PeakToPeak=$hi-$lo;Mean=$sum/$n;RawRms=[Math]::Sqrt($sq/$n)}
}
function New-Ds213DemoRecording {
    $a=[byte[]]@(0..352 | ForEach-Object {if($_ -eq 139){255}elseif($_%52 -lt 26){158}else{74}})
    $b=[byte[]]@(0..352 | ForEach-Object {if(($_+4)%52 -lt 26){137}else{100}})
    ConvertTo-Ds213Recording ([ordered]@{
        Format='ds213.raw-pair.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1
        Count=353;TimebaseIndex=15;RangeA=7;CouplingA=1;RangeB=7;CouplingB=1;PositionA=95;PositionB=95;A=$a;B=$b
    })
}

function Get-Ds213Comparison {
    param([Parameter(Mandatory)]$Primary,[Parameter(Mandatory)]$Reference)
    $keys=[ordered]@{
        Format='Kanalformat'; Origin='Quelle (Demo/Gerät)';Count='Punktzahl';TimebaseIndex='Zeitbasis-Einstellung'
        RangeA='Bereich A';CouplingA='Kopplung A';PositionA='Position A'
        RangeB='Bereich B';CouplingB='Kopplung B';PositionB='Position B'
    }
    $different=@(foreach($k in $keys.Keys){if($Primary.$k -cne $Reference.$k){$keys[$k]}})
    [pscustomobject]@{CanOverlay=$different.Count -eq 0; Differences=[string[]]$different}
}
function Get-Ds213Overlap {
    param([int]$Count,[int]$Shift)
    if($Count -notin 16..512 -or $Shift -le -$Count -or $Shift -ge $Count){
        throw 'Verschiebung hätte keine gemeinsamen Sampleindizes.'
    }
    [pscustomobject]@{
        First=[Math]::Max(0,$Shift)
        Last=[Math]::Min($Count-1,$Count-1+$Shift)
    }
}
function Get-Ds213ComparisonCursor {
    param($Primary,$Reference,[int]$Index,[int]$Shift=0)
    if(!(Get-Ds213Comparison $Primary $Reference).CanOverlay){throw 'Kein gemeinsamer Rohwertvergleich bei abweichenden Metadaten.'}
    if($Index -lt 0 -or $Index -ge $Primary.Count){throw 'Vergleichsindex außerhalb der Aufnahme.'}
    $overlap=Get-Ds213Overlap -Count $Primary.Count -Shift $Shift
    if($Index -lt $overlap.First -or $Index -gt $overlap.Last){
        $result=[ordered]@{Index=$Index;ReferenceIndex=$null;HasReference=$false;A=$null;B=$null}
        if($Primary.Format -ceq 'ds213.raw-mixed.v1'){foreach($k in 'C','D'){$result[$k+'Primary']=$null;$result[$k+'Reference']=$null;$result[$k+'Matches']=$null}}
        return [pscustomobject]$result
    }
    $j=$Index-$Shift
    $result=[ordered]@{Index=$Index;ReferenceIndex=$j;HasReference=$true;
        A=([int]$Primary.A[$Index]-[int]$Reference.A[$j])
        B=([int]$Primary.B[$Index]-[int]$Reference.B[$j])
    }
    if($Primary.Format -ceq 'ds213.raw-mixed.v1'){
        foreach($k in 'C','D'){
            $result[$k+'Primary']=[int]$Primary.$k[$Index];$result[$k+'Reference']=[int]$Reference.$k[$j]
            $result[$k+'Matches']=$result[$k+'Primary'] -eq $result[$k+'Reference']
        }
    }
    [pscustomobject]$result
}

function Get-Ds213PeriodHint([byte[]]$Values,[int]$Start,[int]$End){
    if($Start -lt 0 -or $End -lt $Start -or $End -ge $Values.Count){throw 'Ungültiger Analysebereich.'}
    $hint=[pscustomobject]@{Status='FewCycles';Samples=$null;Cycles=0}
    $n=$End-$Start+1
    # Three complete intervals with at least eight samples each need 25 points.
    if($n -lt 25){return $hint}
    $sorted=@($Values[$Start..$End] | Sort-Object)
    $edge=[int][Math]::Floor(0.05*($n-1))
    $min=[int]$sorted[$edge];$max=[int]$sorted[$n-1-$edge]
    if($max-$min -lt 12){$hint.Status='LowContrast';return $hint}
    if($min -eq 0 -or $max -eq 255){$hint.Status='AtLimit';return $hint}
    $low=$min+0.35*($max-$min);$high=$min+0.65*($max-$min)
    $state=0;$up=-1;$down=-1
    $u=[Collections.Generic.List[int]]::new();$d=[Collections.Generic.List[int]]::new()
    # Three-point median prevents one isolated ADC spike from adding a crossing.
    for($i=$Start+1;$i -lt $End;$i++){
        $x=[int]$Values[$i-1];$y=[int]$Values[$i];$z=[int]$Values[$i+1]
        $v=$x+$y+$z-[Math]::Min([Math]::Min($x,$y),$z)-[Math]::Max([Math]::Max($x,$y),$z)
        if($v -le $low){
            if($state -eq 1){if($down -ge 0){$d.Add($i-$down)};$down=$i}
            $state=-1
        }elseif($v -ge $high){
            if($state -eq -1){if($up -ge 0){$u.Add($i-$up)};$up=$i}
            $state=1
        }
    }
    $hint.Cycles=[Math]::Min($u.Count,$d.Count)
    if($hint.Cycles -lt 3){return $hint}
    $all=@(@($u.ToArray())+@($d.ToArray()) | Sort-Object)
    if($all[0] -lt 8){$hint.Status='Coarse';return $hint}
    $a=[int][Math]::Floor(($all.Count-1)/2);$b=[int][Math]::Floor($all.Count/2)
    $med=($all[$a]+$all[$b])/2.0
    $tol=[Math]::Max(1,0.05*$med)
    if($med-$all[0] -gt $tol -or $all[-1]-$med -gt $tol){$hint.Status='Irregular';return $hint}
    $hint.Status='Candidate';$hint.Samples=$med
    $hint
}
