import Combine
import SwiftUI

/// 用于绕过 CommandLineTools 缺失 SwiftUIMacros 插件时的局部状态属性包装器
@propertyWrapper
struct LocalState<Value>: DynamicProperty {
    private final class Storage: ObservableObject {
        @Published var value: Value

        init(_ value: Value) {
            self.value = value
        }
    }

    @StateObject private var storage: Storage

    init(wrappedValue: Value) {
        _storage = StateObject(wrappedValue: Storage(wrappedValue))
    }

    var wrappedValue: Value {
        get { storage.value }
        nonmutating set { storage.value = newValue }
    }

    var projectedValue: Binding<Value> {
        Binding(
            get: { storage.value },
            set: { storage.value = $0 }
        )
    }
}
