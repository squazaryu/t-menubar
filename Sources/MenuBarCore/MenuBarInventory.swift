public struct MenuBarOwner: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let isAllowed: Bool
    public let isManaged: Bool
    public let referencesDifferentCopy: Bool

    public init(id: String, name: String, isAllowed: Bool,
                isManaged: Bool = false, referencesDifferentCopy: Bool = false) {
        self.id = id
        self.name = name
        self.isAllowed = isAllowed
        self.isManaged = isManaged
        self.referencesDifferentCopy = referencesDifferentCopy
    }
}
