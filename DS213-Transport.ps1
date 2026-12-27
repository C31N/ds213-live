# Local-only adapter. Dot-source from the dashboard or a Windows PowerShell console.
function Open-Ds213 {
    if (-not ('Ds213WinUsbHost' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'Ds213WinUsbHost.cs') -ErrorAction Stop
    }
    [Ds213WinUsbHost]::new()
}
function Close-Ds213($Device) {
    if ($null -ne $Device) { $Device.Dispose() }
}
function Invoke-Ds213Usb {
    param($Device,[byte]$Op,[byte]$A=0,[byte]$B=0,[byte]$C=0,[int[]]$AllowStatus=@(0))
    $reply=$Device.Exchange([byte[]](68,83,1,$Op,$A,$B,$C,0))
    if ($reply[4] -ne 0 -and $reply[4] -notin $AllowStatus) {
        $ex=[InvalidOperationException]::new("DS213: Befehl $Op abgelehnt (Code $($reply[4])).")
        $ex.Data['DS213Status']=[int]$reply[4]
        throw $ex
    }
    return ,$reply
}
function Read-Ds213Input {
    param($Device,[byte]$Channel)
    $i=Invoke-Ds213Usb $Device 12 $Channel
    if($i.Length -ne 9 -or $i[7] -gt 9 -or $i[8] -gt 4){throw 'Unerwartete Eingangsdaten'}
    [pscustomobject]@{RangeIndex=[int]$i[7];CouplingCode=[int]$i[8]}
}
function Read-Ds213Telemetry {
    param($Device,[byte]$Channel)
    $r=Invoke-Ds213Usb $Device 14 $Channel
    if($r.Length -ne 13 -or $r[7] -gt 1 -or $r[8] -lt 5 -or $r[8] -gt 195){throw 'Unerwarteter Gerätestatus für Vavg'}
    $v=$null
    if($r[7]){$v=[BitConverter]::ToInt32($r,9)/1000000.0}
    [pscustomobject]@{Position=[int]$r[8];Vavg=$v}
}
function Read-Ds213FrameCore {
    param([Parameter(Mandatory)]$Device)
    $f=[ordered]@{
        State='Locked'; A=[byte[]]@(); B=[byte[]]@(); TimebaseIndex=$null; Running=$false
        InputA=$null;InputB=$null;PositionA=$null;PositionB=$null;VavgA=$null;VavgB=$null
        SupportsTelemetry=($Device.Revision -in 0x23,0x24); SupportsInput=($Device.Revision -in 0x22,0x23,0x24)
    }
    $i=Invoke-Ds213Usb $Device 1
    if($i.Length -ne 9 -or $i[7] -gt 1 -or $i[8] -ne 2){throw 'USB-Profil antwortet nicht wie erwartet'}
    if(!$i[7]){return [pscustomobject]$f}
    $f.State='Ready'
    $s=Invoke-Ds213Usb $Device 2
    if($s.Length -ne 11 -or $s[7] -gt 1 -or $s[8] -gt 21){throw 'Unerwarteter Messstatus'}
    $f.Running=[bool]$s[7]; $f.TimebaseIndex=[int]$s[8]
    if($f.SupportsInput){$f.InputA=Read-Ds213Input $Device 0; $f.InputB=Read-Ds213Input $Device 1}
    $n=[int]$s[9]+256*[int]$s[10]
    if($n -gt 512){throw 'Messfenster zu groß'}
    if($n -ge 16 -and $f.Running){
        $a=Invoke-Ds213Usb $Device 3 0 ($n -band 255) ($n -shr 8) (4,5)
        Start-Sleep -Milliseconds 125
        $b=Invoke-Ds213Usb $Device 3 1 ($n -band 255) ($n -shr 8) (4,5)
        Start-Sleep -Milliseconds 125
        if($a[4] -eq 0 -and $b[4] -eq 0 -and $a.Length -eq (7+$n) -and $b.Length -eq (7+$n)){
            $f.A=[byte[]]$a[7..($n+6)]; $f.B=[byte[]]$b[7..($n+6)]; $f.State='Live'
        }
    }
    if($f.SupportsTelemetry){
        $ta=Read-Ds213Telemetry $Device 0; $tb=Read-Ds213Telemetry $Device 1
        $f.PositionA=$ta.Position; $f.PositionB=$tb.Position
        if($f.State -eq 'Live'){$f.VavgA=$ta.Vavg;$f.VavgB=$tb.Vavg}
    }
    [pscustomobject]$f
}
function Read-Ds213Trigger {
    param([Parameter(Mandatory)]$Device)
    if($Device.Revision -ne 0x27){throw 'Triggerstatus erfordert Laborprofil 0227.'}
    $r=Invoke-Ds213Usb $Device 18 255
    if($r.Length -ne 11 -or $r[7] -gt 3 -or $r[8] -gt 8 -or $r[9] -gt 3 -or $r[10] -gt 1){throw 'Triggerantwort ungültig.'}
    [pscustomobject]@{Source=[int]$r[7]; Type=[int]$r[8]; Sync=[int]$r[9]; Running=[bool]$r[10]}
}
function Read-Ds213FastFrame {
    param([Parameter(Mandatory)]$Device)
    $f=[ordered]@{
        State='Ready'; A=[byte[]]@(); B=[byte[]]@(); OriginalSamples=0; TimebaseIndex=$null; Running=$false
        InputA=$null;InputB=$null;PositionA=$null;PositionB=$null;VavgA=$null;VavgB=$null
        Trigger=$null;SupportsTrigger=($Device.Revision -eq 0x27)
        SupportsTelemetry=$true;SupportsInput=$true;CableMode=$true;SupportsCapture=($Device.Revision -in 0x25,0x26,0x27);SupportsLogicCapture=($Device.Revision -in 0x26,0x27)
    }
    $r=Invoke-Ds213Usb $Device 15 240 0 0 (2,4,5)
    if($r[4] -ne 0){
        if($r.Length -ne 7){throw 'Unerwartete Antwort ohne Messblock'}
        $f.State=if($r[4] -eq 2){'Locked'}else{'Ready'}
        return [pscustomobject]$f
    }
    if($r.Length -lt 28){throw 'Zu kleiner Messblock'}
    $n=[int]$r[24]+256*[int]$r[25]
    $source=[int]$r[26]+256*[int]$r[27]
    if($n -gt 240 -or $source -gt 512 -or ($n -gt 0 -and $n -lt 16) -or
       $n -ne [Math]::Min(240,$source) -or $r.Length -ne (28+2*$n) -or
       $r[7] -gt 1 -or $r[8] -gt 21 -or $r[9] -gt 9 -or $r[10] -gt 4 -or
       $r[11] -gt 9 -or $r[12] -gt 4 -or $r[13] -notin 5..195 -or
       $r[14] -notin 5..195 -or $r[15] -gt 3 -or (!$r[7] -and $n) -or (!$n -and $r[15])){
        throw 'Gekoppelter Messblock inkonsistent'
    }
    $f.Running=[bool]$r[7];$f.TimebaseIndex=[int]$r[8]
    $f.InputA=[pscustomobject]@{RangeIndex=[int]$r[9];CouplingCode=[int]$r[10]}
    $f.InputB=[pscustomobject]@{RangeIndex=[int]$r[11];CouplingCode=[int]$r[12]}
    $f.PositionA=[int]$r[13];$f.PositionB=[int]$r[14]
    if($f.SupportsTrigger){$f.Trigger=Read-Ds213Trigger $Device}
    $f.OriginalSamples=$source
    if($n -ge 16){
        $f.A=[byte[]]$r[28..(27+$n)];$f.B=[byte[]]$r[(28+$n)..(27+2*$n)];$f.State='Live'
        if($r[15] -band 1){$f.VavgA=[BitConverter]::ToInt32($r,16)/1000000.0}
        if($r[15] -band 2){$f.VavgB=[BitConverter]::ToInt32($r,20)/1000000.0}
    }
    [pscustomobject]$f
}
function Read-Ds213Frame {
    param([Parameter(Mandatory)]$Device)
    if($Device.Revision -in 0x24,0x25,0x26,0x27){return Read-Ds213FastFrame -Device $Device}
    try { Read-Ds213FrameCore -Device $Device }
    catch {
        if($_.Exception.Data['DS213Status'] -ne 2){throw}
        # Authorization may expire between INFO and a later frame command.
        [pscustomobject]@{
            State='Locked';A=[byte[]]@();B=[byte[]]@();TimebaseIndex=$null;Running=$false
            InputA=$null;InputB=$null;PositionA=$null;PositionB=$null;VavgA=$null;VavgB=$null
            SupportsTelemetry=($Device.Revision -in 0x23,0x24);SupportsInput=($Device.Revision -in 0x22,0x23,0x24)
        }
    }
}
# Validate at the final transport boundary as well as at the GUI/pipe parser.
# Never let PowerShell's automatic integer/boolean coercion select a device setting.
function ConvertTo-Ds213ControlArguments {
    param([string]$Kind,[hashtable]$Arguments)
    if($null -eq $Arguments){throw 'Steuerparameter fehlen.'}
    $ranges=switch($Kind){
      Run {@{}}
      Hold {@{}}
      Timebase {@{Index=@(0,21)}}
      Input {@{Channel=@(0,1);RangeIndex=@(0,9);CouplingCode=@(1,4)}}
      Position {@{Channel=@(0,1);Position=@(5,195)}}
      Trigger {@{Source=@(0,3);Edge=@(0,1)}}
      default {throw 'Unbekannter Steuerbefehl.'}
    }
    $clean=@{}
    foreach($key in $ranges.Keys){
        if($Arguments.Keys -cnotcontains $key){throw "Steuerparameter fehlt: $key"}
        $value=$Arguments[$key];$range=$ranges[$key]
        $integral=($value -is [byte] -or $value -is [sbyte] -or $value -is [int16] -or $value -is [uint16] -or
                   $value -is [int] -or $value -is [uint32] -or $value -is [long] -or $value -is [uint64])
        if(!$integral -or $value -lt $range[0] -or $value -gt $range[1]){
            throw "Steuerparameter muss eine ganze Zahl im erlaubten Bereich sein: $key"
        }
        $clean[$key]=[int]$value
    }
    if($Kind -eq 'Input' -and $Arguments.Keys -ccontains 'ProbeSwitchMatches'){
        if($Arguments.ProbeSwitchMatches -isnot [bool]){throw 'Tastkopf-Bestaetigung muss boolesch sein.'}
        $clean.ProbeSwitchMatches=$Arguments.ProbeSwitchMatches
    }
    if($clean.Count -ne $Arguments.Count){throw 'Unerwartete Steuerparameter.'}
    return $clean
}

function Set-Ds213Control {
    param([Parameter(Mandatory)]$Device,[ValidateSet('Run','Hold','Timebase','Input','Position','Trigger')][string]$Kind,[hashtable]$Arguments=@{})
    $Arguments=ConvertTo-Ds213ControlArguments $Kind $Arguments
    $info=Invoke-Ds213Usb $Device 1
    if($info.Length -ne 9 -or $info[7] -ne 1){throw 'Am DS213 Quadrat und Kreis bis zum Piepton halten.'}
    switch($Kind){
      Run { $null=Invoke-Ds213Usb $Device 4 }
      Hold { $null=Invoke-Ds213Usb $Device 5 }
      Timebase {
        if(!$Arguments.ContainsKey('Index') -or [int]$Arguments.Index -notin 0..21){throw 'Zeitbasis außerhalb der Tabelle'}
        $null=Invoke-Ds213Usb $Device 9 ([byte]$Arguments.Index)
        $s=Invoke-Ds213Usb $Device 2
        if($s.Length -ne 11 -or $s[8] -ne [int]$Arguments.Index){throw 'Zeitbasis nicht bestätigt'}
      }
      Input {
        if($Device.Revision -notin 0x22,0x23,0x24,0x25,0x26,0x27 -or !$Arguments.ContainsKey('Channel') -or !$Arguments.ContainsKey('RangeIndex') -or !$Arguments.ContainsKey('CouplingCode') -or [int]$Arguments.Channel -notin 0,1 -or [int]$Arguments.RangeIndex -notin 0..9 -or [int]$Arguments.CouplingCode -notin 1..4){throw 'Ungültiger Eingang oder nicht unterstützte Firmware'}
        $c=[byte]$Arguments.Channel;$r=[byte]$Arguments.RangeIndex;$y=[byte]$Arguments.CouplingCode
        $old=Read-Ds213Input $Device $c
        if((($old.CouplingCode -gt 2) -ne ($y -gt 2)) -and !$Arguments.ProbeSwitchMatches){throw 'Tastkopfschalter am Gerät prüfen und bestätigen.'}
        $null=Invoke-Ds213Usb $Device 11 $c $r $y
        $now=Read-Ds213Input $Device $c
        if($now.RangeIndex -ne $r -or $now.CouplingCode -ne $y){throw 'Eingangseinstellung nicht bestätigt'}
      }
      Trigger {
        if($Device.Revision -ne 0x27 -or !$Arguments.ContainsKey('Source') -or !$Arguments.ContainsKey('Edge') -or $Arguments.Source -isnot [int] -or $Arguments.Edge -isnot [int] -or $Arguments.Source -notin 0..3 -or $Arguments.Edge -notin 0,1){throw 'Triggerparameter ungültig oder Gerät nicht unterstützt.'}
        $before=Read-Ds213Trigger $Device
        if(!$before.Running -or $before.Sync -eq 3){throw 'Trigger im HOLD- oder Rollbetrieb nicht ändern.'}
        $r=Invoke-Ds213Usb $Device 18 ([byte]$Arguments.Source) ([byte]$Arguments.Edge)
        $after=Read-Ds213Trigger $Device
        if($r.Length -ne 11 -or $r[7] -ne $Arguments.Source -or $r[8] -ne $Arguments.Edge -or $r[9] -ne $before.Sync -or $r[10] -ne 1 -or $after.Source -ne $Arguments.Source -or $after.Type -ne $Arguments.Edge -or $after.Sync -ne $before.Sync){throw 'Trigger nicht bestätigt.'}
      }
      Position {
        if($Device.Revision -notin 0x23,0x24,0x25,0x26,0x27 -or !$Arguments.ContainsKey('Channel') -or !$Arguments.ContainsKey('Position') -or [int]$Arguments.Channel -notin 0,1 -or [int]$Arguments.Position -notin 5..195){throw 'Position ungültig oder nicht unterstützt'}
        $c=[byte]$Arguments.Channel;$p=[byte]$Arguments.Position
        $null=Invoke-Ds213Usb $Device 13 $c $p
        $now=Read-Ds213Telemetry $Device $c
        if($now.Position -ne $p){throw 'Position nicht bestätigt'}
      }
    }
    if($Kind -in 'Run','Hold'){
        $s=Invoke-Ds213Usb $Device 2
        if($s.Length -ne 11 -or [bool]$s[7] -ne ($Kind -eq 'Run')){throw 'Laufstatus nicht bestätigt'}
    }
}

# The private 0225 capture command freezes publication bytes once; later pages
# read that exact snapshot, never the latest preview. No replay on USB errors.
function Read-Ds213Capture {
    param([Parameter(Mandatory)]$Device)
    if($Device.Revision -notin 0x25,0x26,0x27){throw 'Vollständige Aufnahme erfordert Laborprofil 0225 oder 0226.'}
    $left=[Collections.Generic.List[byte]]::new(512)
    $right=[Collections.Generic.List[byte]]::new(512)
    $logic=$Device.Revision -in 0x26,0x27; $stride=if($logic){208}else{240}; $op=if($logic){17}else{16}
    $c=[Collections.Generic.List[byte]]::new(512); $d=[Collections.Generic.List[byte]]::new(512)
    $token=0; $head=$null; $total=0
    for($page=0;$page -lt 3;$page++){
        $r=Invoke-Ds213Usb $Device $op $page ($token -band 255) ($token -shr 8) (2,3,4,5,6)
        if($r[4] -ne 0){throw ('Kein vollständiger Messblock verfügbar (Gerätestatus '+$r[4]+').')}
        if($r.Length -lt 27){throw 'Aufnahmekopf unvollständig.'}
        $n=[BitConverter]::ToUInt16($r,7)
        $len=[BitConverter]::ToUInt16($r,9)
        $offset=[BitConverter]::ToUInt16($r,11)
        $id=[BitConverter]::ToUInt16($r,13)
        $meta=[byte[]]$r[15..26]
        $extra=if($logic){[int][Math]::Ceiling($len/4.0)}else{0}
        if($id -eq 0 -or $n -notin 16..512 -or $offset -ne ($page*$stride) -or $offset -ge $n -or
           $len -ne [Math]::Min($stride,$n-$offset) -or $r.Length -ne (27+2*$len+$extra) -or
           $r[19] -gt 21 -or $r[20] -gt 9 -or $r[21] -gt 4 -or $r[22] -gt 9 -or $r[23] -gt 4 -or
           $r[24] -notin 5..195 -or $r[25] -notin 5..195 -or $r[26] -ne [int]$logic){throw 'Ungültige Aufnahmeseite.'}
        if($page -eq 0){$token=$id;$total=$n;$head=$meta}
        elseif($token -ne $id -or $total -ne $n -or [Convert]::ToBase64String($head) -cne [Convert]::ToBase64String($meta)){
            throw 'Die Aufnahmeseiten gehören nicht zum selben Messblock.'
        }
        $left.AddRange([byte[]]$r[27..(26+$len)])
        $right.AddRange([byte[]]$r[(27+$len)..(26+2*$len)])
        if($logic){
            $digitalStart=27+2*$len
            if(($len%4) -and ($r[-1] -shr (2*($len%4)))){throw 'Ungültige Füllbits auf der Digitalseite.'}
            for($i=0;$i -lt $len;$i++){
                $v=$r[$digitalStart+($i -shr 2)] -shr (2*($i -band 3))
                $c.Add([byte]($v -band 1)); $d.Add([byte](($v -shr 1) -band 1))
            }
        }
        if($left.Count -eq $total){
            $capture=[ordered]@{
                Format=if($logic){'ds213.raw-mixed.v1'}else{'ds213.raw-pair.v1'}; Origin='device-window'; ReceivedUtc=[datetime]::UtcNow.ToString('O')
                Publication=[long][BitConverter]::ToUInt32($head,0); Count=$total
                TimebaseIndex=[int]$head[4]; RangeA=[int]$head[5]; CouplingA=[int]$head[6]
                RangeB=[int]$head[7]; CouplingB=[int]$head[8]; PositionA=[int]$head[9]; PositionB=[int]$head[10]
                A=$left.ToArray(); B=$right.ToArray()
            }
            if($logic){$capture.C=$c.ToArray();$capture.D=$d.ToArray()}
            return [pscustomobject]$capture
        }
    }
    throw 'Messblock nicht vollständig übertragen.'
}
