# One worker owns WinUSB. A requested setting is never replayed after reconnect.
function Invoke-Ds213UiCycle {
    param([ref]$CurrentDevice,$Requested,$LocalRequest)
    $ErrorActionPreference='Stop'
    $write=$Requested -and $Requested.Kind -notin 'Frame','Capture'
    if($write -and (($LocalRequest -and !$LocalRequest.Active) -or $null -eq $CurrentDevice.Value)){
        return [pscustomobject]@{
            Frame=[pscustomobject]@{State='NoDevice'};CommandOk=$false
            CommandMessage='Keine aktive USB-Verbindung für den Befehl.'
        }
    }
    if($null -eq $CurrentDevice.Value){
        try {$CurrentDevice.Value=Open-Ds213} catch {}
        if($null -eq $CurrentDevice.Value){
            return [pscustomobject]@{Frame=[pscustomobject]@{State='NoDevice'};CommandOk=$false;CommandMessage='Kein unterstütztes USB-Gerät.'}
        }
    }
    $msg='';$ok=$true
    if($write){
        if($LocalRequest -and !$LocalRequest.Active){$ok=$false;$msg='Befehl abgelaufen.'}
        else {
            try {
                $null=Set-Ds213Control -Device $CurrentDevice.Value -Kind $Requested.Kind -Arguments $Requested.Arguments
                $msg='Einstellung bestätigt.'
            } catch {
                $ok=$false; $msg='Einstellung nicht bestätigt. Bitte Gerätestatus prüfen.'
            }
        }
    }
    $capture=$null
    if($Requested -and $Requested.Kind -eq 'Capture'){
        if($LocalRequest -and !$LocalRequest.Active){
            $ok=$false;$msg='Aufnahmeauftrag abgelaufen. Keine erneute Ausführung.'
        } else {
            try {
                $capture=Read-Ds213Capture $CurrentDevice.Value
                if($null -eq $capture){throw 'Kein vollständiger Messblock empfangen.'}
                $msg=if($capture.Format -ceq 'ds213.raw-mixed.v1'){'Vollständiger A/B/C/D-Messblock übernommen.'}else{'Vollständiger A/B-Messblock übernommen.'}
            } catch {
                $capture=$null;$ok=$false; $msg=$_.Exception.Message
            }
        }
    }
    try {
        $f=Read-Ds213Frame -Device $CurrentDevice.Value
        [pscustomobject]@{Frame=$f;CommandMessage=$msg;CommandOk=$ok;Capture=$capture}
    } catch {
        try {$null=Close-Ds213 -Device $CurrentDevice.Value} catch {}
        $CurrentDevice.Value=$null
        # Acquisition and the later status/preview refresh are distinct.
        # A complete, already validated block must survive a disconnected USB link.
        if($capture -and $ok){
            return [pscustomobject]@{Frame=[pscustomobject]@{State='Error'};CommandOk=$true;Capture=$capture;CommandMessage='Vollständiger Messblock übernommen. USB-Verbindung danach verloren; keine automatische Wiederholung.'}
        }
        # Set-Ds213Control confirms by actual readback. A later preview failure
        # must neither undo that result nor imply that a fresh status is known.
        if($write){
            $message=if($ok){'Einstellung bestätigt. USB-Verbindung danach verloren; keine automatische Wiederholung.'}
                else{'Einstellung nicht bestätigt. USB-Verbindung danach verloren; keine automatische Wiederholung.'}
            return [pscustomobject]@{Frame=[pscustomobject]@{State='Error'};CommandOk=$ok;CommandMessage=$message}
        }
        [pscustomobject]@{Frame=[pscustomobject]@{State='Error'};CommandOk=$false;CommandMessage='USB-Verbindung wird neu geprüft. Keine automatische Wiederholung.'}
    }
}
