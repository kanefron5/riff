package final class ListCache<Key: Equatable, Value> {
    package init() {}
    private var snapshot: (Key, Value)?

    package func value(for key: Key, build: () -> Value) -> Value {
        if let snapshot, snapshot.0 == key { return snapshot.1 }
        let value = build()
        snapshot = (key, value)
        return value
    }
}
