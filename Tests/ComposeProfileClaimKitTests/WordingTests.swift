@testable import ComposeProfileClaimKit
import Testing

@Suite("Corrections")
struct WordingTests {
    @Test func everyRuleHasACorrection() {
        let texts = ProfileRule.allCases.map(Wording.rule)
        #expect(Set(texts).count == 5)
        #expect(ProfileRule.allCases.allSatisfy { $0.opposite.opposite == $0 && $0.holds != $0.opposite.holds })
    }

    @Test func starts() {
        let refused = Wording.start(command: "c", service: "s", statedStarts: true, outcome: .refused("no such service: d"))
        #expect(refused.contains("is refused") && refused.contains("Naming a service"))
        #expect(Wording.start(command: "c", service: "s", statedStarts: true, outcome: .starts(["web"]))
            .contains("starts `web`, not `s`"))
        #expect(Wording.start(command: "c", service: "s", statedStarts: false, outcome: .starts(["s"]))
            .contains("does start `s`"))
        #expect(Wording.start(command: "c", service: "s", statedStarts: true, outcome: .unknown).contains("depends on"))
        #expect(Wording.refusal(command: "c", outcome: .refused("unknown flag: --profile")).contains("belongs to"))
        #expect(Wording.refusal(command: "c", outcome: .starts(["a", "b"])).contains("`a`, `b`"))
        #expect(Wording.refusal(command: "c", outcome: .unknown).contains("does not show"))
        #expect(Wording.hint("services.web.profiles must be a list").contains("before reading"))
        #expect(Wording.hint("service \"a\" depends on undefined service \"b\"").contains("Enable"))
    }

    @Test func problems() {
        let texts = ProfileProblem.allCases.map { problem in
            Wording.problem(ProfileProblemFinding(problem: problem, subject: "web", line: 1, detail: "dev,debug"))
        }
        #expect(Set(texts).count == ProfileProblem.allCases.count)
        #expect(texts[5].contains("--profile dev --profile debug"))
        let claim = ProfileClaim.Kind.problem(ProfileProblemFinding(problem: .profilesNotList, subject: "w", line: 1,
                                                                    detail: "x"))
        #expect(Wording.correction(claim).contains("must be a list"))
        #expect(Wording.correction(.refusal(command: "c", statedRefused: false, outcome: .refused("x")))
            .contains("refuses"))
    }
}
