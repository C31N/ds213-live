function ConvertFrom-Ds213LocalCommand {
    param([Parameter(Mandatory)][string]$Json)
    if([Text.Encoding]::UTF8.GetByteCount($Json) -gt 1024){throw 'Anfrage zu gross.'}
    # ConvertFrom-Json alone silently accepts exact duplicate member names.
    # Inspect the original JSON before selecting any action or probe acknowledgement.
    function Assert-UniqueControlJson([Text.Json.JsonElement]$element){
        if($element.ValueKind -eq [Text.Json.JsonValueKind]::Object){
            $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach($property in $element.EnumerateObject()){
                if(!$names.Add($property.Name)){throw 'Mehrdeutige Steuerschnittstellen-Anfrage.'}
                Assert-UniqueControlJson $property.Value
            }
        }elseif($element.ValueKind -eq [Text.Json.JsonValueKind]::Array){
            foreach($item in $element.EnumerateArray()){Assert-UniqueControlJson $item}
        }
    }
    $doc=[Text.Json.JsonDocument]::Parse($Json)
    try{
        Assert-UniqueControlJson $doc.RootElement
        $d=ConvertFrom-Json -InputObject $Json -AsHashtable -Depth 4 -ErrorAction Stop
    }finally{$doc.Dispose()}
    if($d -isnot [System.Collections.IDictionary] -or $d.Count -ne 2 -or !$d.Contains('Action') -or !$d.Contains('Arguments') -or $d.Action -isnot [string] -or $d.Arguments -isnot [System.Collections.IDictionary]){
        throw 'Ungültige Anfrage.'
    }
    $a=$d.Arguments
    $clean=@{}
    function Number-In([string]$key,[int]$min,[int]$max){
        if(!$a.Contains($key) -or ($a[$key] -isnot [long] -and $a[$key] -isnot [int]) -or $a[$key] -lt $min -or $a[$key] -gt $max){throw "Ungültiger Wert: $key"}
        [int]$a[$key]
    }
    switch -CaseSensitive ($d.Action) {
        frame { $kind='Frame' }
        capture { $kind='Capture' }
        run { $kind='Run' }
        hold { $kind='Hold' }
        timebase { $kind='Timebase';$clean.Index=Number-In Index 0 21 }
        input {
            $kind='Input'
            $clean.Channel=Number-In Channel 0 1
            $clean.RangeIndex=Number-In RangeIndex 0 9
            $clean.CouplingCode=Number-In CouplingCode 1 4
            if($a.Contains('ProbeSwitchMatches')){
                if($a.ProbeSwitchMatches -isnot [bool]){throw 'Tastkopf-Bestätigung muss boolesch sein.'}
                $clean.ProbeSwitchMatches=$a.ProbeSwitchMatches
            }
        }
        trigger { $kind='Trigger';$clean.Source=Number-In Source 0 3;$clean.Edge=Number-In Edge 0 1 }
        position { $kind='Position';$clean.Channel=Number-In Channel 0 1;$clean.Position=Number-In Position 5 195 }
        default {throw 'Aktion nicht unterstützt.'}
    }
    if($clean.Count -ne $a.Count){throw 'Unerwartete Parameter.'}
    [pscustomobject]@{Kind=$kind;Arguments=$clean}
}
