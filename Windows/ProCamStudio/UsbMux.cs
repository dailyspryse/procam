using System;
using System.Buffers.Binary;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Xml.Linq;

namespace ProCam;

// Apple Mobile Device Service. After Connect the same stream carries ProCam.
internal static class UsbMux
{
    internal static async Task Open(TcpClient client, CancellationToken token)
    {
        await client.ConnectAsync(IPAddress.Loopback, 27015, token);
        await Negotiate(client.GetStream(), token);
    }

    private static XElement? Field(XElement? dict, string key) =>
        dict?.Elements("key").FirstOrDefault(k => k.Value == key)?.ElementsAfterSelf().FirstOrDefault();

    internal static async Task Negotiate(Stream stream, CancellationToken token)
    {
        async Task<XElement> Request(string type, int tag, string fields = "")
        {
            var body = Encoding.UTF8.GetBytes($"<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>MessageType</key><string>{type}</string><key>ProgName</key><string>ProCamStudio</string><key>kLibUSBMuxVersion</key><integer>3</integer>{fields}</dict></plist>");
            var header = new byte[16];
            int i = 0;
            foreach (int value in new[] { body.Length + 16, 1, 8, tag })
                BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(4 * i++), value);
            await stream.WriteAsync(header, token);
            await stream.WriteAsync(body, token);
            await stream.ReadExactlyAsync(header, token);
            int Read(int offset) => BinaryPrimitives.ReadInt32LittleEndian(header.AsSpan(offset));
            if (Read(0) is <= 16 or > 1048576 || Read(4) != 1 || Read(8) != 8 || Read(12) != tag)
                throw new InvalidDataException("Ungültige USB-Antwort");
            var data = new byte[Read(0) - 16];
            await stream.ReadExactlyAsync(data, token);
            return XDocument.Parse(Encoding.UTF8.GetString(data)).Root?.Element("dict")
                ?? throw new InvalidDataException("USB-Daten fehlen");
        }

        var list = Field(await Request("ListDevices", 1), "DeviceList");
        var devices = list?.Elements("dict").Where(d =>
            Field(Field(d, "Properties"), "ConnectionType")?.Value == "USB").ToArray();
        if (devices == null || devices.Length == 0) throw new IOException("iPhone anschließen und entsperren.");
        if (devices.Length > 1) throw new IOException("Bitte nur ein iOS-Gerät anschließen.");
        if (!int.TryParse(Field(devices[0], "DeviceID")?.Value, out var id)) throw new InvalidDataException();
        int port = BinaryPrimitives.ReverseEndianness((ushort)Wire.DefaultPort);
        var result = await Request("Connect", 2, $"<key>DeviceID</key><integer>{id}</integer><key>PortNumber</key><integer>{port}</integer>");
        if (Field(result, "Number")?.Value != "0") throw new IOException("ProCam öffnen und dem PC vertrauen.");
    }
}
