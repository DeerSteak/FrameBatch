import Foundation

struct BigResult: Sendable {
    let jpeg: Data
    let width: Int
    let height: Int
    let originalWidth: Int
    let originalHeight: Int
    let topTrim: Int
    let bottomTrim: Int
}
