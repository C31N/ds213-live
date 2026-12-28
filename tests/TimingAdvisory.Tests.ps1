$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'DS213-Protocol.ps1')
function Assert($condition,[string]$message){if(!$condition){throw $message}}
$fixtures=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'TimingAdvisoryReference.synthetic.json') -Raw|ConvertFrom-Json
$count=0
foreach($fixture in $fixtures){
 [byte[]]$bits=@($fixture.bits.ToCharArray()|ForEach-Object {[byte]([int]$_-48)})
 $before=[Convert]::ToBase64String($bits)
 $legacyBefore=@([Ds213.Protocol.Decoder]::Timing($bits,$fixture.minimum))|ConvertTo-Json -Compress -Depth 4
 $a=[Ds213.Protocol.Decoder]::TimingAdvisory($bits,$fixture.minimum)
 Assert ($a.Format -ceq 'ds213.timing-advisory.v1' -and !$a.CaptureModified -and !$a.UsedForDecode -and !$a.ProtocolIdentified -and $a.RawSampleCount -eq $bits.Length) "Advisory labels $($fixture.name)"
 Assert ($a.ExcludedIsolatedPulseSamples -eq $fixture.excluded) "Pulse exclusion $($fixture.name)"
 foreach($pair in @(@($a.RawGrid,$fixture.raw),@($a.IsolatedPulseGrid,$fixture.filtered))){
  $actual=$pair[0];$expected=$pair[1]
  Assert ($actual.ObservedIntervals -eq $expected.ObservedIntervals -and $actual.Quality -ceq $expected.Quality -and $actual.Candidates.Count -eq $expected.Candidates.Count) "Grid quality/count $($fixture.name)"
  for($i=0;$i -lt $actual.Candidates.Count;$i++){
   foreach($field in 'SamplesPerBitTenths','MatchingIntervals','ObservedIntervals','OneBitIntervals','ResidualTenths'){
    Assert ($actual.Candidates[$i].$field -eq $expected.Candidates[$i].$field) "Exact ordinal score $($fixture.name) $i $field"
   }
  }
 }
 Assert ([Convert]::ToBase64String($bits) -ceq $before) "Raw bits mutated $($fixture.name)"
 Assert ((@([Ds213.Protocol.Decoder]::Timing($bits,$fixture.minimum))|ConvertTo-Json -Compress -Depth 4) -ceq $legacyBefore) "Historical estimator changed $($fixture.name)"
 $count++
}
foreach($minimum in 0,5,9,512){$failed=$false;try{$null=[Ds213.Protocol.Decoder]::TimingAdvisory([byte[]]@(0,1),$minimum)}catch{$failed=$true};Assert $failed "Unsupported minimum $minimum"}
foreach($bits in @([byte[]]@(0,2),[byte[]]@(1))){$failed=$false;try{$null=[Ds213.Protocol.Decoder]::TimingAdvisory($bits,4)}catch{$failed=$true};Assert $failed 'Invalid input accepted'}
# Actual CLI entry point, same lightweight PowerShell process. No nested builds or GUI.
$dir=Join-Path ([IO.Path]::GetTempPath()) ('DS213-timing-advisory-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($dir)|Out-Null
$inputCsv=Join-Path $dir 'input.csv'
try{
 $fixture=$fixtures|Where-Object name -eq 'uart_glitched'|Select-Object -First 1
 # A prior loop constrains $bits to byte[]; assigning chars there converts '0'/'1' to ASCII 48/49.
 [char[]]$csvChars=$fixture.bits.ToCharArray();[IO.File]::WriteAllLines($inputCsv,@('sample_index,c_logic,d_logic')+@(for($i=0;$i -lt $csvChars.Count;$i++){"$i,$($csvChars[$i]),$($csvChars[$i])"}))
 $fileHash=(Get-FileHash -LiteralPath $inputCsv).Hash
 $cli=Join-Path $repo 'DS213-Decode.ps1';$args=@{Path=$inputCsv;Protocol='Uart';Channel='Both';SamplesPerBit=15.5}
 $plain=(& $cli @args|Out-String)|ConvertFrom-Json;$opt=(& $cli @args -TimingAdvisory|Out-String)|ConvertFrom-Json
 Assert ($plain.PSObject.Properties.Name -notcontains 'TimingAdvisory' -and $plain.Format -eq 'ds213.protocol-report.v1') 'Default report schema changed'
 Assert ($opt.TimingAdvisory.Count -eq 2 -and $opt.TimingAdvisory[0].Channel -eq 'C' -and $opt.TimingAdvisory[1].Channel -eq 'D') 'Optional report channels wrong'
 Assert ($opt.TimingAdvisory[0].Analysis.ExcludedIsolatedPulseSamples -eq $fixture.excluded -and !$opt.TimingAdvisory[0].Analysis.UsedForDecode) 'Optional advisory not actual reference'
 $opt.PSObject.Properties.Remove('TimingAdvisory');Assert (($plain|ConvertTo-Json -Depth 8 -Compress) -ceq ($opt|ConvertTo-Json -Depth 8 -Compress)) 'Opt-in altered historical report/frames/bit timing'
 Assert ((Get-FileHash -LiteralPath $inputCsv).Hash -eq $fileHash) 'Input recording mutated'
 $failed=$false;try{$null=& $cli -Path $inputCsv -Protocol Uart8N1 -SamplesPerBit 8 -TimingAdvisory}catch{$failed=$true};Assert $failed 'Unused advisory accepted by legacy protocol'
}finally{[IO.File]::Delete($inputCsv);[IO.Directory]::Delete($dir)}
# Independently generated actual T4 replay misses and held-out control rows. No real capture.
$clusterFixtures=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'TimingPulseClusterReference.synthetic.json') -Raw|ConvertFrom-Json
$clusterSupported=0
foreach($fixture in $clusterFixtures){
 [byte[]]$bits=@($fixture.bits.ToCharArray()|ForEach-Object {[byte]([int]$_-48)})
 $before=[Convert]::ToBase64String($bits)
 $a=[Ds213.Protocol.Decoder]::TimingAdvisory($bits,$fixture.minimum)
 Assert ($a.IsolatedPulseGrid.Candidates.Count -eq $fixture.originalCandidates) "Primary candidate count changed $($fixture.name)"
 Assert ($a.PulseClusterFallbackEligible -eq $fixture.eligible -and $a.PulseClusterFallbackSupported -eq $fixture.supported) "Cluster gate $($fixture.name)"
 Assert ($a.PulseClusterCollapsedEdges -eq $fixture.collapsed -and $a.PulseClusterRawEdges -eq $fixture.rawEdges) "Cluster edge accounting $($fixture.name)"
 if($fixture.eligible){
  $actual=$a.PulseClusterFallbackGrid;$expected=$fixture.grid
  Assert ($actual.Quality -ceq $expected.Quality -and $actual.ObservedIntervals -eq $expected.ObservedIntervals -and $actual.Candidates.Count -eq $expected.Candidates.Count) "Cluster quality/count $($fixture.name)"
  for($i=0;$i -lt $actual.Candidates.Count;$i++){
   foreach($field in 'SamplesPerBitTenths','MatchingIntervals','ObservedIntervals','OneBitIntervals','ResidualTenths'){
    Assert ($actual.Candidates[$i].$field -eq $expected.Candidates[$i].$field) "Exact cluster score $($fixture.name) $i $field"
   }
  }
 }else{Assert ($null -eq $a.PulseClusterFallbackGrid) "Unexpected fallback $($fixture.name)"}
 if($a.PulseClusterFallbackSupported){$clusterSupported++}
 Assert (!$a.CaptureModified -and !$a.UsedForDecode -and !$a.ProtocolIdentified -and [Convert]::ToBase64String($bits) -ceq $before) "Cluster altered raw/decode $($fixture.name)"
}
Assert ($clusterFixtures.Count -eq 14 -and $clusterSupported -eq 4) 'Pulse cluster replay/control count'
'DS213_TIMING_PULSE_CLUSTER_4_REPLAY_10_CONTROL_OR_PRESERVATION_OK'
'DS213_TIMING_ADVISORY_10_REFERENCE_FIXTURES_14_ORDINAL_CANDIDATES_AND_CLI_OK'
