using ProCam;
await UsbTest.Run();
if (args.Length == 1 && args[0] == "--usb-only") return 0;
VideoDecoder.Initialize("/opt/homebrew/opt/ffmpeg/lib");
return SelfTest.Run(new[] { "--selftest", args.Length > 0 ? args[0] : "../testdata" });
