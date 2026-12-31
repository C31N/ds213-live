[CmdletBinding()]
param([switch]$Child,[string]$Collector,[string]$Destination,[string]$Replies,[int]$Count)
$ErrorActionPreference='Stop'
# No actual pipe, USB, or C# compilation: only this in-process substitute.
class Ds213LocalPipe {
    static [int]$Index=0
    static [string] Call([string]$Request){
        if($Request -cne '{"Action":"capture","Arguments":{}}'){throw 'Unexpected synthetic request'}
        $lines=[IO.File]::ReadAllLines($env:DS213_COLLECTOR_TEST_REPLIES)
        if([Ds213LocalPipe]::Index -ge $lines.Count){throw 'Synthetic sequence exhausted'}
        $line=$lines[[Ds213LocalPipe]::Index];[Ds213LocalPipe]::Index++
        if($line -ceq 'THROW'){throw 'Synthetic disconnected'}
        return $line
    }
}
if($Child){
    if(!$Collector -or !$Destination -or !$Replies -or $Count -notin 1..64){throw 'Missing synthetic fixture inputs'}
    $env:DS213_COLLECTOR_TEST_REPLIES=$Replies
    function Add-Type {param([string]$Path) if([IO.Path]::GetFileName($Path) -cne 'Ds213LocalPipe.cs'){throw 'Unexpected Add-Type in synthetic child'}}
    & $Collector -Path $Destination -Count $Count -PauseMs 350
    exit $LASTEXITCODE
}
if($PSBoundParameters.Count){throw 'Unexpected fixture arguments'}
$code=Split-Path -Parent $PSScriptRoot
. (Join-Path $code 'DS213-Recording.ps1')
. (Join-Path $code 'DS213-Series.ps1')
$root=Join-Path ([IO.Path]::GetTempPath()) ('DS213-CollectorReply-'+[Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($root)|Out-Null
$owned=[Collections.Generic.List[string]]::new()
function Reply([int]$Publication){
    $capture=New-Ds213DemoRecording;$capture.Origin='device-window';$capture.Publication=$Publication
    $capture.ReceivedUtc='2027-01-01T00:00:00.0000000Z'
    ([ordered]@{Ok=$true;Demo=$false;Frame=@{State='Running'};Capture=$capture}|ConvertTo-Json -Compress -Depth 7)
}
$first=Reply 5;$good=Reply 6;$reset=Reply 4;$failed='{"Ok":false,"Demo":false}'
$cases=@(
 @{Name='normal';Responses=@($first,$good);Count=2;Code=0;Slots=2;Captured=2;Last='captured'},
 @{Name='same-publication';Responses=@($first,$first);Count=2;Code=0;Slots=2;Captured=1;Last='same-publication'},
 @{Name='failure';Responses=@($first,$failed);Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='missing-demo';Responses=@($first,$good.Replace('"Demo":false,',''));Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='string-ok';Responses=@($first,$good.Replace('"Ok":true','"Ok":"false"'));Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='numeric-ok';Responses=@($first,$good.Replace('"Ok":true','"Ok":1'));Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='duplicate-ok';Responses=@($first,$good.Replace('"Ok":true','"Ok":false,"Ok":true'));Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='duplicate-origin';Responses=@($first,$good.Replace('"Origin":"device-window"','"Origin":"demo","Origin":"device-window"'));Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='wrong-origin';Responses=@($first,$good.Replace('"Origin":"device-window"','"Origin":"demo"'));Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='case-duplicate';Responses=@($first,$good.Replace('"Ok":true','"ok":false,"Ok":true'));Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='throw-final';Responses=@($first,'THROW');Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='counter-reset';Responses=@($first,$reset);Count=2;Code=2;Slots=2;Captured=1;Last='counter-reset'},
 @{Name='early-disconnect';Responses=@($first,$failed);Count=3;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='zero-capture';Responses=@($failed);Count=1;Code=2;Slots=1;Captured=0;Last='not-read'}
)
try{
    $passed=0
    foreach($c in $cases){
        $inputPath=Join-Path $root ($c.Name+'.jsonl');$outputPath=Join-Path $root ($c.Name+'.ds213series');$owned.Add($inputPath);$owned.Add($outputPath)
        [IO.File]::WriteAllLines($inputPath,[string[]]$c.Responses)
        $start=[Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh.exe'));$start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
        foreach($arg in @('-NoLogo','-NoProfile','-NonInteractive','-File',$PSCommandPath,'-Child','-Collector',(Join-Path $code 'DS213-Collect.ps1'),'-Destination',$outputPath,'-Replies',$inputPath,'-Count',[string]$c.Count)){$start.ArgumentList.Add($arg)}
        $proc=[Diagnostics.Process]::Start($start)
        try{
            $out=$proc.StandardOutput.ReadToEndAsync();$err=$proc.StandardError.ReadToEndAsync();$clock=[Diagnostics.Stopwatch]::StartNew();$peak=0L
            while(!$proc.WaitForExit(40)){
                $proc.Refresh();try{$peak=[Math]::Max($peak,$proc.PeakWorkingSet64)}catch{}
                if($peak -gt 150MB -or $clock.Elapsed.TotalSeconds -gt 20){$proc.Kill();$proc.WaitForExit();throw 'Synthetic child memory/time bound exceeded'}
            }
            try{$peak=[Math]::Max($peak,$proc.PeakWorkingSet64)}catch{}
            if($peak -gt 150MB){throw 'Synthetic child memory bound exceeded'}
            $exit=$proc.ExitCode;$stdout=$out.GetAwaiter().GetResult();$stderr=$err.GetAwaiter().GetResult()
        }finally{$proc.Dispose()}
        $receipt= $null;try{$receipt=ConvertFrom-Json $stdout -ErrorAction Stop}catch{}
        $rec=if([IO.File]::Exists($outputPath)){Import-Ds213Series $outputPath}else{$null}
        $valid=$rec -and $receipt -and $receipt.Saved -eq $true -and $receipt.Captured -eq $c.Captured -and $rec.Entries.Count -eq $c.Slots -and $rec.Entries[-1].Status -ceq $c.Last
        if($valid -and $c.Captured){$original=ConvertFrom-Json $first;$valid=$rec.Entries[0].Capture.Publication -eq 5 -and $rec.Entries[0].Capture.Count -eq $original.Capture.Count -and !(@(Compare-Object @($rec.Entries[0].Capture.A) @($original.Capture.A) -SyncWindow 0).Count) -and !(@(Compare-Object @($rec.Entries[0].Capture.B) @($original.Capture.B) -SyncWindow 0).Count)}
        if($exit -ne $c.Code -or !$valid){throw "Synthetic collector case $($c.Name) failed: exit=$exit expected=$($c.Code); $stderr"}
        Write-Host ("PASS {0} peak_child_bytes={1}" -f $c.Name,$peak);$passed++
    }
    if($passed -ne $cases.Count){throw 'Incomplete collector contract coverage'}
    'DS213_COLLECTOR_REPLY_CONTRACT_14_CHECKS_OK'
}finally{
    foreach($f in $owned){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}}
    [IO.Directory]::Delete($root)
}
