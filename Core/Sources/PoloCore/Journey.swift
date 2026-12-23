import Foundation

/// Een reis bundelt ritten. De app toont reizen niet meer, maar wat je invulde blijft bewaard en gaat mee in de back-up.
public struct Journey: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// Een id zonder rit blijft staan: komt de rit terug uit een back-up, dan hoort hij er weer bij.
    public var tripIDs: [UUID]
    /// Tankbeurten en uitgaven die buiten de periode vallen maar er toch bij horen.
    public var addedCosts: [UUID]
    /// Tankbeurten en uitgaven die in de periode vallen maar er niet bij horen.
    public var excludedCosts: [UUID]

    public init(id: UUID = UUID(), name: String, tripIDs: [UUID] = [], addedCosts: [UUID] = [], excludedCosts: [UUID] = []) {
        self.id = id
        self.name = name
        self.tripIDs = tripIDs
        self.addedCosts = addedCosts
        self.excludedCosts = excludedCosts
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        tripIDs = try values.decodeIfPresent([UUID].self, forKey: .tripIDs) ?? []
        addedCosts = try values.decodeIfPresent([UUID].self, forKey: .addedCosts) ?? []
        excludedCosts = try values.decodeIfPresent([UUID].self, forKey: .excludedCosts) ?? []
    }

    /// Na samenvoegen of splitsen: hoorde een van de oude ritten erbij, dan `new` ook.
    /// Er gaat nooit een id weg, dus ook een half gelukte wijziging kost de reis geen rit.
    public mutating func include(_ new: UUID, ifContains old: [UUID]) {
        if !tripIDs.contains(new), tripIDs.contains(where: old.contains) { tripIDs.append(new) }
    }
}
