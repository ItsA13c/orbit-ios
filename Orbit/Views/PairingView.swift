import SwiftUI
import AVFoundation
import UIKit

struct PairingView: View {
    enum AuthMethod: String, CaseIterable, Identifiable {
        case pair = "Pair Code"
        case login = "Sign In"
        var id: String { rawValue }
    }

    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore

    @State private var hubURL = ""
    @State private var authMethod: AuthMethod = .pair
    @State private var pairCode = ""
    @State private var username = ""
    @State private var password = ""

    @State private var isProbing = false
    @State private var probeStatus: String?
    @State private var probeOK = false
    @State private var isSubmitting = false
    @State private var errorMsg: String?
    @State private var showQRScanner = false

    var body: some View {
        ZStack {
            OrbitColors.bg(scheme).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    VStack(spacing: 12) {
                        OrbitMarkView(
                            color: scheme == .dark ? .white : OrbitColors.primaryText(scheme),
                            size: 88
                        )
                        Text("Connect to Orbit Hub")
                            .font(.system(size: 26, weight: .bold))
                            .tracking(-0.5)
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                        Text("Sync chats, models, and MCP servers across all your devices.")
                            .font(.system(size: 14))
                            .foregroundStyle(OrbitColors.secondaryText(scheme))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }
                    .padding(.top, 36)

                    if let banner = store.errorBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(OrbitColors.red)
                            Text(banner)
                                .font(.system(size: 12.5))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                            Spacer()
                            Button {
                                store.errorBanner = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .orbitCard(cornerRadius: 14)
                    }

                    // Hub URL Card
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Hub URL")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(OrbitColors.secondaryText(scheme))
                            .padding(.horizontal, 2)

                        HStack(spacing: 8) {
                            TextField("https://hub.example.com", text: $hubURL)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)
                                .font(.system(size: 15))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .onChange(of: hubURL) { _, _ in
                                    probeStatus = nil
                                    probeOK = false
                                }

                            Button {
                                Task { await probeHub() }
                            } label: {
                                if isProbing {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Check")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(OrbitColors.primaryText(scheme))
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(
                                Capsule().fill(scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.06))
                            )
                            .buttonStyle(.plain)
                            .disabled(isProbing || hubURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .orbitCard(cornerRadius: 14)

                        if let status = probeStatus {
                            HStack(spacing: 6) {
                                Image(systemName: probeOK ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(probeOK ? OrbitColors.green : OrbitColors.red)
                                Text(status)
                                    .font(.system(size: 12))
                                    .foregroundStyle(probeOK ? OrbitColors.green : OrbitColors.red)
                            }
                            .padding(.horizontal, 4)
                        }
                    }

                    // Auth Method Switcher
                    Picker("Sign-in method", selection: $authMethod) {
                        ForEach(AuthMethod.allCases) { method in
                            Text(method.rawValue).tag(method)
                        }
                    }
                    .pickerStyle(.segmented)

                    // Method Form
                    if authMethod == .pair {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("6-digit pairing code")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                                .padding(.horizontal, 2)

                            TextField("123456", text: $pairCode)
                                .keyboardType(.numberPad)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .padding(.vertical, 12)
                                .orbitCard(cornerRadius: 14)

                            Button {
                                showQRScanner = true
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "qrcode.viewfinder")
                                        .font(.system(size: 16, weight: .medium))
                                    Text("Scan pairing QR code")
                                        .font(.system(size: 14.5, weight: .semibold))
                                }
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .orbitCard(cornerRadius: 999)
                            }
                            .buttonStyle(.plain)

                            Text("Generate a pairing code or QR code from your Hub Web UI under Devices.")
                                .font(.system(size: 12))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Username")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                                TextField("admin", text: $username)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .font(.system(size: 15))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                    .padding(12)
                                    .orbitCard(cornerRadius: 14)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("Password")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                                SecureField("Enter password", text: $password)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .font(.system(size: 15))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                    .padding(12)
                                    .orbitCard(cornerRadius: 14)
                            }
                        }
                    }

                    if let errorMsg {
                        Text(errorMsg)
                            .font(.system(size: 12.5))
                            .foregroundStyle(OrbitColors.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .tint(scheme == .dark ? .black : .white)
                            }
                            Text(submitLabel)
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(
                            Capsule().fill(
                                canSubmit
                                    ? (scheme == .dark ? Color(red: 0.96, green: 0.96, blue: 0.95) : Color(red: 0.07, green: 0.07, blue: 0.08))
                                    : OrbitColors.tertiaryText(scheme).opacity(0.45)
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit || isSubmitting)
                    .padding(.top, 4)

                    if store.hasLegacyState {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.up.doc")
                                .font(.system(size: 13))
                                .foregroundStyle(OrbitColors.accent)
                            Text("\(store.legacyChatCount) local v0.1.x \(store.legacyChatCount == 1 ? "chat" : "chats") detected — you can import them after connecting.")
                                .font(.system(size: 12))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                        }
                        .padding(12)
                        .orbitCard(cornerRadius: 14)
                    }

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(isPresented: $showQRScanner) {
            QRCodeScannerSheet { scannedValue in
                showQRScanner = false
                handleScannedQR(scannedValue)
            }
        }
        .onAppear {
            consumePendingPairLinkIfNeeded()
        }
        .onChange(of: store.pendingPairLink) { _, _ in
            consumePendingPairLinkIfNeeded()
        }
    }

    private var submitLabel: String {
        if isSubmitting {
            return authMethod == .pair ? "Pairing…" : "Signing in…"
        }
        return authMethod == .pair ? "Pair & Connect" : "Sign In"
    }

    private var canSubmit: Bool {
        let hasURL = !hubURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasURL else { return false }
        if authMethod == .pair {
            return pairCode.trimmingCharacters(in: .whitespacesAndNewlines).count >= 4
        } else {
            return !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
        }
    }

    private func probeHub() async {
        isProbing = true
        errorMsg = nil
        probeStatus = nil
        probeOK = false
        defer { isProbing = false }
        do {
            let health = try await store.probeHub(url: hubURL)
            if health.ok {
                let ver = health.version.map { " v\($0)" } ?? ""
                probeStatus = "Orbit Hub reachable\(ver)"
                probeOK = true
            } else {
                probeStatus = "Hub responded, but reported not ready."
                probeOK = false
            }
        } catch {
            probeStatus = error.localizedDescription
            probeOK = false
        }
    }

    private func submit() async {
        isSubmitting = true
        errorMsg = nil
        defer { isSubmitting = false }
        do {
            if authMethod == .pair {
                try await store.pairWithCode(baseURL: hubURL, code: pairCode)
            } else {
                try await store.loginWithPassword(baseURL: hubURL, username: username, password: password)
            }
        } catch {
            errorMsg = error.localizedDescription
        }
    }

    private func consumePendingPairLinkIfNeeded() {
        guard let link = store.pendingPairLink else { return }
        store.pendingPairLink = nil
        hubURL = link.baseURL
        pairCode = link.code
        authMethod = .pair
        Task {
            await submit()
        }
    }

    private func handleScannedQR(_ value: String) {
        if let url = URL(string: value), let parsed = HubClient.parsePairURL(url) {
            hubURL = parsed.baseURL
            pairCode = parsed.code
            authMethod = .pair
            Task {
                await submit()
            }
        } else {
            errorMsg = "Unrecognized QR code. Scan the pairing QR shown in your Orbit Hub."
        }
    }
}

// MARK: - AVFoundation QR Code Scanner

private struct QRCodeScannerSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    let onScan: (String) -> Void

    @State private var permissionState: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var hasCamera = AVCaptureDevice.default(for: .video) != nil

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if !hasCamera {
                    unavailableView(
                        icon: "camera.metering.unknown",
                        title: "Camera unavailable",
                        detail: "This device does not have a camera available. Enter the Hub URL and 6-digit code manually."
                    )
                } else if permissionState == .authorized {
                    QRScannerRepresentable(onScan: onScan)
                        .ignoresSafeArea()
                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.85), lineWidth: 2.5)
                            .frame(width: 240, height: 240)
                        Spacer()
                        Text("Point at your Hub pairing QR code")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Color.black.opacity(0.6)))
                            .padding(.bottom, 34)
                    }
                    .allowsHitTesting(false)
                } else if permissionState == .notDetermined {
                    ProgressView().tint(.white)
                } else {
                    VStack(spacing: 16) {
                        unavailableView(
                            icon: "camera.fill",
                            title: "Camera permission denied",
                            detail: "Allow camera access in Settings to scan pairing QR codes, or enter the code manually."
                        )
                        Button {
                            if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(settingsURL)
                            }
                        } label: {
                            Text("Open Settings")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 22)
                                .frame(height: 42)
                                .background(Capsule().fill(Color.white))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Scan QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
            .onAppear {
                if hasCamera && permissionState == .notDetermined {
                    AVCaptureDevice.requestAccess(for: .video) { granted in
                        DispatchQueue.main.async {
                            permissionState = granted ? .authorized : .denied
                        }
                    }
                }
            }
        }
    }

    private func unavailableView(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 36))
                .foregroundStyle(Color.white.opacity(0.65))
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 13.5))
                .foregroundStyle(Color.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }
}

private struct QRScannerRepresentable: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onScan = onScan
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {}
}

private final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScan: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "cc.itsa13c.orbit.qr")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didEmit = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        previewLayer = preview
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        didEmit = false
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didEmit,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue,
              !value.isEmpty else {
            return
        }
        didEmit = true
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }
        onScan?(value)
    }
}
