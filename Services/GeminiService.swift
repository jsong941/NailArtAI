import UIKit
import Foundation

struct GeminiService {

    private let baseURL = "\(Secrets.proxyBaseURL)/v1"

    // MARK: - Step 1: Extract dominant colors from image
    func extractColors(_ image: UIImage) async throws -> [NailColor] {
        let resized = image.resizedForAPI(maxDimension: 512)
        guard let imageData = resized.jpegData(compressionQuality: 0.7) else {
            throw GeminiError.imageEncodingFailed
        }
        let base64Image = imageData.base64EncodedString()

        let prompt = """
        You are a color expert. Analyze this image and extract the 4 most dominant colors.

        Return ONLY valid JSON (no markdown, no code blocks) in exactly this format:
        {
          "colors": [
            {"name": "Color Name", "hex": "RRGGBB"},
            {"name": "Color Name", "hex": "RRGGBB"},
            {"name": "Color Name", "hex": "RRGGBB"},
            {"name": "Color Name", "hex": "RRGGBB"}
          ]
        }

        Rules:
        - Return exactly 4 colors sorted by dominance (most dominant first)
        - Give each an elegant, descriptive name (e.g. "Rose Blush", "Forest Sage")
        - Hex codes must NOT include the # symbol
        - Return ONLY the JSON object, nothing else
        """

        let requestBody: [String: Any] = [
            "contents": [[
                "parts": [
                    ["inline_data": ["mime_type": "image/jpeg", "data": base64Image]],
                    ["text": prompt]
                ]
            ]]
        ]

        let data = try await makeRequest(body: requestBody)
        let text = try extractText(from: data)
        let json = try parseJSON(text)

        let colorsArray = json["colors"] as? [[String: String]] ?? []
        let colors = colorsArray.compactMap { dict -> NailColor? in
            guard let name = dict["name"], let hex = dict["hex"] else { return nil }
            return NailColor(name: name, hex: hex)
        }
        guard !colors.isEmpty else { throw GeminiError.parseError }
        return colors
    }

    // MARK: - Step 2: Generate designs based on selected colors (no image needed)
    func generateDesigns(for colors: [NailColor]) async throws -> [DesignSuggestion] {
        let colorList = colors.enumerated().map { i, c in
            "Color \(i + 1): \(c.name) (#\(c.hex))"
        }.joined(separator: "\n")

        let prompt = """
        You are a professional nail art designer. Create 4 nail art design suggestions using these colors:
        \(colorList)

        Return ONLY valid JSON (no markdown, no code blocks) in exactly this format:
        {
          "suggestions": [
            {"emoji": "🎨", "title": "Design Name", "description": "Vivid description of the nail art.", "pattern": "ombre"},
            {"emoji": "✨", "title": "Design Name", "description": "Vivid description of the nail art.", "pattern": "french"},
            {"emoji": "🌸", "title": "Design Name", "description": "Vivid description of the nail art.", "pattern": "solid"},
            {"emoji": "💎", "title": "Design Name", "description": "Vivid description of the nail art.", "pattern": "glitter"}
          ]
        }

        Rules:
        - Suggest exactly 4 designs
        - Each design should use 1 or 2 of the provided colors — not all mixed together
        - Descriptions must be specific to the actual colors given
        - pattern must be one of: solid, ombre, french, glitter, abstract
        - Return ONLY the JSON object, nothing else
        """

        let requestBody: [String: Any] = [
            "contents": [[
                "parts": [["text": prompt]]
            ]]
        ]

        let data = try await makeRequest(body: requestBody)
        let text = try extractText(from: data)
        let json = try parseJSON(text)

        let suggestionsArray = json["suggestions"] as? [[String: String]] ?? []
        let suggestions = suggestionsArray.compactMap { dict -> DesignSuggestion? in
            guard let emoji = dict["emoji"],
                  let title = dict["title"],
                  let description = dict["description"] else { return nil }
            let pattern = NailPattern(rawValue: dict["pattern"] ?? "") ?? .solid
            return DesignSuggestion(emoji: emoji, title: title, description: description, pattern: pattern)
        }
        guard !suggestions.isEmpty else { throw GeminiError.parseError }
        return suggestions
    }

    // MARK: - Step 3: Generate photo-inspired nail art image (two-step)
    func generatePhotoInspiredImage(from image: UIImage, colors: [NailColor], shape: NailShapeType = .rounded, emphasizedColors: [NailColor] = [], addOnNote: String? = nil) async throws -> UIImage {
        // Step A: describe the pattern from the photo
        let resized = image.resizedForAPI(maxDimension: 512)
        guard let imageData = resized.jpegData(compressionQuality: 0.7) else {
            throw GeminiError.imageEncodingFailed
        }
        let base64Image = imageData.base64EncodedString()
        let colorList = colors.map { "\($0.name) (#\($0.hex))" }.joined(separator: ", ")
        let emphasisNote = emphasizedColors.isEmpty ? "" : " Especially emphasize: \(emphasizedColors.map { $0.name }.joined(separator: ", "))."
        let shapeNote = "The nails should have a \(shape.displayName.lowercased()) shape."
        let descriptionPrompt: String
        let fingerRule = "COMPOSITION: One single elegant hand, photographed palm-down from above in a close-up crop, fingers gently relaxed and slightly spread. Exactly five fingertips are visible — one thumb on the side and four fingers — each finger ending in a single manicured nail. The hand is anatomically correct with natural proportions."
        let styleAnchor = "The overall aesthetic should reflect Korean nail salon style: clean precise execution, soft editorial lighting, minimal negative space, glass-like finish, and a refined polished look — as if photographed for a high-end Korean beauty editorial."
        if let addOnNote {
            // When an add-on is selected, make it the PRIMARY focus of the prompt
            descriptionPrompt = """
            Analyze this image briefly and note its color palette and overall mood.
            Then write a single detailed image generation prompt (2–3 sentences) for a close-up photorealistic nail art photo where the PRIMARY design feature is: \(addOnNote)
            The nail art should draw color inspiration from this image using: \(colorList).\(emphasisNote) \(shapeNote) \(fingerRule) \(styleAnchor)
            IMPORTANT: The add-on described above must be the dominant, clearly visible feature of the generated image — do not let the background pattern override it.
            Return only the image generation prompt text, nothing else.
            """
        } else {
            descriptionPrompt = """
            Analyze this image and describe in vivid detail what the pattern, texture, and visual style looks like — for example: plaid with navy and white stripes, floral with pink petals on cream, marble with grey veining, etc.
            Then write a single detailed image generation prompt (2–3 sentences) describing how to create a close-up photorealistic nail art photo inspired by this pattern using these colors: \(colorList).\(emphasisNote) \(shapeNote) \(fingerRule) \(styleAnchor)
            Return only the image generation prompt text, nothing else.
            """
        }

        let descriptionBody: [String: Any] = [
            "contents": [[
                "parts": [
                    ["inline_data": ["mime_type": "image/jpeg", "data": base64Image]],
                    ["text": descriptionPrompt]
                ]
            ]]
        ]

        let descData = try await makeRequest(body: descriptionBody)
        let imageGenPrompt = try extractText(from: descData)
        print("[PhotoInspired] Generated prompt: \(imageGenPrompt)")

        let constrainedPrompt = imageGenPrompt + " The photo shows exactly one hand, palm-down, with five fingertips visible: one thumb and four fingers, each with a single nail. Close-up crop, relaxed natural pose, anatomically correct proportions."

        // Step B: generate, verify anatomy, retry on bad hands
        var lastImage: UIImage?
        for attempt in 1...3 {
            let generated = try await generateImage(prompt: constrainedPrompt)
            lastImage = generated
            if await verifyHandAnatomy(generated) {
                return generated
            }
            print("[PhotoInspired] Anatomy check failed on attempt \(attempt), retrying")
        }
        guard let image = lastImage else { throw GeminiError.parseError }
        return image
    }

    private func generateImage(prompt: String) async throws -> UIImage {
        let imageGenBody: [String: Any] = [
            "contents": [[
                "parts": [["text": prompt]]
            ]],
            "generationConfig": [
                "responseModalities": ["TEXT", "IMAGE"],
                "imageConfig": ["imageSize": "1K"]
            ]
        ]

        let url = URL(string: "\(baseURL)/generate-image")!
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: imageGenBody)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            let body = String(data: data, encoding: .utf8) ?? "no body"
            print("[PhotoInspired] Image gen error \(statusCode): \(body)")
            if statusCode == 503 || statusCode == 429 {
                throw GeminiError.serverBusy
            }
            throw GeminiError.apiError
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            print("[PhotoInspired] Parse error — full response: \(String(data: data, encoding: .utf8) ?? "n/a")")
            throw GeminiError.parseError
        }

        for part in parts where part["thought"] as? Bool != true {
            let inlineData = part["inlineData"] as? [String: Any] ?? part["inline_data"] as? [String: Any]
            if let inlineData,
               let base64String = inlineData["data"] as? String,
               let imgData = Data(base64Encoded: base64String),
               let uiImage = UIImage(data: imgData) {
                return uiImage
            }
        }

        print("[PhotoInspired] No image part found in response: \(String(data: data, encoding: .utf8) ?? "n/a")")
        throw GeminiError.parseError
    }

    // Fails open: if the check itself errors, accept the image rather than burn retries
    private func verifyHandAnatomy(_ image: UIImage) async -> Bool {
        let resized = image.resizedForAPI(maxDimension: 512)
        guard let imageData = resized.jpegData(compressionQuality: 0.7) else { return true }
        let base64Image = imageData.base64EncodedString()

        let prompt = """
        Look at this nail art photo and count carefully.
        Return ONLY valid JSON (no markdown, no code blocks) in exactly this format:
        {"hands": 1, "fingers": 5, "thumbs": 1, "anatomyOk": true}

        - "hands": number of hands visible
        - "fingers": total fingertips visible (including thumbs)
        - "thumbs": number of thumbs visible
        - "anatomyOk": true only if every hand looks anatomically correct (no extra, missing, merged, or deformed fingers)
        """

        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["inline_data": ["mime_type": "image/jpeg", "data": base64Image]],
                    ["text": prompt]
                ]
            ]]
        ]

        guard let data = try? await makeRequest(body: body),
              let text = try? extractText(from: data),
              let json = try? parseJSON(text),
              let hands = json["hands"] as? Int,
              let fingers = json["fingers"] as? Int,
              let thumbs = json["thumbs"] as? Int,
              let anatomyOk = json["anatomyOk"] as? Bool else {
            print("[PhotoInspired] Anatomy check unparseable, accepting image")
            return true
        }

        let ok = hands == 1 && fingers <= 5 && thumbs <= 1 && anatomyOk
        print("[PhotoInspired] Anatomy check — hands: \(hands), fingers: \(fingers), thumbs: \(thumbs), ok: \(anatomyOk) → \(ok ? "pass" : "fail")")
        return ok
    }

    // MARK: - Step 4: Regenerate a single design (for refinement flow)
    func regenerateSingleDesign(for colors: [NailColor]) async throws -> DesignSuggestion {
        let colorList = colors.enumerated().map { i, c in
            "Color \(i + 1): \(c.name) (#\(c.hex))"
        }.joined(separator: "\n")

        let prompt = """
        You are a professional nail art designer. Create 1 creative nail art design using these colors:
        \(colorList)

        Return ONLY valid JSON (no markdown, no code blocks) in exactly this format:
        {
          "suggestions": [
            {"emoji": "🎨", "title": "Design Name", "description": "Vivid description.", "pattern": "ombre"}
          ]
        }

        Rules:
        - Return exactly 1 design
        - Use 1 or 2 of the provided colors
        - Description must be specific to the actual colors given
        - pattern must be one of: solid, ombre, french, glitter, abstract
        - Return ONLY the JSON object, nothing else
        """

        let requestBody: [String: Any] = [
            "contents": [[
                "parts": [["text": prompt]]
            ]]
        ]

        let data = try await makeRequest(body: requestBody)
        let text = try extractText(from: data)
        let json = try parseJSON(text)

        let suggestionsArray = json["suggestions"] as? [[String: String]] ?? []
        guard let dict = suggestionsArray.first,
              let emoji = dict["emoji"],
              let title = dict["title"],
              let description = dict["description"] else {
            throw GeminiError.parseError
        }
        let pattern = NailPattern(rawValue: dict["pattern"] ?? "") ?? .solid
        return DesignSuggestion(emoji: emoji, title: title, description: description, pattern: pattern)
    }

    // MARK: - Shared Helpers
    private func makeRequest(body: [String: Any]) async throws -> Data {
        let url = URL(string: "\(baseURL)/analyze")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else { throw GeminiError.apiError }
        if http.statusCode != 200 {
            let body = String(data: data, encoding: .utf8) ?? "no body"
            print("Gemini API error \(http.statusCode): \(body)")
            if http.statusCode == 429 || http.statusCode == 503 {
                throw GeminiError.serverBusy
            }
            throw GeminiError.apiError
        }
        return data
    }

    private func extractText(from data: Data) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw GeminiError.parseError
        }
        let text = parts.compactMap { part in
            part["thought"] as? Bool == true ? nil : part["text"] as? String
        }.joined()
        guard !text.isEmpty else { throw GeminiError.parseError }
        return text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parseJSON(_ text: String) throws -> [String: Any] {
        guard let jsonData = text.data(using: .utf8),
              let result = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw GeminiError.parseError
        }
        return result
    }
}

// MARK: - Errors
enum GeminiError: LocalizedError {
    case imageEncodingFailed
    case apiError
    case parseError
    case serverBusy

    var errorDescription: String? {
        switch self {
        case .imageEncodingFailed: return "Failed to process the image."
        case .apiError:            return "Nail design is temporarily unavailable. Please try again in a little while."
        case .parseError:          return "Could not read the AI response. Please try again."
        case .serverBusy:          return "All of our nail designers are busy. Please try again."
        }
    }
}
