$dir=Join-Path ([IO.Path]::GetTempPath()) ('ds213-timing-state-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($dir)|Out-Null
$file=Join-Path $dir 'synthetic.ds213rec'
$results=[Collections.Generic.List[bool]]::new()
function Check([string]$name,[bool]$ok){
 $results.Add($ok)
 Write-Host ("{0} {1}" -f $(if($ok){'PASS'}else{'FAIL'}),$name)
}
function ClickEstimate {$ui.Estimate.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))}
function IsTimingText { $ui.Status.Text -match 'Samples/Bit|Optionale Analyse|Bitzeit-Hypothese' }
try {
 $bits=@(1,1,0,0,1,1,0,1,0,0,1,1,1)
 $raw=[byte[]]@(foreach($repeat in 1..2){foreach($bit in $bits){for($k=0;$k -lt 16;$k++){if($bit){235}else{150}}}})
 $rec=ConvertTo-Ds213Recording @{Format='ds213.raw-pair.v1';Origin='demo';ReceivedUtc=[datetime]::UtcNow.ToString('O');Publication=1;Count=$raw.Count;TimebaseIndex=0;RangeA=4;RangeB=4;CouplingA=1;CouplingB=1;PositionA=100;PositionB=100;A=$raw;B=$raw}
 Export-Ds213Recording $rec $file
 $hash=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
 Load-Signal $file
 $ui.AnalogLow.Text='170';$ui.AnalogHigh.Text='200'
 Check 'ordinary new-capture status remains' ($ui.Status.Text -match 'Neue Aufnahme')
 ClickEstimate
 Check 'positive estimate without report' ((IsTimingText) -and !$script:report)
 $ui.AnalogLow.Text='160'
 Check 'old ADC threshold estimate removed' (!(IsTimingText))
 ClickEstimate
 Check 're-estimation still works' (IsTimingText)
 $ui.Samples.Text='16'
 Check 'old estimate removed after sample input change' (!(IsTimingText))
 $ui.TimingAssist.IsChecked=$true;ClickEstimate
 Check 'optional hypothesis explicitly visible' ($ui.Status.Text -match 'Optionale Analyse')
 $ui.TimingAssist.IsChecked=$false
 Check 'optional text cleared after toggle' (!(IsTimingText))
 Decode-Signal
 Check 'ordinary decode report exists' ([bool]$script:report -and $ui.SaveJson.IsEnabled)
 $old=$script:report
 $ui.TimingAssist.IsChecked=$true;ClickEstimate
 Check 'estimate preserves prior decode' ([object]::ReferenceEquals($old,$script:report))
 $ui.TimingAssist.IsChecked=$false
 Check 'advisory toggle preserves prior report/export' ([object]::ReferenceEquals($old,$script:report) -and $ui.SaveJson.IsEnabled)
 Check 'advisory toggle removes old hypothesis even with report' (!(IsTimingText))
 $ui.AnalogHigh.Text='210'
 Check 'previous decoded report contract unchanged' (!$script:report -and !$ui.SaveJson.IsEnabled)
 Check 'synthetic source bytes untouched' ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ceq $hash)
 $pass=@($results|Where-Object {$_}).Count
 Write-Host "TIMING_STATUS_CHECKS $pass/$($results.Count)"
 if($pass -ne $results.Count){throw 'TIMING_STATUS_REGRESSION'}
}finally{if([IO.File]::Exists($file)){[IO.File]::Delete($file)};[IO.Directory]::Delete($dir)}

