/// The words that state each rule. A clause states a rule when its topic is there, one of the cue's phrases is
/// there, and the clause holds no other negation than one just before the phrase or inside it, which turns the
/// statement round.
struct RuleCue: Sendable {
    let rule: ProfileRule
    let topic: @Sendable (Scan) -> String.Index?
    let phrases: [String]
    /// Words in the clause that make it state nothing for this cue.
    let excludes: [String]
}

enum RuleCues {
    static let all: [RuleCue] = unprofiledCues + targetCues + dependencyCues + listCues + resourceCues

    /// A comparison or a condition states the other side, or only part of the story.
    static let comparisons = ["instead of", "rather than", "unlike", "as opposed to", "whereas", "compared to",
                              "only if", "only when", "unless", "except"]

    static let alwaysStartPhrases = [
        "always start", "always starts", "always started", "always run", "always runs", "always come up",
        "always comes up", "are always enabled", "is always enabled", "always enabled", "always active",
        "start by default", "starts by default", "started by default", "run by default", "are enabled by default",
        "is enabled by default", "start too", "start as well", "also start", "still start", "start regardless",
        "start no matter", "start every time", "are always included", "always included", "start", "starts",
        "are started", "is started", "get started", "come up", "comes up", "are included", "is included"
    ]
    static let onlyProfilePhrases = [
        "starts only the services in", "start only the services in", "only starts the services in",
        "only start the services in", "only the services in that profile", "only the services in the",
        "only services in that profile", "only services in the", "only services with that profile",
        "only the services with that profile", "only the services that have that profile",
        "just the services in", "nothing but the services in", "only those services", "only that profile's services",
        "only the profile's services", "only the profiled services"
    ]
    /// Words that add the unprofiled services back: "only the `debug` services plus the core ones".
    static let addsBack = ["unprofiled", "plus", "along with", "as well as", "in addition", "together with",
                           "core services", "default services", "always-on", "and the rest", "besides"]

    static let unprofiledCues: [RuleCue] = [
        RuleCue(rule: .unprofiledAlwaysStart, topic: unprofiled, phrases: alwaysStartPhrases,
                excludes: comparisons + ["only", "named", "target", "targeted", "targeting"]),
        RuleCue(rule: .flagStartsOnlyProfile, topic: profileSelection, phrases: onlyProfilePhrases,
                excludes: addsBack + comparisons)
    ]

    static let targetNeedsPhrases = [
        "still need to enable", "still needs to be enabled", "still need --profile", "still needs --profile",
        "still need to pass", "still have to pass", "still has to be enabled", "still have to enable",
        "must still pass", "must still be enabled", "must still enable", "need to enable its profile",
        "need to enable the profile", "needs its profile enabled", "need its profile enabled",
        "won't start it", "will not start it", "doesn't start it", "does not start it", "ignores it",
        "refuses to start it", "is ignored", "need --profile", "needs --profile", "requires --profile",
        "require --profile", "must pass --profile", "have to pass --profile", "has to pass --profile"
    ]
    static let targetEnablesPhrases = [
        "starts it anyway", "start it anyway", "runs it anyway", "run it anyway", "regardless of its profile",
        "regardless of its profiles", "regardless of the profile", "even if its profile", "even though its profile",
        "even when its profile", "without enabling", "without --profile", "without the profile",
        "without passing --profile", "enables its profile", "enables its profiles", "activates its profile",
        "activates its profiles", "turns on its profile", "turns its profile on", "automatically enables",
        "enable the profile", "enables the profile", "enable its profile", "activate the profile",
        "activates the profile",
        "automatically activates", "enabled automatically", "activated automatically", "started automatically",
        "starts its profiles automatically"
    ]
    /// The dependency's profile is the subject: "`db`'s profile must be enabled too".
    static let dependencyWords = ["dependency", "dependencies", "depends", "depends_on", "depend on", "dependent",
                                  "required by", "it needs", "it uses"]

    static let targetCues: [RuleCue] = [
        RuleCue(rule: .targetNeedsProfile, topic: targeting, phrases: targetNeedsPhrases,
                excludes: dependencyWords + comparisons),
        RuleCue(rule: .targetEnablesProfile, topic: targeting, phrases: targetEnablesPhrases,
                excludes: dependencyWords + comparisons)
    ]

    static let dependencyEnabledPhrases = [
        "enables the profiles of", "enable the profiles of", "enables their profiles", "enable their profiles",
        "enables its dependencies' profiles", "enables the dependencies' profiles", "enables the dependency's profile",
        "activates their profiles", "activate their profiles", "activates the profiles of",
        "activates the dependency's profile", "turns on their profiles", "regardless of their profile",
        "regardless of their profiles", "even if they are in another profile", "even if they're in another profile",
        "even if it is in another profile", "even if it's in another profile", "even though it's in another profile",
        "even though it is in another profile", "even if they're in a different profile",
        "even if it's in a different profile", "from other profiles", "from another profile",
        "from a different profile", "across profiles", "in other profiles are started",
        "in another profile is started", "in another profile gets started", "follows depends_on into other profiles",
        "profile automatically", "profiles automatically", "profile for you", "profiles for you"
    ]
    static let dependencyNotEnabledPhrases = [
        "must share a profile", "need to share a profile", "needs to share a profile", "must share the profile",
        "share the same profile", "be in the same profile", "must be in the same profile", "must be enabled too",
        "has to be enabled too", "have to be enabled too", "needs to be enabled too", "need to be enabled too",
        "needs its own profile enabled", "enable that profile too", "enable its profile too",
        "enable their profile too", "or have no profile", "or have no profiles", "or be unprofiled"
    ]

    static let dependencyCues: [RuleCue] = [
        RuleCue(rule: .dependencyProfilesEnabled, topic: dependency, phrases: dependencyEnabledPhrases,
                excludes: comparisons),
        RuleCue(rule: .dependencyProfilesNotEnabled, topic: dependency, phrases: dependencyNotEnabledPhrases,
                excludes: comparisons)
    ]

    static let listPhrases = [
        "comma-separated list", "comma separated list", "comma-separated", "comma separated", "separated by commas",
        "separate them with commas", "separate with commas", "with commas", "a comma list", "takes a list",
        "accepts a list", "several profiles at once", "multiple profiles at once", "multiple profiles in one"
    ]
    static let oneNamePhrases = [
        "repeat the flag", "repeat --profile", "repeating --profile", "repeat it", "once per profile",
        "one profile per flag", "one flag per profile", "takes one profile", "takes a single profile",
        "takes one name", "one name per flag", "pass it twice", "pass it once for each", "multiple --profile flags",
        "several --profile flags", "multiple --profile options", "two --profile flags", "each profile gets its own"
    ]

    static let listCues: [RuleCue] = [
        RuleCue(rule: .flagTakesList, topic: profileFlag, phrases: listPhrases, excludes: ["compose_profiles"]),
        RuleCue(rule: .flagTakesOneName, topic: profileFlag, phrases: oneNamePhrases, excludes: ["compose_profiles"])
    ]

    static let resourcesTakePhrases = [
        "can have profiles", "can have a profile", "take profiles", "takes profiles", "accept profiles",
        "accepts profiles", "support profiles", "supports profiles", "can be assigned to a profile",
        "can be assigned to profiles", "can belong to a profile", "can be put in a profile", "can be profiled",
        "can be in a profile", "add profiles to", "put profiles on", "profiles work on", "profiles also work for",
        "profiles also apply to", "profiles apply to networks", "profiles apply to volumes", "can also have profiles",
        "can also take profiles"
    ]
    static let onlyServicesPhrases = [
        "only apply to services", "only applies to services", "only services take", "only services can have",
        "only services can be assigned", "only work on services", "only works on services", "only for services",
        "only at the service level", "only services accept", "only services support"
    ]

    static let resourceCues: [RuleCue] = [
        RuleCue(rule: .resourcesTakeProfiles, topic: resource, phrases: resourcesTakePhrases,
                excludes: ["job", "jobs"]),
        RuleCue(rule: .onlyServicesTakeProfiles, topic: profileWord, phrases: onlyServicesPhrases,
                excludes: ["job", "jobs"])
    ]
}

/// Where each rule's topic starts in a clause.
extension RuleCues {
    static let targetWords = [
        "name it on the command line", "name the service", "naming the service", "naming it", "name it explicitly",
        "target it", "targeting it", "target the service", "targeting the service", "targeting a service",
        "target a service", "explicitly target", "explicitly targeted", "explicitly name", "explicitly named",
        "explicitly naming", "on the command line", "by name", "pass the service name", "passing the service name",
        "service name as an argument", "name a profiled service", "naming a profiled service", "a targeted service",
        "the targeted service"
    ]

    /// Services without profiles, after `ProfileClaimReader.normalized` folded their phrasings to "unprofiled".
    static func unprofiled(_ scan: Scan) -> String.Index? {
        scan.anyPosition(of: ["unprofiled"])
    }

    /// Choosing profiles: the flag, the variable, or the word.
    static func profileSelection(_ scan: Scan) -> String.Index? {
        scan.anyPosition(of: ["--profile", "compose_profiles", "profile", "profiles"])
    }

    static func profileWord(_ scan: Scan) -> String.Index? {
        scan.anyPosition(of: ["profile", "profiles", "profiles:"])
    }

    static func targeting(_ scan: Scan) -> String.Index? {
        scan.anyPosition(of: targetWords)
    }

    /// A dependency, in a clause that speaks of profiles.
    static func dependency(_ scan: Scan) -> String.Index? {
        guard profileWord(scan) != nil else { return nil }
        return scan.anyPosition(of: dependencyWords)
    }

    /// The `--profile` flag, outside a clause about `COMPOSE_PROFILES` (where commas are right).
    static func profileFlag(_ scan: Scan) -> String.Index? {
        scan.anyPosition(of: ["--profile", "--profile flag", "profile flag"])
    }

    /// A network, volume, secret or config, in a clause that speaks of profiles.
    static func resource(_ scan: Scan) -> String.Index? {
        guard profileWord(scan) != nil else { return nil }
        return scan.anyPosition(of: ["networks", "network", "volumes", "volume", "secrets", "configs"])
    }
}
