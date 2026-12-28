[CmdletBinding()]
param([switch]$SkipGui)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
. (Join-Path $root 'DS213-AnalogQuality.ps1')
. (Join-Path $root 'DS213-Recording.ps1')
$file=Join-Path $PSScriptRoot 'AnalogQualityReference.json'
if((Get-FileHash $file).Hash.ToLowerInvariant() -cne '4f323367b5738658d8951b3eb5f5bf144cc62ed36723b8814019eb291a5f85d2'){throw 'Synthetic reference changed'}
$test=Get-Content $file -Raw|ConvertFrom-Json
if(!$test.synthetic_only -or $test.fixtures.Count -ne 33 -or $test.gpu_report_sha256 -cne '4a4e493efbf18bc9bddcd1b0a019541eb85a5ed6be2e4ae00693bb4602e2b73d'){throw 'Synthetic reference invalid'}
$watch=[Diagnostics.Stopwatch]::StartNew()
foreach($f in $test.fixtures){
    $samples=[byte[]]$f.adc;$original=[Convert]::ToBase64String($samples)
    $q=Get-Ds213AnalogQuality $samples;$e=$f.expected
    if($q.Count -ne $samples.Count -or $q.Label -cne $e.label -or $q.FitStatus -cne $e.fit_status -or [Convert]::ToBase64String($samples) -cne $original){throw "Result/status/input mismatch: $($f.name) $($q.Label) expected $($e.label)"}
    foreach($k in @(@('RailFraction','rail',1e-12),@('Cycles','cycles',.013),@('AmplitudeCodes','amp',.03),@('TrainRelativeRmse','train',.001),@('HoldoutRelativeRmse','hold',.005))){
        $a=$q.($k[0]);$b=$e.($k[1])
        if($null -eq $a -or $null -eq $b){if(($null -eq $a) -ne ($null -eq $b)){throw "Null parity $($f.name) $($k[0])"}}
        elseif(![double]::IsFinite($a) -or [math]::Abs($a-$b) -gt $k[2]){throw "Numeric parity $($f.name) $($k[0]) $a != $b"}
    }
    if($q.Label -eq 'stable_single_tone_hypothesis'){
        if($null -eq $q.SamplesPerCycle -or [math]::Abs($q.SamplesPerCycle-$samples.Count/$q.Cycles) -gt 1e-10){throw 'Sample-unit estimate invalid'}
    }elseif($null -ne $q.Cycles -or $null -ne $q.SamplesPerCycle){throw "Rejected block has period $($f.name)"}
}
$watch.Stop();Write-Host "33 independently generated references in $($watch.ElapsedMilliseconds) ms including compilation"
foreach($n in 0,15,513){try{Get-Ds213AnalogQuality ([byte[]]::new($n))|Out-Null;throw "Invalid count $n accepted"}catch{if($_.Exception.Message -like 'Invalid count*'){throw}}}
'DS213_ANALOG_QUALITY_33_REFERENCE_AND_CONTROLS_OK'
if($SkipGui){return}
$dir=Join-Path ([IO.Path]::GetTempPath()) ('DS213-analog-fixture-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($dir)|Out-Null
try{
    $rec=New-Ds213DemoRecording;$sin=[byte[]]($test.fixtures[0].adc);$rec.Count=$sin.Count;$rec.A=$sin;$rec.B=[byte[]]@(1..$sin.Count|ForEach-Object{120});$rec.Publication=88
    $path=Join-Path $dir 'synthetic.ds213rec';Export-Ds213Recording $rec $path
    $shell=Join-Path $PSHOME 'pwsh.exe'
    $result=@(& $shell -NoLogo -NoProfile -NonInteractive -STA -File (Join-Path $root 'DS213-Analyse.ps1') -Path $path -AnalogQualitySelfTest 2>&1)
    if($LASTEXITCODE -ne 0 -or $result -cnotcontains 'DS213_ANALOG_QUALITY_OPTIONAL_GUI_OK'){throw "Native GUI test: $result"}
    'DS213_ANALOG_QUALITY_OPTIONAL_GUI_OK'
}finally{
    # Only the test-generated file/directory are removed.
    if(Test-Path -LiteralPath $path){[IO.File]::Delete($path)}
    [IO.Directory]::Delete($dir)
}
