$ErrorActionPreference='Stop'
$source=Split-Path -Parent $PSScriptRoot
$root=Join-Path ([IO.Path]::GetTempPath()) ('DS213-series-terminal-'+[guid]::NewGuid().ToString('N'))
$repo=Join-Path $root 'synthetic-only'
[IO.Directory]::CreateDirectory($repo)|Out-Null
foreach($name in 'DS213-Collect.ps1','DS213-Series.ps1','DS213-Recording.ps1'){Copy-Item -LiteralPath (Join-Path $source $name) -Destination (Join-Path $repo $name)}
# The collector runs only against this substituted class, never the real pipe.
$mock=@"
using System;
using System.IO;
public static class Ds213LocalPipe {
  static int i=0;
  public static string Call(string request) {
    if(request != "{\"Action\":\"capture\",\"Arguments\":{}}") throw new Exception("Unexpected synthetic request");
    string[] lines=File.ReadAllLines(Environment.GetEnvironmentVariable("DS213_SYNTHETIC_REPLY_FILE"));
    if(i>=lines.Length) throw new Exception("Synthetic sequence exhausted");
    string v=lines[i++]; if(v=="THROW") throw new IOException("Synthetic disconnected"); return v;
  }
}
"@
[IO.File]::WriteAllText((Join-Path $repo 'Ds213LocalPipe.cs'),$mock,[Text.UTF8Encoding]::new($false))
$oldReplyFile=$env:DS213_SYNTHETIC_REPLY_FILE
try {
. (Join-Path $repo 'DS213-Recording.ps1')
. (Join-Path $repo 'DS213-Series.ps1')
function Capture([int]$publication){$demo=New-Ds213DemoRecording; $demo.Origin='device-window';$demo.Publication=$publication; ([ordered]@{Ok=$true;Demo=$false;Capture=$demo}|ConvertTo-Json -Compress -Depth 7)}
$ok1=Capture 5; $ok2=Capture 6; $reset=Capture 4; $failed='{"Ok":false,"Demo":false}'
$cases=@(
 @{Name='normal';Responses=@($ok1,$ok2);Count=2;Code=0;Slots=2;Captured=2;Last='captured'},
 @{Name='unchanged-final';Responses=@($ok1,$ok1);Count=2;Code=0;Slots=2;Captured=1;Last='same-publication'},
 @{Name='disconnect-final';Responses=@($ok1,$failed);Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='throw-final';Responses=@($ok1,'THROW');Count=2;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='counter-reset-final';Responses=@($ok1,$reset);Count=2;Code=2;Slots=2;Captured=1;Last='counter-reset'},
 @{Name='early-disconnect';Responses=@($ok1,$failed);Count=3;Code=2;Slots=2;Captured=1;Last='not-read'},
 @{Name='zero-capture';Responses=@($failed);Count=1;Code=2;Slots=1;Captured=0;Last='not-read'}
)
$out=Join-Path $root ('run-'+[guid]::NewGuid().ToString('N')); [IO.Directory]::CreateDirectory($out)|Out-Null
$results=@(foreach($c in $cases){
 $env:DS213_SYNTHETIC_REPLY_FILE=Join-Path $out ($c.Name+'.jsonl'); [IO.File]::WriteAllLines($env:DS213_SYNTHETIC_REPLY_FILE,[string[]]$c.Responses)
 $path=Join-Path $out ($c.Name+'.ds213series'); $response=& pwsh -NoLogo -NoProfile -NonInteractive -File (Join-Path $repo 'DS213-Collect.ps1') -Path $path -Count $c.Count -PauseMs 350 2>&1; $exit=$LASTEXITCODE
 $receipt=($response|Out-String)|ConvertFrom-Json; $rec=Import-Ds213Series $path
 $correct=$receipt.Saved -and $receipt.Captured -eq $c.Captured -and $rec.Entries.Count -eq $c.Slots -and $rec.Entries[-1].Status -ceq $c.Last -and ($rec.Entries[0].Capture.Publication -eq 5 -or $c.Captured -eq 0)
 [pscustomobject]@{name=$c.Name;expectedExit=$c.Code;actualExit=$exit;dataCorrect=[bool]$correct;passed=($exit -eq $c.Code -and $correct)}
})
$proof=[pscustomobject]@{variant='actual-collector';scope='Synthetic local pipe substitute; actual collector and formats; no USB or real pipe';collectorSha=(Get-FileHash -LiteralPath (Join-Path $repo 'DS213-Collect.ps1')).Hash;results=$results;passed=@($results|Where-Object passed).Count;total=$results.Count}
$proof|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $out 'proof.json') -Encoding utf8
$proof|ConvertTo-Json -Depth 5
if($proof.passed -ne $proof.total){throw 'DS213_SERIES_TERMINAL_STATUS_FAILED'}
'DS213_SERIES_TERMINAL_STATUS_7_CHECKS_OK'
} finally { $env:DS213_SYNTHETIC_REPLY_FILE=$oldReplyFile }
