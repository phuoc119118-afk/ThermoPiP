import Foundation

/// Optional AI thermal advisor powered by the Gemini Interactions API (v1, gemini-4-hydrogen).
/// Stores nothing server-side (store: false) and uses the user's own API key from Settings.
@MainActor
final class GeminiThermalAdvisor: ObservableObject {
    @Published var isLoading = false
    @Published var adviceText: String?
    @Published var errorMessage: String?

    private let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1/interactions")!
    private let model = "gemini-4-hydrogen"

    func analyze(summary: String, apiKey: String) async {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            errorMessage = "Vui lòng nhập Gemini API Key trong tab Cài đặt."
            return
        }

        isLoading = true
        errorMessage = nil
        adviceText = nil
        defer { isLoading = false }

        let payload: [String: Any] = [
            "model": model,
            "store": false,
            "system_instruction": "Bạn là chuyên gia phần cứng iPhone. Hãy phân tích ngắn gọn (tối đa 4 gạch đầu dòng tiếng Việt) tình trạng nhiệt độ thiết bị và đưa ra lời khuyên hạ nhiệt thiết thực ngay lúc này.",
            "input": "Thông số thời gian thực của iPhone:\n\(summary)"
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                errorMessage = "Phản hồi mạng không hợp lệ."
                return
            }

            guard (200...299).contains(http.statusCode) else {
                let rawBody = String(data: data, encoding: .utf8) ?? ""
                errorMessage = "HTTP \(http.statusCode): \(rawBody.prefix(180))"
                return
            }

            if let text = Self.extractOutputText(from: data), !text.isEmpty {
                adviceText = text
            } else {
                errorMessage = "Không đọc được nội dung phản hồi từ Gemini."
            }
        } catch {
            errorMessage = "Lỗi kết nối: \(error.localizedDescription)"
        }
    }

    /// Parses the Interactions API `steps` schema (model_output -> content -> text).
    static func extractOutputText(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let steps = json["steps"] as? [[String: Any]] else {
            return nil
        }

        var collected: [String] = []
        for step in steps {
            guard (step["type"] as? String) == "model_output",
                  let contents = step["content"] as? [[String: Any]] else {
                continue
            }
            for item in contents {
                if (item["type"] as? String) == "text",
                   let text = item["text"] as? String {
                    collected.append(text)
                }
            }
        }
        return collected.isEmpty ? nil : collected.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
