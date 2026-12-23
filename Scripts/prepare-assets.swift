import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let destination = root.appendingPathComponent("Sources/Nocturne/Resources")
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for name in ["reference-profiles.webp", "reference-catalog.webp"] {
    let source = root.appendingPathComponent("movie-console-assets").appendingPathComponent(name)
    let target = destination.appendingPathComponent(name)
    if !FileManager.default.fileExists(atPath: target.path) { try FileManager.default.copyItem(at: source, to: target) }
}
print("Prepared the two reference artwork resources.")
