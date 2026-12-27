$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$work=Join-Path ([IO.Path]::GetTempPath()) ('DS213-StrictCli-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work|Out-Null
try{
 Copy-Item -LiteralPath (Join-Path $root 'DS213-Cli.ps1') -Destination $work
 @"
function Open-Ds213 { [pscustomobject]@{Fake=`$true} }
function Close-Ds213(`$d){}
function Set-Ds213Control(`$Device,`$Kind,`$Arguments){ [IO.File]::AppendAllText((Join-Path `$PSScriptRoot 'calls.jsonl'),(ConvertTo-Json @{Kind=`$Kind;Args=`$Arguments} -Compress)+"``n") }
"@|Set-Content -LiteralPath (Join-Path $work 'DS213-Transport.ps1') -Encoding UTF8
 $script=Join-Path $work 'DS213-Cli.ps1';$calls=Join-Path $work 'calls.jsonl'
 $shell=Join-Path $PSHOME 'pwsh.exe'
 $cases=@(
  @{Name='fraction';Args=@('-Action','timebase','-Index','1.5')},
  @{Name='hex';Args=@('-Action','timebase','-Index','0x10')},
  @{Name='exponent';Args=@('-Action','timebase','-Index','1e1')},
  @{Name='sign';Args=@('-Action','timebase','-Index','+1')},
  @{Name='range';Args=@('-Action','timebase','-Index','22')},
  @{Name='trigger fraction';Args=@('-Action','trigger','-Source','1.5','-Edge','0')},
  @{Name='missing edge';Args=@('-Action','trigger','-Source','0')},
  @{Name='position fraction';Args=@('-Action','position','-Position','95.5')}
 )
 $failed=[Collections.Generic.List[string]]::new()
 foreach($c in $cases){
  $before=if(Test-Path -LiteralPath $calls){(Get-Item -LiteralPath $calls).Length}else{0}
  $null=& $shell -NoLogo -NoProfile -File $script @($c.Args) 2>&1
  $code=$LASTEXITCODE
  $after=if(Test-Path -LiteralPath $calls){(Get-Item -LiteralPath $calls).Length}else{0}
  if($code -eq 0 -or $before -ne $after){$failed.Add($c.Name)}
 }
 $response=& $shell -NoLogo -NoProfile -File $script -Action timebase -Index 014 2>&1
 if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $calls) -or ((Get-Content -LiteralPath $calls -Tail 1|ConvertFrom-Json).Args.Index -ne 14)){$failed.Add('valid decimal')}
 [pscustomobject]@{Checks=9;Failed=$failed.Count;Failures=@($failed);PhysicalDeviceUsed=$false}|ConvertTo-Json -Compress
 if($failed.Count){exit 1}
 'DS213_STRICT_CLI_9_CHECKS_OK'
}finally{
 $resolved=(Resolve-Path -LiteralPath $work).Path
 if($resolved -eq $work -and (Split-Path $resolved -Leaf) -match '^DS213-StrictCli-[0-9a-f]{32}$'){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
