@testable import ComposeProfileClaimKit
import Testing

@Suite("What a command starts")
struct ActivationTests {
    let checker = ProfileClaimChecker()
    let file = """
    services:
      web:
        image: nginx
      db:
        image: postgres
        profiles: [dev]
      adminer:
        image: adminer
        profiles: [debug]
        depends_on: [db]
    """

    func outcome(_ command: String, _ text: String? = nil, env: String = "") -> StartOutcome {
        checker.outcome(of: command, composeFile: text ?? file, dotEnv: env)
    }

    @Test func twoStages() {
        #expect(outcome("docker compose up") == .starts(["web"]))
        #expect(outcome("docker compose up", env: "COMPOSE_PROFILES=dev") == .starts(["web", "db"]))
        #expect(outcome("docker compose --profile debug up", env: "COMPOSE_PROFILES=dev")
            == .refused("service \"adminer\" depends on undefined service \"db\": invalid compose project"))
        #expect(outcome("docker compose up adminer") == .refused("no such service: db"))
        #expect(outcome("docker compose up --no-deps adminer") == .refused("no such service: db"))
        #expect(outcome("docker compose up db adminer") == .starts(["db", "adminer"]))
        #expect(outcome("docker compose --profile dev up --no-deps adminer") == .starts(["adminer"]))
        #expect(outcome("docker compose run adminer") == .refused("no such service: db"))
        #expect(outcome("docker compose up --profile dev") == .refused("unknown flag: --profile"))
        #expect(outcome("docker compose --profile '*' up") == .starts(["web", "db", "adminer"]))
        #expect(outcome("docker compose up web web") == .starts(["web"]))
    }

    @Test func unknowns() {
        #expect(outcome("docker compose down") == .unknown)
        #expect(outcome("docker compose -f a.yml -f b.yml up") == .unknown)
        #expect(outcome("docker compose run") == .unknown)
        #expect(outcome("docker compose up ghost") == .unknown)
        #expect(outcome("docker compose --env-file other.env up") == .unknown)
        #expect(outcome("COMPOSE_PROFILES='dev, debug' docker compose up") == .unknown)
        #expect(outcome("not a command") == .unknown)
        #expect(outcome("docker compose up", "networks: {}") == .unknown)
        #expect(outcome("docker compose up", "services:\n  web:\n    extends: base") == .unknown)
        #expect(outcome("docker compose up", "services:\n  web:\n    depends_on: [gone]") == .unknown)
        #expect(outcome("docker compose up web", "services:\n  web:\n    profiles: [a]\n    depends_on: [gone]")
            == .unknown)
        // Naming `a` enables profile `x`, which also enables `c`, whose dependency stays disabled: unprobed.
        let widened = "services:\n  a:\n    profiles: [x]\n  c:\n    profiles: [x]\n    depends_on: [d]\n"
            + "  d:\n    profiles: [y]"
        #expect(outcome("docker compose up a", widened) == .unknown)
        #expect(outcome("docker compose up", "services:\n  web:\n    profiles: dev")
            == .refused("services.web.profiles must be a list"))
        #expect(StartOutcome.unknown.starts("web") == nil)
        #expect(StartOutcome.refused("x").starts("web") == false)
    }

    @Test func optionalDependencies() {
        let text = """
        services:
          web:
            profiles: [app]
            depends_on:
              db:
                condition: service_started
                required: false
          db:
            profiles: [dev]
        """
        #expect(outcome("docker compose up web", text) == .starts(["web"]))
        #expect(outcome("docker compose --profile dev up web", text) == .starts(["web", "db"]))
    }
}

@Suite("Parity with Docker Compose 2.32.4")
struct ParityTests {
    @Test func everyCaseMatches() {
        let checker = ProfileClaimChecker()
        #expect(ParityFixture.cases.count >= 60)
        for parity in ParityFixture.cases {
            let outcome = checker.outcome(of: parity.command, composeFile: parity.file, dotEnv: parity.dotEnv)
            if let starts = parity.starts {
                guard case let .starts(services) = outcome else {
                    Issue.record("\(parity.command): expected \(starts), got \(outcome)")
                    continue
                }
                #expect(services.sorted() == starts, "\(parity.command)")
            } else if let refused = parity.refused {
                guard case let .refused(message) = outcome else {
                    Issue.record("\(parity.command): expected refusal \(refused), got \(outcome)")
                    continue
                }
                #expect(refused.contains(message), "\(parity.command): \(message) vs \(refused)")
            }
        }
    }
}
