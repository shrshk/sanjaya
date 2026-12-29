import SwiftUI
import VisionKit

struct MacList: View {
    let model: ClientModel
    @State private var isScanning = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.macs) { mac in
                    Button { model.open(mac) } label: {
                        Label(mac.name, systemImage: "desktopcomputer").font(.headline).padding(.vertical, 8)
                    }
                    .swipeActions { Button("Remove", role: .destructive) { model.forget(mac) } }
                }
            }
            .overlay {
                if model.macs.isEmpty {
                    ContentUnavailableView {
                        Label("No Macs yet", systemImage: "desktopcomputer")
                    } description: {
                        Text("On your Mac, open Sanjaya Host in the menu bar and choose Pair a Phone. Then scan the code it shows.")
                    } actions: {
                        Button("Scan the Code") { isScanning = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Sanjaya")
            .toolbar {
                if !model.macs.isEmpty { Button("Add a Mac", systemImage: "qrcode.viewfinder") { isScanning = true } }
            }
        }
        .sheet(isPresented: $isScanning) { ScanView(model: model) }
    }
}

private struct ScanView: View {
    let model: ClientModel
    @State private var isWrong = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isSupported {
                    CodeScanner { text in
                        isWrong = !model.pair(text)
                        if !isWrong { dismiss() }
                    }
                    .ignoresSafeArea()
                    .overlay(alignment: .bottom) {
                        Text(isWrong ? "That is not a Sanjaya code" : "Point the camera at the code on your Mac")
                            .padding().background(.regularMaterial, in: .capsule).padding()
                    }
                } else {
                    ContentUnavailableView("This device cannot scan codes", systemImage: "camera")
                }
            }
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }
}

private struct CodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
        // The first time this also asks for the camera.
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) { scanner.stopScanning() }

    func makeCoordinator() -> Coordinator { Coordinator(onCode) }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void
        init(_ onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in items { if let text = code.payloadStringValue { return onCode(text) } }
        }
    }
}
