import Foundation

struct PhotoRow: Identifiable {
    let url: URL
    let relativePath: String
    var status: String = "Ready"
    var id: URL { url }
}
