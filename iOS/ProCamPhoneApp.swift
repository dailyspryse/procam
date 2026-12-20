import SwiftUI
import AVFoundation

@main
struct ProCamPhoneApp: App {
    @Environment(\.scenePhase) private var phase
    @StateObject private var controller = PhoneController()

    var body: some Scene {
        WindowGroup {
            StatusView()
                .environmentObject(controller)
                .onAppear { controller.start() }
                .onChange(of: phase) { _, value in
                    if value == .active { controller.start() }
                    if value == .background { controller.suspend() }
                }
                .preferredColorScheme(.dark)
                .persistentSystemOverlays(.hidden)
                .statusBarHidden()
        }
    }
}

private final class CameraSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let orientation = window?.windowScene?.interfaceOrientation,
              let connection = preview.connection else { return }
        let angle: CGFloat = switch orientation {
        case .landscapeLeft: 180
        case .landscapeRight: 0
        case .portraitUpsideDown: 270
        default: 90
        }
        if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> CameraSurface {
        let v = CameraSurface()
        v.preview.videoGravity = .resizeAspectFill
        v.preview.session = session
        return v
    }
    func updateUIView(_ view: CameraSurface, context: Context) { view.setNeedsLayout() }
}

struct StatusView: View {
    @EnvironmentObject var c: PhoneController
    @State private var dimmed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            GeometryReader { geo in
            ScrollView {
            VStack(spacing: 18) {
                Spacer()
                #if os(iOS)
                if c.cameraAllowed {
                    CameraPreview(session: c.session)
                        .frame(maxWidth: 540).aspectRatio(16/9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .overlay(alignment: .topLeading) {
                            Label(c.clientName == nil ? "Vorschau" : "Live", systemImage: "circle.fill")
                                .font(.caption.bold()).foregroundStyle(c.clientName == nil ? .white : .red)
                                .padding(9).background(.black.opacity(0.75), in: Capsule()).padding(12)
                        }.padding(.horizontal, 18)
                }
                #endif
                VStack(spacing: 8) {
                    Text(!c.cameraAllowed ? "Kamera gesperrt" : (c.clientName != nil ? "LIVE" : "Bereit"))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text(c.clientName.map { "Verbunden mit \($0)" }
                         ?? "Öffne ProCam Studio auf Windows oder Mac. Nutze dasselbe WLAN oder wähle USB in Studio.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }

                if c.cameraAllowed, c.clientName == nil, let ip = LocalAddress.wifiIPv4() {
                    // For Windows PCs on networks where automatic discovery
                    // is blocked: type this into "Direkt per IP".
                    Text("IP-Adresse: \(ip)")
                        .font(.callout.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.white.opacity(0.08), in: Capsule())
                }

                if c.clientName != nil {
                    HStack(spacing: 12) {
                        stat("Format", c.formatLabel)
                        stat("Bildrate", String(format: "%.0f fps", c.fps))
                        stat("Daten", String(format: "%.1f Mbit/s", c.bitrateMbps))
                    }
                    .padding(.top, 8)
                }

                if c.thermal.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
                    Label("iPhone wird heiß – Auflösung oder Bildrate senken",
                          systemImage: "thermometer.high")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                if !c.cameraAllowed {
                    Text("Kamerazugriff fehlt. Einstellungen → ProCam → Kamera erlauben.")
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                if let e = c.error {
                    Text(e).font(.footnote).foregroundStyle(.orange)
                }
                #if os(iOS)
                if c.clientName != nil {
                    Button("Übertragung beenden", role: .destructive) { c.disconnect() }
                        .buttonStyle(.bordered)
                } else {
                    Link("Studio laden und einrichten", destination: URL(string:"https://github.com/dailyspryse/procam#verbinden")!)
                }
                Link("Datenschutz", destination: URL(string:"https://github.com/dailyspryse/procam/blob/master/PRIVACY.md")!)
                    .font(.footnote)
                #endif
                Spacer()
                Button {
                    dimmed = true
                } label: {
                    Label("Bildschirm abdunkeln", systemImage: "moon.fill")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 20).padding(.vertical, 12)
                        .background(.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity, minHeight: geo.size.height)
            .foregroundStyle(.white)
            }
            }
            if dimmed {
                // Pure black costs nothing on OLED; tap anywhere to come back.
                Color.black.ignoresSafeArea()
                    .onTapGesture { dimmed = false }
            }
        }
        .onChange(of: c.clientName) { _, _ in dimmed = false }
        .onChange(of: c.request?.id) { _, _ in dimmed = false }
        .alert(item: $c.request) { request in
            Alert(title: Text("Kamera freigeben?"),
                  message: Text("„\(request.name)“ möchte das Livebild empfangen und die Kamera steuern. Erlaube nur eigene Verbindungen. WLAN ist unverschlüsselt. Nutze ein vertrauenswürdiges Netz oder USB."),
                  primaryButton: .default(Text("Freigeben")) { c.answer(request, allow: true) },
                  secondaryButton: .cancel(Text("Ablehnen")) { c.answer(request, allow: false) })
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.footnote.monospacedDigit().weight(.medium))
        }
    }
}

enum LocalAddress {
    /// IPv4 address of the Wi-Fi interface (en0), if any.
    static func wifiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  String(cString: ifa.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        return nil
    }
}
