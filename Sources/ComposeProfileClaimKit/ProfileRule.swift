/// A general statement about compose profiles, kept to what the Docker docs and Docker Compose 2.32.4 agree on.
/// Statements where they disagree (whether plain `down` reaches profiled containers, whether starting a dependency
/// first is enough, which profile names are valid) are left unread.
public enum ProfileRule: String, Sendable, Hashable, CaseIterable {
    /// `--profile x` starts only the services in `x`. Wrong: services without `profiles` start too.
    case flagStartsOnlyProfile
    /// Services without `profiles` always start. Holds.
    case unprofiledAlwaysStart
    /// A service named on the command line still needs its profile enabled. Wrong: compose enables a named service's
    /// own profiles.
    case targetNeedsProfile
    /// Naming a profiled service starts it without `--profile`. Holds.
    case targetEnablesProfile
    /// Compose also enables the profiles of a service's dependencies. Wrong: a dependency in another profile is
    /// refused ("no such service", "depends on undefined service").
    case dependencyProfilesEnabled
    /// Dependencies must share a profile, have none, or have theirs enabled too. Holds.
    case dependencyProfilesNotEnabled
    /// `--profile` takes a comma-separated list. Wrong: one name per flag; commas work only in `COMPOSE_PROFILES`.
    case flagTakesList
    /// One `--profile` per profile. Holds.
    case flagTakesOneName
    /// Networks, volumes, secrets or configs take `profiles`. Wrong: compose refuses the file ("Additional property
    /// profiles is not allowed").
    case resourcesTakeProfiles
    /// Only services take `profiles`. Holds.
    case onlyServicesTakeProfiles

    public var holds: Bool {
        [.unprofiledAlwaysStart, .targetEnablesProfile, .dependencyProfilesNotEnabled, .flagTakesOneName,
         .onlyServicesTakeProfiles].contains(self)
    }

    /// The rule that says the opposite.
    var opposite: ProfileRule {
        switch self {
        case .flagStartsOnlyProfile: .unprofiledAlwaysStart
        case .unprofiledAlwaysStart: .flagStartsOnlyProfile
        case .targetNeedsProfile: .targetEnablesProfile
        case .targetEnablesProfile: .targetNeedsProfile
        case .dependencyProfilesEnabled: .dependencyProfilesNotEnabled
        case .dependencyProfilesNotEnabled: .dependencyProfilesEnabled
        case .flagTakesList: .flagTakesOneName
        case .flagTakesOneName: .flagTakesList
        case .resourcesTakeProfiles: .onlyServicesTakeProfiles
        case .onlyServicesTakeProfiles: .resourcesTakeProfiles
        }
    }

    /// The rule and whether it is stated true, written with the wrong rule of its pair.
    func canonical(affirmed: Bool) -> (ProfileRule, Bool) {
        holds ? (opposite, !affirmed) : (self, affirmed)
    }
}
