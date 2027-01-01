[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
# Fixed offline acceptance suite. No enumeration or calls to real USB devices.
if ($args.Count -ne 0) { Write-Host 'Keine weiteren Argumente erlaubt.'; exit 2 }
$tests=@(
    @{File='tests/Capture.Tests.ps1'; Markers=@('FULL_CAPTURE_ROUNDTRIP_OK','COMPARISON_COMPATIBILITY_OK','REFERENCE_SHIFT_AND_EXPORT_OK')},
    @{File='tests/SavedCaptureAnalysis.Tests.ps1'; Markers=@('DS213_SAVED_CAPTURE_ANALYSIS_FAILURE_DISTINCTION_4_CHECKS_OK')},
    @{File='tests/PublishedWindowNotice.Tests.ps1'; Markers=@('DS213_PUBLISHED_WINDOW_LABEL_AND_SHORT_NOTICE_8_FIXTURES_OK')},
    @{File='tests/DigitalReference.Tests.ps1'; Markers=@('DS213_DIGITAL_REFERENCE_CURSOR_AND_4_GUI_CASES_OK')},
    @{File='tests/LogicCapture.Tests.ps1'; Markers=@('DS213_MIXED_ANALYSE_SELFTEST_OK','DS213_MIXED_CAPTURE_OK','DS213_UART_THROUGH_USB_PAGE_BOUNDARY_OK')},
    @{File='tests/CliExportContract.Tests.ps1'; Markers=@('DS213_CLI_EXPORT_CONTRACT_4_CHECKS_OK')},
    @{File='tests/RelativePath.Tests.ps1'; Markers=@('DS213_RELATIVE_PATH_12_CHECKS_OK')},
    @{File='tests/DecodeOptionContract.Tests.ps1'; Markers=@('DS213_DECODE_OPTION_CONTRACT_14_CHECKS_OK')},
    @{File='tests/FiniteTiming.Tests.ps1'; Markers=@('DS213_FINITE_TIMING_10_CHECKS_OK')},
    @{File='tests/TimingAdvisory.Tests.ps1'; Markers=@('DS213_TIMING_PULSE_CLUSTER_4_REPLAY_10_CONTROL_OR_PRESERVATION_OK','DS213_TIMING_ADVISORY_10_REFERENCE_FIXTURES_14_ORDINAL_CANDIDATES_AND_CLI_OK')},
    @{File='tests/ProtocolExport.Tests.ps1'; Markers=@('DS213_ATOMIC_PROTOCOL_EXPORT_8_CHECKS_OK')},
    @{File='tests/LogicDecode.Tests.ps1'; Markers=@('DS213_UART_AND_I2C_DECODE_OK')},
    @{File='tests/I2cAddress.Tests.ps1'; Markers=@('DS213_I2C_ADDRESS_GUI_OK','DS213_I2C_ADDRESS_16_CHECKS_OK')},
    @{File='tests/I2cTailPartial.Tests.ps1'; Markers=@('DS213_I2C_TAIL_PARTIAL_7_CHECKS_OK')},
    @{File='tests/SerialCan.Tests.ps1'; Markers=@('DS213_UART_EXTENDED_FORMATS_OK','DS213_CLASSIC_CAN_FRAME_AND_ERRORS_OK','DS213_SIGNAL_CLI_AND_CAN_GUI_OK','DS213_ANALOG_UART_AND_DIFFERENTIAL_CAN_OK','DS213_BIT_TIMING_HYPOTHESES_OK','DS213_REPORT_SOURCE_PROVENANCE_OK','DS213_BAFANG_PASSIVE_PROFILE_OK')},
    @{File='tests/UartRecovery.Tests.ps1'; Markers=@('DS213_UART_RECOVERY_11_CASES_OK')},
    @{File='tests/UartTailNoise.Tests.ps1'; Markers=@('DS213_UART_TAIL_NOISE_32_CHECKS_OK')},
    @{File='tests/CanDlc.Tests.ps1'; Markers=@('DS213_CAN_DLC_26_CASES_OK')},
    @{File='tests/CanSummary.Tests.ps1'; Markers=@('DS213_CAN_SUMMARY_12_CHECKS_OK','DS213_CAN_SUMMARY_CLI_OK')},
    @{File='tests/EchoBuf.Tests.ps1'; Markers=@('DS213_ECHO_BUF_IMPORT_OK','DS213_ECHO_BUF_7_BAD_CASES_REJECTED','DS213_ECHO_BUF_ANALOG_NOT_INFERRED')},
    @{File='tests/SignalOverview.Tests.ps1'; Markers=@('DS213_SIGNAL_OVERVIEW_OK','DS213_SIGNAL_OVERVIEW_GUI_OK')},
    @{File='tests/VcdExport.Tests.ps1'; Markers=@('DS213_RAW_VCD_33_CHECKS_OK','DS213_VCD_GUI_RAW_EXPORT_AND_SOURCE_SWITCH_OK')},
    @{File='tests/MixedCsvPreservation.Tests.ps1'; Markers=@('DS213_MIXED_CSV_PRESERVATION_OK')},
    @{File='tests/AnalogCsvRoundtrip.Tests.ps1'; Markers=@('DS213_ANALOG_CSV_15_CHECKS_OK','DS213_ANALOG_CSV_GUI_ROUNDTRIP_OK')},
    @{File='tests/RawCsvNullByte.Tests.ps1'; Markers=@('DS213_RAW_CSV_NUL_24_CHECKS_OK')},
    @{File='tests/EchoCsv.Tests.ps1'; Markers=@('DS213_ECHO_CSV_IMPORT_OK','DS213_ECHO_CSV_10_BAD_CASES_REJECTED')},
    @{File='tests/BafangDlc.Tests.ps1'; Markers=@('DS213_BAFANG_CLASSIC_DLC_PROFILE_OK')},
    @{File='tests/BafangEvidence.Tests.ps1'; Markers=@('DS213_BAFANG_EVIDENCE_21_CHECKS_OK')},
    @{File='tests/LegacyUartRecovery.Tests.ps1'; Markers=@('DS213_LEGACY_UART_RECOVERY_OK')},
    @{File='DS213-Signalstudio.ps1'; Markers=@('DS213_SIGNALSTUDIO_UI_AND_EXPORT_OK','DS213_SIGNALSTUDIO_FILTERS_AND_FULL_EXPORT_OK','DS213_REPORT_PROVENANCE_AND_STALE_EXPORT_OK'); Args=@('-SelfTest')},
    @{File='DS213-Signalstudio.ps1'; Markers=@('DS213_SOURCE_SWITCH_OK'); Args=@('-SourceSwitchSelfTest')},
    @{File='DS213-Signalstudio.ps1'; Markers=@('TIMING_STATUS_CHECKS 13/13'); Args=@('-TimingStatusSelfTest')},
    @{File='tests/Paired.Tests.ps1'; Markers=@('PAIRED_TRANSPORT_OK')},
    @{File='tests/Period.Tests.ps1'; Markers=@('DS213_PERIOD_HINT_OK')},
    @{File='tests/AnalogQuality.Tests.ps1'; Markers=@('DS213_ANALOG_QUALITY_33_REFERENCE_AND_CONTROLS_OK','DS213_ANALOG_QUALITY_OPTIONAL_GUI_OK')},
    @{File='tests/LocalizedAnalogQuality.Tests.ps1'; Markers=@('DS213_LOCALIZED_ANALOG_GATE_54_FIXTURES_OK')},
    @{File='tests/Series.Tests.ps1'; Markers=@('DS213_SERIES_FORMAT_OK')},
    @{File='tests/CollectorReplyContract.Tests.ps1'; Markers=@('DS213_COLLECTOR_REPLY_CONTRACT_14_CHECKS_OK')},
    @{File='tests/UnambiguousJson.Tests.ps1'; Markers=@('DS213_UNAMBIGUOUS_JSON_9_CHECKS_OK')},
    @{File='tests/DecodeDisplayInvalidation.Tests.ps1'; Markers=@('DS213_DECODE_INPUT_INVALIDATION_19_CALLBACK_CHECKS_OK')},
    @{File='tests/SpiDecode.Tests.ps1'; Markers=@('DS213_MIXED_ANALYSE_SELFTEST_OK','DS213_DECODE_INPUT_INVALIDATION_NATIVE_10_CHECKS_OK','DS213_SPI_ALL_MODES_POLARITIES_BIT_ORDERS_AND_REJECTIONS_OK')},
    @{File='tests/Transport.Tests.ps1'; Markers=@('TRANSPORT_TEST_OK')},
    @{File='tests/Trigger.Tests.ps1'; Markers=@('DS213_TRIGGER_READBACK_AND_GATES_OK')},
    @{File='tests/Worker.Tests.ps1'; Markers=@('USB_WORKER_RECOVERY_OK')},
    @{File='tests/CaptureDisconnect.Tests.ps1'; Markers=@('DS213_CAPTURE_DISCONNECT_8_CHECKS_OK')},
    @{File='tests/ControlReadback.Tests.ps1'; Markers=@('DS213_CONTROL_READBACK_11_CHECKS_OK')},
    @{File='tests/StrictControl.Tests.ps1'; Markers=@('DS213_STRICT_CONTROL_21_CHECKS_OK')},
    @{File='tests/StrictCli.Tests.ps1'; Markers=@('DS213_STRICT_CLI_9_CHECKS_OK')},
    @{File='DS213-Dashboard.ps1'; Markers=@('DS213_DASHBOARD_SELFTEST_OK'); Args=@('-SelfTest')}
)
try {
    $shell=Join-Path $PSHOME 'pwsh.exe'
    if($PSVersionTable.PSVersion.Major -lt 7 -or -not (Test-Path -LiteralPath $shell -PathType Leaf)){throw 'PowerShell 7 fehlt.'}
    foreach($t in $tests) {
        $file=Join-Path $PSScriptRoot $t.File
        if(-not (Test-Path -LiteralPath $file -PathType Leaf)){throw "Testdatei fehlt: $($t.File)"}
    }
    Write-Host 'DS213 Offline-Gesamtpruefung – synthetische Daten, kein echter USB-Zugriff.'
    $passed=0
    foreach($t in $tests) {
        Write-Host ("[{0}/{1}] {2}" -f ($passed+1),$tests.Count,$t.File)
        $file=Join-Path $PSScriptRoot $t.File
        $child=@('-NoLogo','-NoProfile','-NonInteractive','-STA','-File',$file)
        if($t.Args){$child+=@($t.Args)}
        $output=@(& $shell @child 2>&1)
        $rc=$LASTEXITCODE
        $lines=@($output | ForEach-Object { "$_".Trim() })
        foreach($line in $lines){Write-Host "  $line"}
        if($rc -ne 0){throw "Test fehlgeschlagen: $($t.File) (Exit $rc)"}
        foreach($marker in $t.Markers){
            if($lines -cnotcontains $marker){throw "Erfolgsnachweis fehlt: $($t.File) ($marker)"}
        }
        $passed++
    }
    Write-Host "BESTANDEN $passed/$($tests.Count) Offline-Testreihen. Keine Hardwarepruefung."
    exit 0
} catch {
    Write-Host "NICHT BESTANDEN: $($_.Exception.Message)"
    exit 1
}
