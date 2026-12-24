import SwiftUI

/// From the macOS 27 SDK on, `@State` is a macro whose plugin comes only with Xcode.
/// Naming the property wrapper directly keeps the app building with just the command line tools.
typealias ViewState<Value> = SwiftUI.State<Value>
