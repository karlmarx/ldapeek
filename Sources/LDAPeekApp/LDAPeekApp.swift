#if os(macOS)
import SwiftUI
import LDAPCore

@main
struct LDAPeekApp: App {
    var body: some Scene {
        WindowGroup(LDAPCoreInfo.appName) {
            RootView()
                .frame(minWidth: 640, minHeight: 420)
        }
    }
}

struct RootView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text(LDAPCoreInfo.appName)
                .font(.largeTitle)
                .fontWeight(.semibold)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#else
import Foundation
import LDAPCore

@main
struct LDAPeekLinuxMain {
    static func main() {
        print("\(LDAPCoreInfo.appName) \(LDAPCoreInfo.version) (SwiftUI app requires macOS 14+)")
    }
}
#endif
