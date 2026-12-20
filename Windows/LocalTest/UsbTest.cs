using System;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using ProCam;

sealed class UsbTest : MemoryStream
{
    readonly MemoryStream input = new();
    public override ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken token = default)
        => input.ReadAsync(buffer[..Math.Min(buffer.Length, 3)], token);

    void Reply(int tag, string payload)
    {
        var bytes = Encoding.UTF8.GetBytes("<plist version=\"1.0\"><dict>" + payload + "</dict></plist>");
        foreach (var n in new[] { bytes.Length + 16, 1, 8, tag }) input.Write(BitConverter.GetBytes(n));
        input.Write(bytes);
    }

    public static async Task Run()
    {
        using var s = new UsbTest();
        s.Reply(1, "<key>DeviceList</key><array><dict><key>DeviceID</key><integer>42</integer><key>Properties</key><dict><key>ConnectionType</key><string>USB</string></dict></dict></array>");
        s.Reply(2, "<key>Number</key><integer>0</integer>");
        s.input.WriteByte(77);
        s.input.Position = 0;
        await UsbMux.Negotiate(s, CancellationToken.None);
        string sent = Encoding.UTF8.GetString(s.ToArray());
        if (!sent.Contains("<integer>42</integer>") || !sent.Contains("<integer>47290</integer>") || s.input.ReadByte() != 77)
            throw new Exception("USB packet mismatch");
        using var empty = new UsbTest();
        empty.Reply(1, "<key>DeviceList</key><array/>");
        empty.input.Position = 0;
        try { await UsbMux.Negotiate(empty, CancellationToken.None); throw new Exception("Expected rejection"); }
        catch (IOException) { }
        Console.WriteLine("USB handshake OK");
    }
}
