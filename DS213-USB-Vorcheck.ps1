[CmdletBinding()]
param([switch]$SelfTest)
$ErrorActionPreference='Stop'
function Get-DS213Readiness([int]$Count){
    if($Count -lt 0){throw 'Invalid interface count'}
    if($Count -eq 0){return 'NOT_PRESENT'}
    if($Count -eq 1){return 'INTERFACE_PRESENT_NOT_HANDSHAKEN'}
    return 'MULTIPLE_INTERFACES'
}
if($SelfTest){
    $cases=@(@(0,'NOT_PRESENT'),@(1,'INTERFACE_PRESENT_NOT_HANDSHAKEN'),@(2,'MULTIPLE_INTERFACES'),@(15,'MULTIPLE_INTERFACES'))
    foreach($c in $cases){if((Get-DS213Readiness $c[0]) -ne $c[1]){throw 'Readiness assertion failed'}}
    $rejected=$false;try{Get-DS213Readiness -1|Out-Null}catch{$rejected=$true}
    if(!$rejected){throw 'Negative count accepted'}
    'SELFTEST PASS 5/5';exit 0
}
if(!$IsWindows){throw 'Windows erforderlich'}
if(-not ('DS213InterfaceCountOnly' -as [type])){
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.ComponentModel;
public static class DS213InterfaceCountOnly {
 [StructLayout(LayoutKind.Sequential)] struct InterfaceData { public int Size; public Guid Guid; public uint Flags; public IntPtr Reserved; }
 [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern IntPtr SetupDiGetClassDevs(ref Guid guid,string enumerator,IntPtr wnd,uint flags);
 [DllImport("setupapi.dll",SetLastError=true)] static extern bool SetupDiEnumDeviceInterfaces(IntPtr set,IntPtr dev,ref Guid guid,uint index,ref InterfaceData info);
 [DllImport("setupapi.dll",SetLastError=true)] static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);
 public static int Count(){
   Guid g=new Guid("c850dc8e-1ae7-4e98-8cd2-00b5f3740d13");
   IntPtr set=SetupDiGetClassDevs(ref g,null,IntPtr.Zero,0x12);
   if(set==new IntPtr(-1))throw new Win32Exception(Marshal.GetLastWin32Error());
   try {
     for(uint i=0;i<1024;i++){
       var d=new InterfaceData{Size=Marshal.SizeOf(typeof(InterfaceData))};
       if(!SetupDiEnumDeviceInterfaces(set,IntPtr.Zero,ref g,i,ref d)){
         int err=Marshal.GetLastWin32Error();
         if(err==259)return (int)i;
         throw new Win32Exception(err);
       }
     }
     throw new InvalidOperationException("Unexpected interface count");
   } finally {SetupDiDestroyDeviceInfoList(set);}
 }
}
"@
}
$count=[DS213InterfaceCountOnly]::Count()
[pscustomobject]@{count=$count;state=(Get-DS213Readiness $count);device_opened=$false;commands_sent=$false;actual_usb_data_verified=$false}|ConvertTo-Json
