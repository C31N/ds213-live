[CmdletBinding()]
param([switch]$SelfTest,[string]$LiveTestPath)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework
. (Join-Path $PSScriptRoot 'DS213-Recording.ps1')
. (Join-Path $PSScriptRoot 'DS213-Logic.ps1')
[xml]$x=@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        Title="DS213: UART-Start erfassen" Width="640" SizeToContent="Height" MinWidth="560"
        WindowStartupLocation="CenterScreen" Background="#101B2D" Foreground="#E8F0FB"
        FontFamily="Segoe UI" FontSize="15">
 <StackPanel Margin="24">
  <TextBlock Text="UART-Start erfassen" FontSize="27" FontWeight="SemiBold"/>
  <TextBlock Margin="0,6,0,15" TextWrapping="Wrap" Foreground="#B8CAE3"
     Text="Speichert den ersten vollständigen UART-Start mit geprüftem Vorlauf. Die Liveansicht muss laufen. Geräteeinstellungen bleiben unverändert."/>
  <StackPanel Name="Form">
   <WrapPanel>
    <TextBlock Text="Kanal" Margin="0,5,8,0"/>
    <ComboBox Name="Channel" Width="82" SelectedIndex="2" Margin="0,0,24,8">
      <ComboBoxItem Content="A"/><ComboBoxItem Content="B"/><ComboBoxItem Content="C"/><ComboBoxItem Content="D"/>
    </ComboBox>
    <TextBlock Text="Samples pro Bit" Margin="0,5,8,0"/>
    <TextBox Name="Rate" Text="15,625" Width="86" Height="29" Margin="0,0,14,8" Padding="4,2"/>
    <TextBlock Text="8N1" Margin="0,5,0,0" Foreground="#B8CAE3"/>
   </WrapPanel>
   <WrapPanel Name="Analog" Visibility="Collapsed">
    <TextBlock Text="ADC-Schwelle tief" Margin="0,6,8,0"/>
    <TextBox Name="Low" Width="64" Height="29" Margin="0,0,14,8" Padding="4,2"/>
    <TextBlock Text="hoch" Margin="0,6,8,0"/>
    <TextBox Name="High" Width="64" Height="29" Margin="0,0,12,8" Padding="4,2"/>
    <TextBlock Text="CH A/B: DC, keine Volt" Margin="0,6,0,0" Foreground="#B8CAE3"/>
   </WrapPanel>
   <TextBlock Name="Need" Margin="0,4,0,12" Foreground="#B8CAE3" TextWrapping="Wrap"/>
  </StackPanel>
  <WrapPanel Margin="0,0,0,11">
   <Button Name="Go" Content="Speicherort wählen und starten" Padding="12,7" Margin="0,0,9,0"/>
   <Button Name="Cancel" Content="Abbrechen" IsEnabled="False" Padding="12,7" Margin="0,0,9,0"/>
   <Button Name="Open" Content="In Analyse öffnen" IsEnabled="False" Padding="12,7"/>
  </WrapPanel>
  <ProgressBar Name="Busy" Height="4" IsIndeterminate="False" Visibility="Hidden" Margin="0,0,0,10"/>
  <Border Background="#1E304C" CornerRadius="7" Padding="12">
   <TextBlock Name="Status" Text="Bereit. Suchzeit: bis zu 20 Sekunden." TextWrapping="Wrap" MinHeight="44"/>
  </Border>
 </StackPanel>
</Window>
"@
$window=[Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($x))
$ui=@{}
foreach($n in 'Form','Channel','Rate','Analog','Low','High','Need','Go','Cancel','Open','Busy','Status'){$ui[$n]=$window.FindName($n)}
$script:worker=$null;$script:stdout=$null;$script:stderr=$null;$script:options=$null
$script:outputPath=$null;$script:clock=$null;$script:lastFile=$null
$timer=[Windows.Threading.DispatcherTimer]::new()
$timer.Interval=[timespan]::FromMilliseconds(150)
function Parse-Rate {
    $rate=0.0
    if(![double]::TryParse($ui.Rate.Text.Trim().Replace(',','.'),[Globalization.NumberStyles]::AllowDecimalPoint,[Globalization.CultureInfo]::InvariantCulture,[ref]$rate) -or $rate -lt 8 -or [Math]::Ceiling(9.5*$rate)+[Math]::Ceiling(10*$rate) -gt 512){throw 'Bitte 8 bis etwa 26 Samples pro Bit wählen, damit Vorlauf und Byte in den Messblock passen.'}
    $rate
}
function Read-Options {
    $ch=[string]$ui.Channel.SelectedItem.Content
    if($ch -notin 'A','B','C','D'){throw 'Kanal wählen.'}
    $rate=Parse-Rate;$low=0;$high=0
    if($ch -in 'A','B' -and (![int]::TryParse($ui.Low.Text,[ref]$low) -or ![int]::TryParse($ui.High.Text,[ref]$high) -or $low -lt 0 -or $high -gt 255 -or $high-$low -lt 4)){throw 'Für A/B zwei ADC-Schwellen von 0 bis 255 mit mindestens vier Counts Abstand eingeben.'}
    @{Channel=$ch;Rate=$rate;Low=$low;High=$high}
}
function Refresh-Hint {
    $ui.Analog.Visibility=if($ui.Channel.SelectedIndex -in 0,1){'Visible'}else{'Collapsed'}
    try{
        $r=Parse-Rate
        $ui.Need.Text='Mindestens {0} Samples vor der Flanke und {1} ab dem Start.' -f [Math]::Ceiling(9.5*$r),[Math]::Ceiling(10*$r)
    }catch{$ui.Need.Text=$_.Exception.Message}
}
function Set-DialogBusy([bool]$state) {
    $ui.Form.IsEnabled=!$state;$ui.Go.IsEnabled=!$state;$ui.Cancel.IsEnabled=$state
    $ui.Open.IsEnabled=!$state -and !!$script:lastFile
    $ui.Busy.IsIndeterminate=$state;$ui.Busy.Visibility=if($state){'Visible'}else{'Hidden'}
}
function Start-Search($settings,[string]$path){
    if($script:worker){throw 'Eine Suche läuft bereits.'}
    if([IO.Path]::GetExtension($path) -ine '.ds213rec' -or [IO.File]::Exists($path)){throw 'Bitte einen neuen Dateinamen mit .ds213rec wählen. Vorhandene Dateien bleiben unverändert.'}
    $ps=[Diagnostics.ProcessStartInfo]::new()
    $ps.FileName=(Get-Command pwsh).Source;$ps.UseShellExecute=$false;$ps.CreateNoWindow=$true
    $ps.RedirectStandardOutput=$true;$ps.RedirectStandardError=$true
    $rate=[string]$settings.Rate.ToString([Globalization.CultureInfo]::InvariantCulture)
    foreach($a in '-NoLogo','-NoProfile','-File',(Join-Path $PSScriptRoot 'DS213-UartCapture.ps1'),'-ReturnRecording','-Channel',$settings.Channel,'-SamplesPerBit',$rate,'-TimeoutSeconds','20'){$ps.ArgumentList.Add($a)}
    if($settings.Channel -in 'A','B'){foreach($a in '-Low',([string]$settings.Low),'-High',([string]$settings.High)){$ps.ArgumentList.Add($a)}}
    $script:lastFile=$null;$script:options=$settings;$script:outputPath=$path
    $script:worker=[Diagnostics.Process]::Start($ps)
    $script:stdout=$script:worker.StandardOutput.ReadToEndAsync()
    $script:stderr=$script:worker.StandardError.ReadToEndAsync()
    $script:clock=[Diagnostics.Stopwatch]::StartNew()
    $ui.Status.Text='Warte auf ein vollständiges Startbyte mit Leerlauf …'
    Set-DialogBusy $true
    $timer.Start()
}
function Confirm-Result($result,$settings,[string]$path){
    if(!$result.Found -or $result.Saved -or $result.Channel -cne $settings.Channel -or [long]$result.Windows -lt 1){throw 'Unvollständige Suchantwort.'}
    $rec=ConvertTo-Ds213Recording $result.Capture
    if($rec.Origin -cne 'device-window' -or $rec.Format -cne 'ds213.raw-mixed.v1'){throw 'Kein echter Messblock.'}
    $bits=[byte[]]$rec.($settings.Channel)
    if($settings.Channel -in 'A','B'){
        if($rec.('Coupling'+$settings.Channel) -notin 1,3){throw 'Analoge Spur ist nicht DC-gekoppelt.'}
        $bits=[byte[]]@(Convert-Ds213UartAnalogBits $bits $settings.Low $settings.High)
    }
    $hit=Find-Ds213UartStartWindow $bits $settings.Rate
    if(!$hit){throw 'Startflanke konnte in der Aufnahme nicht bestätigt werden.'}
    Export-Ds213Recording $rec $path
    $script:lastFile=$path
    $ui.Status.Text=("Gespeichert: 0x{0:X2} auf CH {1}, Start bei Sample {2}, {3} Samples Vorlauf.`n{4}" -f $hit.Byte,$settings.Channel,$hit.Start,$hit.IdleBefore,$path)
}
function Stop-Search([string]$message){
    $timer.Stop()
    $p=$script:worker;$script:worker=$null
    if($p){try{if(!$p.HasExited){$p.Kill()}}catch{}finally{$p.Dispose()}}
    $ui.Status.Text=$message
    Set-DialogBusy $false
}
function Search-Tick {
    $p=$script:worker
    if(!$p){return}
    if($script:clock.Elapsed.TotalSeconds -gt 32){Stop-Search 'Zeitlimit erreicht. Keine Datei gespeichert.';return}
    if(!$p.HasExited -or !$script:stdout.IsCompleted -or !$script:stderr.IsCompleted){
        $ui.Status.Text='Warte auf ein vollständiges Startbyte mit Leerlauf … {0:0} s' -f $script:clock.Elapsed.TotalSeconds
        return
    }
    $timer.Stop()
    try{
        $code=$p.ExitCode
        if($code -eq 1){throw (($script:stderr.Result -replace '\x1b\[[0-9;]*m','').Trim())}
        $r=$script:stdout.Result|ConvertFrom-Json -DateKind String -ErrorAction Stop
        if($code -eq 3){
            $b=$r.Budget
            if($b.MaxRate -lt 8){$ui.Status.Text="Aktueller Messblock: höchstens $($b.Available) Samples, benötigt: $($b.Required). Bei dieser Blockgröße passt kein UART-Start. Zeitbasis am Gerät prüfen."}
            else{$ui.Status.Text="Aktueller Messblock: höchstens $($b.Available) Samples, benötigt: $($b.Required). Wähle eine passende Zeitbasis (max. $($b.MaxRate.ToString('0.00',[Globalization.CultureInfo]::GetCultureInfo('de-DE'))) Samples/Bit). Keine Datei gespeichert."}
        }
        elseif($code -eq 2){$ui.Status.Text="Kein sicherer Start in $($r.Windows) neuen Messblöcken. Davon $($r.TooShort) zu kurz. Keine Datei gespeichert. Prüfe Signal und Vorlauf."}
        elseif($code -eq 0){Confirm-Result $r $script:options $script:outputPath}
        else{throw 'Unerwartetes Suchergebnis.'}
    }catch{
        $m=$_.Exception.Message
        if($m.Length -gt 280){$m=$m.Substring(0,280)}
        $ui.Status.Text='Nicht gespeichert: '+$m
    }finally{
        $script:worker=$null;$p.Dispose();Set-DialogBusy $false
    }
}
$ui.Channel.Add_SelectionChanged({Refresh-Hint})
$ui.Rate.Add_TextChanged({Refresh-Hint})
$ui.Go.Add_Click({
    try{
        $settings=Read-Options
        $d=[Microsoft.Win32.SaveFileDialog]::new()
        $d.Filter='DS213-Aufnahme (*.ds213rec)|*.ds213rec';$d.DefaultExt='.ds213rec';$d.AddExtension=$true
        $d.FileName='DS213-UART-'+[datetime]::Now.ToString('yyyyMMdd-HHmmss')
        if($d.ShowDialog($window)){Start-Search $settings $d.FileName}
    }catch{$ui.Status.Text=$_.Exception.Message}
})
$ui.Cancel.Add_Click({if($script:worker){Stop-Search 'Suche abgebrochen. Keine Datei gespeichert.'}})
$ui.Open.Add_Click({
    if(!$script:lastFile){return}
    try{
        $p=[Diagnostics.ProcessStartInfo]::new();$p.FileName=(Get-Command pwsh).Source;$p.UseShellExecute=$false;$p.CreateNoWindow=$true
        foreach($a in '-NoProfile','-STA','-File',(Join-Path $PSScriptRoot 'DS213-Analyse.ps1'),'-Path',$script:lastFile){$p.ArgumentList.Add($a)}
        [Diagnostics.Process]::Start($p).Dispose()
    }catch{$ui.Status.Text='Aufnahme ist gespeichert. Die Analyse ließ sich nicht öffnen.'}
})
$timer.Add_Tick({Search-Tick})
$window.Add_Closing({if($script:worker){Stop-Search 'Suche abgebrochen.'}})
Refresh-Hint
if($SelfTest){
    $ui.Channel.SelectedIndex=0
    $rejected=$false;try{$null=Read-Options}catch{$rejected=$true}
    if(!$rejected -or $ui.Analog.Visibility -ne 'Visible' -or $ui.Need.Text -notmatch '149.*157'){throw 'Validierung oder Vorlaufhinweis'}
    $ui.Low.Text='170';$ui.High.Text='210'
    $configured=Read-Options
    $test=Join-Path $env:TEMP ('DS213-dialog-'+[guid]::NewGuid().ToString('N')+'.ds213rec')
    try{
        # Commit owns the file only on the dispatcher; a stopped search returns no data to this function.
        $b=[Collections.Generic.List[byte]]::new()
        for($i=0;$i -lt 180;$i++){$b.Add(238)}
        $raw=@(0,0,1,1,0,1,0,0,1,1) # UART 0x96, LSB first
        for($i=0;$i -lt 179;$i++){ $k=[Math]::Min(9,[int][Math]::Floor($i/15.625)); $b.Add([byte]$(if($raw[$k]){238}else{149})) }
        $r=New-Ds213DemoRecording
        $r.Origin='device-window';$r.Format='ds213.raw-mixed.v1';$r.Count=359;$r.A=$b.ToArray();$r.B=[byte[]]::new(359)
        Add-Member -InputObject $r -NotePropertyName C -NotePropertyValue ([byte[]]::new(359))
        Add-Member -InputObject $r -NotePropertyName D -NotePropertyValue ([byte[]]::new(359))
        Confirm-Result @{Found=$true;Saved=$false;Windows=1;Channel='A';Capture=$r} $configured $test
        if($ui.Status.Text -notmatch '0x96.*180.*180' -or !(Test-Path -LiteralPath $test) -or (Import-Ds213Recording $test).Count -ne 359){throw 'Dialog commit path'}
        $original=(Get-FileHash -LiteralPath $test).Hash
        $over=$false;try{Confirm-Result @{Found=$true;Saved=$false;Windows=1;Channel='A';Capture=$r} $configured $test}catch{$over=$true}
        if(!$over -or (Get-FileHash -LiteralPath $test).Hash -ne $original){throw 'Dialog overwrote an existing capture'}
    }finally{[IO.File]::Delete($test)}
    $testCancelled=Join-Path $env:TEMP ('DS213-cancel-'+[guid]::NewGuid().ToString('N')+'.ds213rec')
    $p=[Diagnostics.ProcessStartInfo]::new()
    $p.FileName=(Get-Command pwsh).Source;$p.CreateNoWindow=$true;$p.UseShellExecute=$false
    foreach($a in '-NoProfile','-Command','Start-Sleep -Seconds 10'){$p.ArgumentList.Add($a)}
    $script:worker=[Diagnostics.Process]::Start($p)
    $script:outputPath=$testCancelled;$script:lastFile=$null
    Set-DialogBusy $true
    $ui.Cancel.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    Search-Tick
    if($script:worker -or !$ui.Go.IsEnabled -or $ui.Cancel.IsEnabled -or (Test-Path -LiteralPath $testCancelled) -or $ui.Status.Text -notmatch 'abgebrochen'){throw 'Cancelled dialog can still commit'}
    $window.Close();'DS213_UART_DIALOG_SELFTEST_OK';return
}
if($LiveTestPath){
    $ui.Channel.SelectedIndex=0;$ui.Low.Text='170';$ui.High.Text='210'
    Start-Search (Read-Options) $LiveTestPath
    while($script:worker){Start-Sleep -Milliseconds 150;Search-Tick}
    $ui.Status.Text
    $ok=!!$script:lastFile
    $window.Close()
    if(!$ok){exit 2};exit 0
}
$null=$window.ShowDialog()