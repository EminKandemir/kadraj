import KadrajUI
import SwiftUI

@main
struct KadrajApp: App {
    var body: some Scene {
        WindowGroup {
            CameraScreen()
                .preferredColorScheme(.dark)
        }
    }
}
