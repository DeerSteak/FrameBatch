import Foundation

enum PipelineError: LocalizedError {
    case unreadable, canvas, crop, encoding, verification, blankName, outsideSource, outsideDestination, invalidSettings
    var errorDescription: String? {
        switch self {
        case .unreadable: "Unable to read the PNG."
        case .canvas: "Unable to allocate the image canvas."
        case .crop: "Unable to crop the image."
        case .encoding: "Unable to encode JPEG."
        case .verification: "Unable to verify the encoded JPEG."
        case .blankName: "The filename has no usable letters or digits."
        case .outsideSource: "The source file is outside the selected source folder."
        case .outsideDestination: "A destination subfolder resolves outside the selected destination."
        case .invalidSettings: "Enter valid output widths, aspect ratio, opacity threshold, background color, and distinct filename-safe prefixes."
        }
    }
}
