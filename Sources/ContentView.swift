import SwiftUI
import WebKit
import UIKit

class WebViewModel: ObservableObject {
    weak var webView: WKWebView?
    @Published var aiAnswer: String?
    @Published var isLoadingAI = false

    func load(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        webView?.load(URLRequest(url: url))
    }

    func analyzeScreen(apiKey: String) {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            self.aiAnswer = "Спочатку введіть Gemini API ключ (іконка шестерні)."
            return
        }
        guard let webView = webView else { return }

        isLoadingAI = true
        aiAnswer = nil

        webView.takeSnapshot(with: nil) { [weak self] image, error in
            guard let self = self else { return }
            guard let image = image,
                  let imageData = image.jpegData(compressionQuality: 0.7) else {
                DispatchQueue.main.async {
                    self.isLoadingAI = false
                    self.aiAnswer = "Не вдалося зробити знімок екрана."
                }
                return
            }

            let base64Image = imageData.base64EncodedString()
            self.sendToGemini(base64Image: base64Image, apiKey: trimmedKey)
        }
    }

    private func sendToGemini(base64Image: String, apiKey: String) {
        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=\(apiKey)"
        guard let url = URL(string: urlString) else {
            DispatchQueue.main.async {
                self.isLoadingAI = false
                self.aiAnswer = "Некоректний URL API."
            }
            return
        }

        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        [
                            "text": "На скріншоті тест або завдання. Дай тільки правильну відповідь максимально коротко, без зайвих пояснень."
                        ],
                        [
                            "inline_data": [
                                "mime_type": "image/jpeg",
                                "data": base64Image
                            ]
                        ]
                    ]
                ]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isLoadingAI = false

                if let error = error {
                    self.aiAnswer = "Помилка мережі: \(error.localizedDescription)"
                    return
                }

                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    self.aiAnswer = "Помилка обробки відповіді API."
                    return
                }

                if let apiError = json["error"] as? [String: Any],
                   let message = apiError["message"] as? String {
                    self.aiAnswer = "Помилка API: \(message)"
                    return
                }

                if let candidates = json["candidates"] as? [[String: Any]],
                   let content = candidates.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]],
                   let text = parts.first?["text"] as? String {
                    self.aiAnswer = text.trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    self.aiAnswer = "Не вдалося отримати відповідь від ШІ."
                }
            }
        }.resume()
    }
}

struct ContentView: View {
    @StateObject private var viewModel = WebViewModel()
    @AppStorage("gemini_api_key") private var apiKey = ""
    @State private var showSettings = false

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button("На Урок") {
                        viewModel.load(urlString: "https://naurok.com.ua/test")
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Всеосвіта") {
                        viewModel.load(urlString: "https://vseosvita.ua/test")
                    }
                    .buttonStyle(.borderedProminent)

                    Spacer()

                    Button(action: {
                        viewModel.analyzeScreen(apiKey: apiKey)
                    }) {
                        if viewModel.isLoadingAI {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else {
                            Text("ШІ")
                                .bold()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                    .disabled(viewModel.isLoadingAI)

                    Button(action: {
                        showSettings = true
                    }) {
                        Image(systemName: "gearshape.fill")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(8)

                BypassWebView(viewModel: viewModel, initialURL: URL(string: "https://naurok.com.ua/test")!)
                    .edgesIgnoringSafeArea(.bottom)
            }

            if let answer = viewModel.aiAnswer {
                HStack(alignment: .top, spacing: 10) {
                    ScrollView {
                        Text(answer)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)

                    Button(action: {
                        viewModel.aiAnswer = nil
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.white.opacity(0.8))
                            .font(.title3)
                    }
                }
                .padding(12)
                .background(Color.black.opacity(0.85))
                .cornerRadius(12)
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationView {
                Form {
                    Section(header: Text("Gemini API Key"), footer: Text("Отримати безкоштовний ключ можна в Google AI Studio (aistudio.google.com).")) {
                        SecureField("Вставте API ключ", text: $apiKey)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                }
                .navigationTitle("Налаштування")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") {
                            showSettings = false
                        }
                    }
                }
            }
        }
    }
}

struct BypassWebView: UIViewRepresentable {
    @ObservedObject var viewModel: WebViewModel
    let initialURL: URL

    private let bypassScript = """
    (function() {
        Object.defineProperty(document, 'hidden', { get: () => false, configurable: true });
        Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true });
        Object.defineProperty(document, 'webkitHidden', { get: () => false, configurable: true });
        Object.defineProperty(document, 'webkitVisibilityState', { get: () => 'visible', configurable: true });

        Object.defineProperty(document, 'fullscreenElement', { get: () => document.documentElement, configurable: true });
        Object.defineProperty(document, 'webkitFullscreenElement', { get: () => document.documentElement, configurable: true });

        const fakeFullscreen = () => Promise.resolve();
        Element.prototype.requestFullscreen = fakeFullscreen;
        Element.prototype.webkitRequestFullscreen = fakeFullscreen;

        const blockedEvents = [
            'visibilitychange',
            'webkitvisibilitychange',
            'blur',
            'pagehide',
            'fullscreenchange',
            'webkitfullscreenchange'
        ];
        const origAddEventListener = EventTarget.prototype.addEventListener;
        EventTarget.prototype.addEventListener = function(type, listener, options) {
            if (blockedEvents.includes(type)) {
                return;
            }
            return origAddEventListener.call(this, type, listener, options);
        };

        window.onblur = null;
        document.onvisibilitychange = null;
    })();
    """

    func makeUIView(context: Context) -> WKWebView {
        let userContentController = WKUserContentController()
        let script = WKUserScript(
            source: bypassScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        userContentController.addUserScript(script)

        let config = WKWebViewConfiguration()
        config.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: config)
        viewModel.webView = webView
        webView.load(URLRequest(url: initialURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        viewModel.webView = uiView
    }
}
