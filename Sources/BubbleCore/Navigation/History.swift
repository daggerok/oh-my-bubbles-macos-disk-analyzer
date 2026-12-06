/// Back and forward like a browser: a visit after going back drops the forward part
public struct History<Place: Equatable & Sendable>: Sendable, Equatable {
    public private(set) var places: [Place]
    public private(set) var index: Int

    public init(_ start: Place) {
        places = [start]
        index = 0
    }

    public var current: Place { places[index] }
    public var canGoBack: Bool { index > 0 }
    public var canGoForward: Bool { index < places.count - 1 }

    public mutating func visit(_ place: Place) {
        guard place != current else { return }
        places.removeSubrange((index + 1)...)
        places.append(place)
        index += 1
    }

    @discardableResult
    public mutating func back() -> Bool {
        guard canGoBack else { return false }
        index -= 1
        return true
    }

    @discardableResult
    public mutating func forward() -> Bool {
        guard canGoForward else { return false }
        index += 1
        return true
    }

    /// Leaving a folder upward (a click on the empty space, Cmd-Up) is a step back too: forward then returns into
    /// the folder that was left. When `parent` is the place before this one that is a plain step back. When it is
    /// not (the folder was reached by a jump: a search hit, a click on the path), the parent is put in before the
    /// current place, so forward still leads back into it and everything further forward is kept
    public mutating func up(to parent: Place) {
        guard parent != current else { return }
        if canGoBack, places[index - 1] == parent {
            index -= 1
        } else {
            places.insert(parent, at: index)
        }
    }

    /// The place on screen changed without a visit (its folder is gone and the nearest parent took over)
    public mutating func replaceCurrent(_ place: Place) {
        places[index] = place
    }
}
