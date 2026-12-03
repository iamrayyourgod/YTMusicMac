import SwiftUI

/// Resolves to SwiftUI's `@propertyWrapper struct State<Value>` directly,
/// avoiding CommandLineTools SDK macro resolution issues when full Xcode is absent.
typealias LocalState<Value> = SwiftUI.State<Value>
