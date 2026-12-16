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
function Read-Ds213FastFrame {
    param([Parameter(Mandatory)]$Device)
    $f=[ordered]@{
        State='Ready'; A=[byte[]]@(); B=[byte[]]@(); OriginalSamples=0; TimebaseIndex=$null; Running=$false
        InputA=$null;InputB=$null;PositionA=$null;PositionB=$null;VavgA=$null;VavgB=$null
        SupportsTelemetry=$true;SupportsInput=$true;CableMode=$true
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
    if($Device.Revision -eq 0x24){return Read-Ds213FastFrame -Device $Device}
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
function Set-Ds213Control {
    param([Parameter(Mandatory)]$Device,[ValidateSet('Run','Hold','Timebase','Input','Position')][string]$Kind,[hashtable]$Arguments=@{})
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
        if($Device.Revision -notin 0x22,0x23,0x24 -or !$Arguments.ContainsKey('Channel') -or !$Arguments.ContainsKey('RangeIndex') -or !$Arguments.ContainsKey('CouplingCode') -or [int]$Arguments.Channel -notin 0,1 -or [int]$Arguments.RangeIndex -notin 0..9 -or [int]$Arguments.CouplingCode -notin 1..4){throw 'Ungültiger Eingang oder nicht unterstützte Firmware'}
        $c=[byte]$Arguments.Channel;$r=[byte]$Arguments.RangeIndex;$y=[byte]$Arguments.CouplingCode
        $old=Read-Ds213Input $Device $c
        if((($old.CouplingCode -gt 2) -ne ($y -gt 2)) -and !$Arguments.ProbeSwitchMatches){throw 'Tastkopfschalter am Gerät prüfen und bestätigen.'}
        $null=Invoke-Ds213Usb $Device 11 $c $r $y
        $now=Read-Ds213Input $Device $c
        if($now.RangeIndex -ne $r -or $now.CouplingCode -ne $y){throw 'Eingangseinstellung nicht bestätigt'}
      }
      Position {
        if($Device.Revision -notin 0x23,0x24 -or !$Arguments.ContainsKey('Channel') -or !$Arguments.ContainsKey('Position') -or [int]$Arguments.Channel -notin 0,1 -or [int]$Arguments.Position -notin 5..195){throw 'Position ungültig oder nicht unterstützt'}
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
