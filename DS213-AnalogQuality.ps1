# Optional analog single-tone advisory; never changes captures or existing decoder modes.
function Get-Ds213AnalogQuality([byte[]]$Samples) {
    if(-not ('Ds213.Analog.Advisory' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'Ds213AnalogQuality.cs') -ErrorAction Stop}
    [Ds213.Analog.Advisory]::Analyze($Samples)
}
function Format-Ds213AnalogQuality($Result,[string]$Channel) {
    $label=switch($Result.Label){
        stable_single_tone_hypothesis { 'Sinus-Hypothese im Block gestuetzt' }
        short_block { 'Zu kurzer Block (unter 96 Samples)' }
        rail_occupancy { 'Randcodes 0/255 zu haeufig fuer diese Hypothese' }
        low_fitted_amplitude { 'Zu wenig Signalhub fuer diese Hypothese' }
        default { 'Einzelton-Vorhersage nicht gestuetzt' }
    }
    $base='Kanal {0}: {1}. {2} Samples, Randcodes {3:P1}.' -f $Channel,$label,$Result.Count,$Result.RailFraction
    if($Result.Cycles -ne $null) {
        $base+=' Ca. {0:F2} Zyklen im Block bzw. {1:F1} Samples/Zyklus.' -f $Result.Cycles,$Result.SamplesPerCycle
    } else { $base+=' Keine Periodenschaetzung.' }
    if($Result.FitStatus -eq 'fitted') {
        $base+=' Normierter Vorhersagefehler (letzte 35 %): {0:P0}.' -f $Result.HoldoutRelativeRmse
        if($null -ne $Result.LocalRelativeRmse) {
            $base+=' Groesster lokaler Modellrest (4 Samples): {0:P0}.' -f $Result.LocalRelativeRmse
        }
    }
    $base
}
function Get-Ds213AnalogQualityText($Recording) {
    if(!$Recording){throw 'Bitte zuerst einen Messblock oeffnen.'}
    $label=if($Recording.Origin -ceq 'demo'){'DEMO'}else{'GERAET'}
    $lines=@(
        "$label | Block $($Recording.Publication) | Gesamter gespeicherter A/B-Messblock (unveraendert, kein Zoom/Referenzvergleich)."
        (Format-Ds213AnalogQuality (Get-Ds213AnalogQuality $Recording.A) 'A')
        (Format-Ds213AnalogQuality (Get-Ds213AnalogQuality $Recording.B) 'B')
        'Modell: erste 65 % angepasst, letzte 35 % vorhergesagt. Lokaler Modellrest ueber 4 Samples: groesster Wert ueber den gesamten Block, Grenze 50 %. Nur eine Sinus-Hypothese, andere Signalformen sind nicht automatisch fehlerhaft.'
        'ADC-Codes unkalibriert; Randcodes beweisen keine physische Begrenzung. Keine Hz-, Spannungs-, Protokoll- oder Hardwareaussage.'
    )
    $lines -join "`n`n"
}
