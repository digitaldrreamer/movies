import Foundation

enum AppResources {
    static let bundle: Bundle = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("Nocturne_Nocturne.bundle"), let bundle = Bundle(url: url) { return bundle }
        return Bundle.module
    }()
}
