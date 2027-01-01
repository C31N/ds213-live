[CmdletBinding()]
param([ValidateSet('baseline','candidate')][string]$Mode='candidate')
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'DS213-AnalogQuality.ps1')
. (Join-Path $root 'DS213-Recording.ps1')
$reference=Join-Path $PSScriptRoot 'LocalizedAnalogQualityReference.json';if((Get-FileHash $reference).Hash.ToLowerInvariant() -cne '589293acee2adaf5ed48d310d88b1ba8a798e0f0739caac5b0173d40bad6cdb2'){throw 'Frozen fixture mismatch'}
$f=Get-Content $reference -Raw|ConvertFrom-Json;if(!$f.synthetic_only -or $f.fixture_count -ne 54 -or $f.gpu_proof_sha256 -cne '7478ec18ba81c0830dceb1b81dd26704a9046b2fc8e9a4beafe62eda65aa23e4'){throw 'Invalid fixture'}
$rows=@(foreach($row in $f.fixtures){
 $samples=[byte[]]$row.adc;$snapshot=[Convert]::ToBase64String($samples);$q=Get-Ds213AnalogQuality $samples;$accept=$q.Label -ceq 'stable_single_tone_hypothesis';$exact=$row.metrics
 if([Convert]::ToBase64String($samples) -cne $snapshot -or $q.Count -ne $samples.Count -or $q.FitStatus -cne 'fitted'){throw "Unexpected fit/input mutation $($row.name)"}
 if($accept -and ($null -eq $q.Cycles -or $null -eq $q.SamplesPerCycle -or [math]::Abs($q.Cycles-$exact[1]) -gt .013)){throw "Period mistake $($row.name)"}
 if(!$accept -and ($null -ne $q.Cycles -or $null -ne $q.SamplesPerCycle)){throw "Rejected fixture published period $($row.name)"}
 foreach($item in @(@('RailFraction',0,1e-12),@('AmplitudeCodes',2,.03),@('TrainRelativeRmse',3,.001),@('HoldoutRelativeRmse',4,.005))){if([math]::Abs($q.($item[0])-$exact[$item[1]]) -gt $item[2]){throw "Original metric changed $($row.name) $($item[0])"}}
 $local=if($q.PSObject.Properties['LocalRelativeRmse']){$q.LocalRelativeRmse}else{$null}
 if($Mode -eq 'candidate' -and ($null -eq $local -or ![double]::IsFinite($local) -or [math]::Abs($local-$exact[5]) -gt .005)){throw "Local metric parity $($row.name)"}
 $expected=if($Mode -eq 'baseline'){$row.expected_baseline_accept}else{$row.expected_accept};$pass=!$row.gated -or $accept -eq $expected
 [pscustomobject]@{Name=$row.name;Profile=$row.profile;Gated=$row.gated;Accepted=$accept;Expected=$expected;ExpectedCandidate=$row.expected_accept;Pass=$pass;Local=$local}
})
if(@($rows|Where-Object {!$_.Pass}).Count){throw 'Acceptance mismatch'}
# Actual exposed text path, same function invoked by actual Analysis callback. No WPF or hardware.
$rec=New-Ds213DemoRecording;$rec.Count=$f.fixtures[0].adc.Count;$rec.A=[byte[]]$f.fixtures[0].adc;$rec.B=[byte[]]$f.fixtures[5].adc;$rec.Publication=88
$recBefore=ConvertTo-Json $rec -Depth 4 -Compress;$text=Get-Ds213AnalogQualityText $rec;if((ConvertTo-Json $rec -Depth 4 -Compress) -cne $recBefore){throw 'Text mutated synthetic recording'}
$source=[IO.File]::ReadAllText((Join-Path $root 'DS213-Analyse.ps1'));if(!$source.Contains('$text=Get-Ds213AnalogQualityText $script:rec') -or !$source.Contains('$ui.AnalogQuality.Add_Click({')){throw 'Actual optional GUI callback changed'}
if($text -notmatch 'DEMO' -or $text -notmatch 'Kanal A: Sinus-Hypothese' -or $text -notmatch 'Keine Hz-' -or $text -notmatch 'andere Signalformen sind nicht automatisch fehlerhaft'){throw 'Existing text semantics changed'}
if($Mode -eq 'candidate'){
 if($text -notmatch 'Kanal B: Einzelton-Vorhersage nicht gestuetzt' -or $text -notmatch 'Keine Periodenschaetzung' -or $text -notmatch 'Groesster lokaler Modellrest \(4 Samples\)' -or $text -notmatch 'Grenze 50 %'){throw "New advisory text wrong: $text"}
 foreach($a in @([byte[]]::new(16),[byte[]]@(1..128|ForEach-Object{120}))){$q=Get-Ds213AnalogQuality $a;if($q.FitStatus -eq 'fitted' -or $null -ne $q.LocalRelativeRmse -or $null -ne $q.Cycles){throw 'No-fit fixture acquired local metric/period'}}
}
$counter=@($rows|Where-Object {$_.Gated -and $_.Accepted -ne $_.ExpectedCandidate}).Count
[pscustomobject]@{Mode=$Mode;FixtureCount=$rows.Count;GatedCount=@($rows|Where-Object Gated).Count;DisagreesWithCandidateGate=$counter;Rows=$rows;AdvisoryText=$text}|ConvertTo-Json -Depth 6
if($Mode -eq 'candidate'){'DS213_LOCALIZED_ANALOG_GATE_54_FIXTURES_OK'}else{'DS213_LOCALIZED_ANALOG_BASELINE_REPRODUCED'}
