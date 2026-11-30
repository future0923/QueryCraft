#if os(macOS)
import CoreImage
import SwiftUI

struct CloudSyncWebsiteCheckout: Identifiable {
    let id = UUID()
    let url: URL
    let plan: CloudSyncPlan
    let displayPrice: String?

    /// Encode the server-verified URL unchanged, with a four-module quiet zone.
    /// No redirect, account identifier or payment token is invented or persisted.
    static func qrCode(for url: URL) -> CGImage? {
        guard CloudSyncAccountVerifier.websiteCheckoutURL(url.absoluteString) != nil,
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(url.absoluteString.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage else { return nil }
        let bounds = code.extent.insetBy(dx: -4, dy: -4)
        let background = CIImage(color: .white).cropped(to: bounds)
        let image = code.composited(over: background).transformed(by: CGAffineTransform(scaleX: 4, y: 4))
        return CIContext().createCGImage(image, from: image.extent)
    }
}

struct CloudSyncWebsiteCheckoutView: View {
    let checkout: CloudSyncWebsiteCheckout
    let billing: CloudSyncBilling
    @State private var qrCode: CGImage?
    @State private var loadingCode = true
    @State private var checking = false
    @State private var checkTask: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    private var copy: CloudSyncCopy { .current }

    var body: some View {
        VStack(spacing: 16) {
            Text(copy.websiteCheckoutTitle).font(.headline)
            HStack {
                Text(copy.planTitle(checkout.plan))
                if let price = checkout.displayPrice { Text(price).fontWeight(.semibold) }
            }
            Text(copy.websitePlanSubtitle(checkout.plan)).font(.caption).foregroundStyle(.secondary)
            ZStack {
                if let qrCode {
                    Image(decorative: qrCode, scale: 1)
                        .interpolation(.none).resizable().scaledToFit()
                        .accessibilityLabel(copy.websiteCheckoutTitle)
                } else if loadingCode {
                    ProgressView().controlSize(.small)
                } else {
                    Text(copy.websiteCheckoutFailed).foregroundStyle(.secondary)
                }
            }
            .frame(width: 256, height: 256)
            ZStack(alignment: .topLeading) {
                Text(copy.websiteCheckoutScan).hidden().accessibilityHidden(true)
                Text(billing.message ?? copy.websiteCheckoutScan)
            }
            .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(copy.websiteCheckoutClose) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                ProgressView().controlSize(.small).opacity(checking ? 1 : 0)
                    .accessibilityHidden(!checking)
                Button(copy.checkAccess) {
                    checking = true
                    checkTask = Task { @MainActor in
                        defer { checking = false }
                        await billing.resumeAfterWebsiteCheckout()
                        if !Task.isCancelled, billing.accessSummary.isPaid { dismiss() }
                    }
                }
                .disabled(checking || billing.isWorking)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
        .background(Color(nsColor: .queryCraftWindowCanvas))
        .task {
            qrCode = CloudSyncWebsiteCheckout.qrCode(for: checkout.url)
            loadingCode = false
        }
        .onDisappear { checkTask?.cancel() }
    }
}
#endif
