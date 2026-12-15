import Flutter
import SwiftyTesseract
import UIKit
import Vision

/// On-device OCR. English uses Apple Vision; Tamil and mixed text use
/// Tesseract. Work runs on one serial background queue.
///
/// Errors carry only a short code: never image content or file paths.
public class DocusmartOcrPlugin: NSObject, FlutterPlugin {
    private let queue = DispatchQueue(label: "docusmart.ocr", qos: .userInitiated)
    private var tesseract: Tesseract?
    private var tesseractKey: String?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "docusmart/ocr", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(DocusmartOcrPlugin(), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "recognize" else {
            result(FlutterMethodNotImplemented)
            return
        }
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String,
              let engine = args["engine"] as? String else {
            result(FlutterError(code: "OCR", message: "Missing arguments", details: nil))
            return
        }
        let language = args["language"] as? String
        let tessdataDir = args["tessdataDir"] as? String

        queue.async {
            let outcome: Swift.Result<String, OcrError>
            switch engine {
            case "latin": outcome = self.recognizeLatin(path: path)
            case "tesseract": outcome = self.recognizeTesseract(path: path, language: language, tessdataDir: tessdataDir)
            default: outcome = .failure(.ocr)
            }
            DispatchQueue.main.async {
                switch outcome {
                case .success(let text): result(text)
                case .failure(let error): result(FlutterError(code: error.rawValue, message: error.rawValue, details: nil))
                }
            }
        }
    }

    private enum OcrError: String, Error {
        case image = "IMAGE"
        case data = "DATA"
        case ocr = "OCR"
    }

    private func recognizeLatin(path: String) -> Swift.Result<String, OcrError> {
        guard let image = UIImage(contentsOfFile: path), let cgImage = image.cgImage else {
            return .failure(.image)
        }
        var lines: [String] = []
        var failed = false
        let request = VNRecognizeTextRequest { request, error in
            if error != nil {
                failed = true
                return
            }
            let observations = request.results as? [VNRecognizedTextObservation] ?? []
            lines = observations.compactMap { $0.topCandidates(1).first?.string }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US"]
        let handler = VNImageRequestHandler(
            cgImage: cgImage,
            orientation: CGImagePropertyOrientation(image.imageOrientation)
        )
        do {
            // perform() is synchronous: the completion has run when it returns.
            try handler.perform([request])
        } catch {
            return .failure(.ocr)
        }
        return failed ? .failure(.ocr) : .success(lines.joined(separator: "\n"))
    }

    private func recognizeTesseract(path: String, language: String?, tessdataDir: String?) -> Swift.Result<String, OcrError> {
        guard let language = language, !language.isEmpty,
              let tessdataDir = tessdataDir, !tessdataDir.isEmpty else {
            return .failure(.data)
        }
        let dataPath = (tessdataDir as NSString).appendingPathComponent("tessdata")
        // SwiftyTesseract stops the app if a language file is missing, so
        // check every file before creating the engine.
        let fm = FileManager.default
        for code in language.split(separator: "+") {
            let file = (dataPath as NSString).appendingPathComponent("\(code).traineddata")
            let size = (try? fm.attributesOfItem(atPath: file)[.size] as? NSNumber)?.intValue ?? 0
            if size == 0 { return .failure(.data) }
        }
        guard let data = fm.contents(atPath: path), UIImage(data: data) != nil else {
            return .failure(.image)
        }
        let key = "\(dataPath)|\(language)"
        if tesseract == nil || tesseractKey != key {
            let languages = language.split(separator: "+").map { RecognitionLanguage.custom(String($0)) }
            tesseract = Tesseract(languages: languages, dataSource: TessdataFolder(path: dataPath), engineMode: .lstmOnly) {
                set(.preserveInterwordSpaces, value: .true)
            }
            tesseractKey = key
        }
        guard let engine = tesseract else { return .failure(.ocr) }
        switch engine.performOCR(on: data) {
        case .success(let text): return .success(text)
        case .failure: return .failure(.ocr)
        }
    }
}

private struct TessdataFolder: LanguageModelDataSource {
    let path: String
    var pathToTrainedData: String { path }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
