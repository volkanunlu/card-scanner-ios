import CardScanner
import PhotosUI
import SwiftUI

@main
struct SampleApp: App {
    var body: some Scene {
        WindowGroup { HomeScreen() }
    }
}

struct HomeScreen: View {
    @State private var number = ""
    @State private var message: String?
    @State private var isScanning = false
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false

    private var card: CardNumber? { CardNumber(number) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("number").font(.headline)
            TextField("number", text: $number)
                .keyboardType(.numberPad)
                .font(.title2.monospacedDigit())
                .textFieldStyle(.roundedBorder)
            Group {
                if let message {
                    Text(message).foregroundStyle(.red)
                } else if number.isEmpty {
                    Text("empty")
                } else if let card {
                    Text("read \(card.network.rawValue)")
                } else {
                    Text("invalid").foregroundStyle(.red)
                }
            }
            .font(.footnote)
            Button {
                (number, message, isScanning) = ("", nil, true)
            } label: {
                Text("scan").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isReading)
            PhotosPicker(selection: $photo, matching: .images) {
                Group { if isReading { ProgressView() } else { Text("photo") } }.frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isReading)
        }
        .controlSize(.large)
        .padding(24)
        .onChange(of: photo) { item in
            guard let item else { return }
            photo = nil
            Task { await read(item) }
        }
        .fullScreenCover(isPresented: $isScanning) {
            ScanScreen { result in
                switch result {
                case .success(let card):
                    number = card.formatted
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                case .failure(let error):
                    message = error.localizedDescription
                }
                isScanning = false
            }
        }
    }

    private func read(_ item: PhotosPickerItem) async {
        isReading = true
        defer { isReading = false }
        let data = try? await item.loadTransferable(type: Data.self)
        let card = await Task.detached { () -> CardNumber? in
            guard let image = data.flatMap(UIImage.init(data:))?.cgImage else { return nil }
            return try? CardImageReader().read(image)
        }.value
        number = card?.formatted ?? ""
        message = card == nil ? String(localized: "not_found") : nil
    }
}

struct ScanScreen: View {
    let onResult: (Result<CardNumber, Error>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var isTorchOn = false
    @State private var isNumberVisible = false

    var body: some View {
        CardScanner(isTorchOn: isTorchOn, onFrame: { frame in
            isNumberVisible = frame.candidates > 0 || frame.hasRaisedDigits
            // Never contains digits.
            print("CardScanner:", frame)
        }, onError: { onResult(.failure($0)) }, onCardScanned: { onResult(.success($0)) })
        .overlay(alignment: .top) {
            Text(isNumberVisible ? "seen" : "hint").font(.headline).foregroundStyle(.white).padding(.top, 48)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 16) {
                Button("cancel") { dismiss() }
                Button("light") { isTorchOn.toggle() }
            }
            .buttonStyle(.borderedProminent)
            .padding(24)
        }
    }
}
