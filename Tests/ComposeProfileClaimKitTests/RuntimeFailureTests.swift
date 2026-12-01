@testable import ComposeProfileClaimKit
import Testing

/// 1.0.2: correct answers about `depends_on` that ComposeDependsOnClaimKit's blind sets showed this kit misread.
@Suite("Run-time failures and two verbs")
struct RuntimeFailureTests {
    let checker = ProfileClaimChecker()

    @Test func runtimeFailuresAreNotRefusals() {
        // A job's exit code or a dependency's health decides these, not the file and the command.
        for sentence in [
            "If `db` exits non-zero, `docker compose up` fails with `service \"db\" didn't complete successfully`.",
            "Once `db` fails its healthcheck 5 times, Docker marks it unhealthy and `docker compose up` fails.",
            "Without it, a failing dependency such as an unhealthy `db` makes `docker compose up` fail instead."
        ] {
            #expect(checker.check(sentence, context: probeQuestion).flagged.isEmpty, "\(sentence)")
        }
        // A refusal the file decides is still read.
        #expect(checker.check("`docker compose up adminer` fails.", context: probeQuestion).verdict == .verified)
    }

    @Test func skipsAndStillStarts() {
        let report = checker.check("Plain `docker compose up` skips `adminer` and still starts `web`.",
                                   context: probeQuestion)
        #expect(report.verdict == .verified)
        #expect(report.findings.map(\.claim.kind) == [.start(command: "docker compose up", service: "adminer",
                                                              statedStarts: false,
                                                              outcome: .starts(["web"]))])
    }
}
