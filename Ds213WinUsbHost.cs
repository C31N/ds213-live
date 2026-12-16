using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public sealed class Ds213WinUsbHost : IDisposable {
    static readonly Guid InterfaceId = new Guid("c850dc8e-1ae7-4e98-8cd2-00b5f3740d13");
    static readonly IntPtr Invalid = new IntPtr(-1);
    SafeFileHandle file;
    IntPtr usb;
    bool broken;
    [StructLayout(LayoutKind.Sequential)] struct InterfaceData { public int Size; public Guid Guid; public uint Flags; public IntPtr Reserved; }
    [StructLayout(LayoutKind.Sequential, Pack=1)] struct UsbInterface { public byte Length, Type, Number, Alternate, EndpointCount, Class, Subclass, Protocol, Index; }
    [StructLayout(LayoutKind.Sequential)] struct PipeInfo { public int Type; public byte Id; public ushort Packet; public byte Interval; }
    [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern IntPtr SetupDiGetClassDevs(ref Guid guid, string enumerator, IntPtr wnd, uint flags);
    [DllImport("setupapi.dll", SetLastError=true)] static extern bool SetupDiEnumDeviceInterfaces(IntPtr set, IntPtr dev, ref Guid guid, uint index, ref InterfaceData info);
    [DllImport("setupapi.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern bool SetupDiGetDeviceInterfaceDetail(IntPtr set, ref InterfaceData info, IntPtr dest, uint capacity, out uint need, IntPtr dev);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sa, uint open, uint flags, IntPtr templ);
    [DllImport("winusb.dll", SetLastError=true)] static extern bool WinUsb_Initialize(SafeFileHandle file, out IntPtr usb);
    [DllImport("winusb.dll")] static extern bool WinUsb_Free(IntPtr usb);
    [DllImport("winusb.dll", SetLastError=true)] static extern bool WinUsb_GetDescriptor(IntPtr usb, byte type, byte index, ushort language, [Out] byte[] buffer, uint size, out uint received);
    [DllImport("winusb.dll", SetLastError=true)] static extern bool WinUsb_QueryInterfaceSettings(IntPtr usb, byte alternate, out UsbInterface desc);
    [DllImport("winusb.dll", SetLastError=true)] static extern bool WinUsb_QueryPipe(IntPtr usb, byte alternate, byte index, out PipeInfo pipe);
    [DllImport("winusb.dll", SetLastError=true)] static extern bool WinUsb_SetPipePolicy(IntPtr usb, byte pipe, uint policy, uint len, ref uint val);
    [DllImport("winusb.dll", SetLastError=true)] static extern bool WinUsb_WritePipe(IntPtr usb, byte pipe, byte[] data, uint length, out uint sent, IntPtr overlapped);
    [DllImport("winusb.dll", SetLastError=true)] static extern bool WinUsb_ReadPipe(IntPtr usb, byte pipe, [Out] byte[] data, uint length, out uint received, IntPtr overlapped);

    static Exception Error(string op) { return new Win32Exception(Marshal.GetLastWin32Error(), op); }
    static List<string> Discover() {
        var g=InterfaceId;
        IntPtr set=SetupDiGetClassDevs(ref g,null,IntPtr.Zero,0x12);
        if(set==Invalid) throw Error("USB-Gerätesuche");
        var paths=new List<string>();
        try {
            for(uint i=0;i<16;i++) {
                var d=new InterfaceData { Size=Marshal.SizeOf<InterfaceData>() };
                if(!SetupDiEnumDeviceInterfaces(set,IntPtr.Zero,ref g,i,ref d)) {
                    if(Marshal.GetLastWin32Error()==259) break;
                    throw Error("USB-Schnittstelle");
                }
                uint need;
                SetupDiGetDeviceInterfaceDetail(set,ref d,IntPtr.Zero,0,out need,IntPtr.Zero);
                if(Marshal.GetLastWin32Error()!=122 || need<8 || need>32768) throw Error("USB-Pfadgröße");
                IntPtr buf=Marshal.AllocHGlobal((int)need);
                try {
                    Marshal.WriteInt32(buf,IntPtr.Size==8?8:6);
                    if(!SetupDiGetDeviceInterfaceDetail(set,ref d,buf,need,out need,IntPtr.Zero))throw Error("USB-Pfad");
                    var p=Marshal.PtrToStringUni(IntPtr.Add(buf,4));
                    if(String.IsNullOrEmpty(p) || !p.StartsWith(@"\\?\usb#", StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException("Unerwartete Gerätekennung");
                    paths.Add(p);
                } finally { Marshal.FreeHGlobal(buf); }
            }
        } finally { SetupDiDestroyDeviceInfoList(set); }
        return paths;
    }
    public static int Count() { return Discover().Count; }
    public static bool IsPrivateReviewIdentity(byte[] d) {
        return d!=null&&d.Length==18&&d[0]==18&&d[1]==1&&d[7]==64&&
            d[8]==0x83&&d[9]==0x04&&d[10]==0x20&&d[11]==0x57&&
            (((d[12]>=0x13&&d[12]<=0x19)||d[12]==0x20||d[12]==0x21||d[12]==0x22||d[12]==0x23||d[12]==0x24||d[12]==0x25||d[12]==0x26||d[12]==0x27))&&d[13]==0x02&&d[16]==0&&d[17]==1;
    }
    public static void CheckLayout() {
        if(Marshal.SizeOf<InterfaceData>()!=(IntPtr.Size==8?32:28) ||
           Marshal.SizeOf<UsbInterface>()!=9 || Marshal.SizeOf<PipeInfo>()!=12 ||
           Marshal.OffsetOf<PipeInfo>("Packet").ToInt32()!=6)
            throw new InvalidOperationException("Windows-Strukturlayout");
    }
    public Ds213WinUsbHost() {
        CheckLayout();
        var paths=Discover();
        if(paths.Count!=1) throw new InvalidOperationException("Genau ein DS213-Live-Gerät erforderlich. Verbunden: "+paths.Count);
        try {
            file=CreateFile(paths[0],0xc0000000,0,IntPtr.Zero,3,0x40000000,IntPtr.Zero);
            if(file.IsInvalid) throw Error("USB öffnen");
            if(!WinUsb_Initialize(file,out usb))throw Error("WinUSB initialisieren");
            var dev=new byte[18];
            uint got;
            if(!WinUsb_GetDescriptor(usb,1,0,0,dev,18,out got))throw Error("USB-Gerätekennung lesen");
            if(got==18) revision=dev[12];
            if(got!=18||!IsPrivateReviewIdentity(dev))throw new InvalidOperationException("Nicht das private DS213-Testprofil");
            UsbInterface d;
            if(!WinUsb_QueryInterfaceSettings(usb,0,out d))throw Error("Schnittstelle lesen");
            if(d.Length!=9 || d.Type!=4 || d.Number!=0 || d.Alternate!=0 || d.Class!=255 || d.Subclass!=0 || d.Protocol!=0 || d.EndpointCount!=2)
                throw new InvalidOperationException("Falsches USB-Profil");
            var ids=new HashSet<byte>();
            for(byte i=0;i<2;i++){
                PipeInfo p;
                if(!WinUsb_QueryPipe(usb,0,i,out p))throw Error("Datenkanal lesen");
                if(p.Type!=2||p.Packet!=64||(p.Id!=0x02&&p.Id!=0x81)||!ids.Add(p.Id))
                    throw new InvalidOperationException("Falscher USB-Datenkanal");
                uint ms=1000;
                if(!WinUsb_SetPipePolicy(usb,p.Id,3,4,ref ms))throw Error("USB-Zeitlimit");
            }
            DrainPreviousReply();
        } catch { Dispose();throw; }
    }

    // The device accepts only one request at a time. If an earlier process died
    // after OUT, it can leave an IN reply pending and the next OUT permanently NAKed.
    // Once we own the verified interface exclusively, discard at most one reply
    // (or a tail) BEFORE sending anything. Never retry a command or expose old data.
    public uint DiscardedInputBytes { get; private set; }

    private void DrainPreviousReply() {
        const byte inputPipe = 0x81;
        const uint pipeTransferTimeout = 3;
        const int timeout = 121; // ERROR_SEM_TIMEOUT: no packet arrived.
        uint startupMilliseconds = 160;
        if(!WinUsb_SetPipePolicy(usb,inputPipe,pipeTransferTimeout,4,ref startupMilliseconds))
            throw Error("USB-Startzeitlimit");
        // Maximum protocol response is 519 bytes; allocate a multiple of 64.
        byte[] oldReply = new byte[576];
        uint received;
        if(WinUsb_ReadPipe(usb,inputPipe,oldReply,(uint)oldReply.Length,out received,IntPtr.Zero)) {
            if(received>519)throw new InvalidOperationException("Unerwartete Daten beim USB-Neustart");
            DiscardedInputBytes=received;
        } else {
            int error=Marshal.GetLastWin32Error();
            if(error!=timeout || received!=0)throw new Win32Exception(error,"USB-Restantwort");
        }
        uint normalMilliseconds = 1000;
        if(!WinUsb_SetPipePolicy(usb,inputPipe,pipeTransferTimeout,4,ref normalMilliseconds))
            throw Error("USB-Zeitlimit wiederherstellen");
    }
    private readonly byte revision;
    public byte Revision { get { return revision; } }
    public byte[] Exchange(byte[] req) {
        if(broken||usb==IntPtr.Zero || req==null||req.Length!=8||req[0]!=68||req[1]!=83||req[2]!=1||req[3]<1||(req[3]>8 && !(req[3]==9 && (revision==0x18 || revision==0x19 || revision==0x20 || revision==0x21 || revision==0x22 || revision==0x23 || (revision==0x24||revision==0x25||revision==0x26||revision==0x27)) && req[4]<=21 && req[5]==0 && req[6]==0) && !(req[3]==10 && (revision==0x20 || revision==0x21 || revision==0x22 || revision==0x23 || (revision==0x24||revision==0x25||revision==0x26||revision==0x27)) && req[4]==0 && req[5]==0 && req[6]==0) && !(req[3]==11 && (revision==0x22 || revision==0x23 || (revision==0x24||revision==0x25||revision==0x26||revision==0x27)) && req[4]<=1 && req[5]<=9 && req[6]>=1 && req[6]<=4) && !(req[3]==12 && (revision==0x22 || revision==0x23 || (revision==0x24||revision==0x25||revision==0x26||revision==0x27)) && req[4]<=1 && req[5]==0 && req[6]==0) && !(req[3]==13 && (revision==0x23 || (revision==0x24||revision==0x25||revision==0x26||revision==0x27)) && req[4]<=1 && req[5]>=5 && req[5]<=195 && req[6]==0) && !(req[3]==14 && (revision==0x23 || (revision==0x24||revision==0x25||revision==0x26||revision==0x27)) && req[4]<=1 && req[5]==0 && req[6]==0) && !(req[3]==15 && (revision==0x24||revision==0x25||revision==0x26||revision==0x27) && req[4]>=16 && req[4]<=240 && req[5]==0 && req[6]==0) && !(((req[3]==16 && (revision==0x25||revision==0x26||revision==0x27))||(req[3]==17 && (revision==0x26||revision==0x27))) && req[4]<=2 && ((req[4]==0 && req[5]==0 && req[6]==0)||(req[4]>0 && (req[5]!=0 || req[6]!=0)))) && !(req[3]==18 && revision==0x27 && req[6]==0 && ((req[4]==255 && req[5]==0)||(req[4]<=3 && req[5]<=1))))||req[7]!=0)throw new InvalidOperationException("Ungültige oder geschlossene Sitzung");
        try {
            uint sent,got;
            if(!WinUsb_WritePipe(usb,2,req,8,out sent,IntPtr.Zero))throw Error("USB senden");
            if(sent!=8)throw new InvalidOperationException("Unvollständiger USB-Befehl");
            // A multiple of the endpoint size satisfies WinUSB transfer alignment.
            byte[] buf=new byte[576];
            if(!WinUsb_ReadPipe(usb,0x81,buf,(uint)buf.Length,out got,IntPtr.Zero))throw Error("USB lesen");
            if(got<7||got>519||buf[0]!=68||buf[1]!=83||buf[2]!=1||buf[3]!=req[3]||got!=(uint)(7+buf[5]+256*buf[6]))
                throw new InvalidOperationException("Ungültiges USB-Antwortpaket");
            Array.Resize(ref buf,(int)got);
            return buf;
        } catch {broken=true;Dispose();throw;}
    }
    public void Dispose() {
        if(usb!=IntPtr.Zero){WinUsb_Free(usb);usb=IntPtr.Zero;}
        if(file!=null){file.Dispose();file=null;}
    }
}
