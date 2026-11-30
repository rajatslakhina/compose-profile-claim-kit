@testable import ComposeProfileClaimKit
import Testing

@Suite("The answer's own file and commands")
struct SceneTests {
    let checker = ProfileClaimChecker()

    @Test func commandBlocks() {
        let answer = """
        Run these:

        ```sh
        $ docker compose up --profile debug
        docker compose --profile dev,debug up -d
        docker compose --profile debug \\
          up -d
        docker compose up adminer
        docker compose --profile dev --profile debug up -d
        echo done
        ```
        """
        let problems = checker.check(answer, context: probeQuestion).findings.compactMap { finding -> ProfileProblem? in
            if case let .problem(problem) = finding.claim.kind { return problem.problem }
            return nil
        }
        #expect(problems == [.profileFlagAfterSubcommand, .commaInProfileFlag, .refusedCommand, .refusedCommand])
    }

    @Test func proseCommands() {
        let both = "Run `docker compose up --profile dev`.\n\n```sh\ndocker compose up --profile dev\n```"
        #expect(checker.check(both, context: probeQuestion).flagged.count == 1)
        let comma = "Then type `docker compose --profile dev,debug up`."
        #expect(checker.check(comma, context: probeQuestion).flagged.count == 1)
        #expect(checker.check("`docker compose up --profile dev` fails.", context: probeQuestion).verdict == .verified)
        #expect(ProfileClaimReader.normalized("services without a profile") == "unprofiled services")
    }

    @Test func blocksThatAreNotAdvice() {
        let failing = "This fails:\n\n```sh\ndocker compose up adminer\n```"
        #expect(checker.check(failing, context: probeQuestion).verdict == .noClaims)
        let question = probeQuestion + "\n\n```sh\ndocker compose up adminer\n```"
        #expect(checker.check("You ran:\n\n```sh\ndocker compose up adminer\n```", context: question).verdict == .noClaims)
    }

    @Test func oneMistakeOneFinding() {
        let answer = """
        Use this file and command:

        ```yaml
        services:
          web:
            image: nginx
            depends_on: [db]
          db:
            image: postgres
            profiles: [tools]
          tool:
            image: busybox
            profiles: [x]
            depends_on: [db]
        ```

        ```sh
        docker compose up -d
        docker compose up -d tool
        ```
        """
        let report = checker.check(answer, context: "How do compose profiles work?")
        let problems = report.flagged.compactMap { finding -> ProfileProblem? in
            if case let .problem(problem) = finding.claim.kind { return problem.problem }
            return nil
        }
        #expect(problems == [.profiledDependency, .crossProfileDependency])
        let schema = "Use this:\n\n```yaml\nservices:\n  web:\n    image: x\n    profiles: dev\n```\n\n```sh\n"
            + "docker compose up\n```"
        #expect(checker.check(schema, context: "compose profiles?").flagged.count == 1)
        let network = "Use this:\n\n```yaml\nservices:\n  web:\n    image: x\nnetworks:\n  n1:\n    profiles: [dev]\n```"
            + "\n\n```sh\ndocker compose up\n```"
        #expect(checker.check(network, context: "compose profiles?").flagged.count == 1)
        let otherRefusal = "Use this:\n\n```yaml\nservices:\n  a:\n    image: x\n    depends_on: [b]\n  b:\n"
            + "    image: x\n    profiles: [p]\n  c:\n    image: x\n    profiles: [q]\n    depends_on: [d]\n  d:\n"
            + "    image: x\n    profiles: [r]\n```\n\n```sh\ndocker compose --profile p up c\n```"
        #expect(checker.check(otherRefusal, context: "compose profiles?").flagged.count == 2)
        let unexplained = "```env\nCOMPOSE_PROFILES=p\n```\n\nUse this:\n\n```yaml\nservices:\n  a:\n    image: x\n"
            + "    depends_on: [b]\n  b:\n    image: x\n    profiles: [p]\n  c:\n    image: x\n    profiles: [q]\n"
            + "    depends_on: [d]\n  d:\n    image: x\n    profiles: [r]\n```\n\n```sh\ndocker compose --profile z up\n```"
        let late = checker.check(unexplained, context: "compose profiles?").flagged.compactMap { finding -> ProfileProblem? in
            if case let .problem(problem) = finding.claim.kind { return problem.problem }
            return nil
        }
        #expect(late == [.crossProfileDependency, .refusedCommand])
    }

    @Test func variablesAndScope() {
        let scene = checker.scene(for: "```env\nCOMPOSE_PROFILES=dev\n```\n\n```sh\nexport COMPOSE_PROFILES=debug\n```",
                                  context: probeQuestion)
        #expect(scene.variables.value("COMPOSE_PROFILES") == "debug")
        #expect(scene.aboutProfiles && !scene.answerShowsFile)
        let dotenv = checker.scene(for: "In `.env`:\n\n```\nCOMPOSE_PROFILES=dev\n```", context: probeQuestion)
        #expect(dotenv.variables.dotEnv["COMPOSE_PROFILES"] == "dev")
        #expect(!checker.scene(for: "Profiles in Spring are great.").aboutProfiles)
        #expect(checker.scene(for: "Compose profiles let you group services.").aboutProfiles)
        let foreign = checker.scene(for: "```yaml\napiVersion: v1\nkind: Pod\n```", context: "docker compose --profile")
        #expect(foreign.project == nil)
        let unfollowed = checker.scene(for: "```yaml\nservices:\n\tweb: {}\n```", context: "")
        #expect(unfollowed.project == nil)
        #expect(SceneReader.joined(["a \\", "b", "c \\"]) == ["a b", "c "])
        #expect(ProfileScene().project == nil)
    }

    @Test func claimsAndLedgerHelpers() async {
        let claims = checker.claims(in: "`docker compose up` starts `web`.", context: probeQuestion)
        #expect(claims.count == 1)
        #expect(checker.judge(claims[0]).severity == .holds)
        let ledger = ProfileLedger()
        let wrong = "`--profile debug` starts only the services in the `debug` profile."
        _ = await ledger.review(wrong, context: probeQuestion)
        let again = await ledger.review(wrong)
        #expect(again.repeatedCount == 1)
        await ledger.forget()
        let fresh = await ledger.review(wrong, context: probeQuestion)
        #expect(fresh.repeatedCount == 0)
        let stats = await ledger.statistics
        #expect(stats.reviews == 3 && stats.flagged == 3 && stats.repeated == 1 && stats.claims == 3)
    }

    @Test func reportsAndKeys() {
        let finding = ProfileProblemFinding(problem: .crossProfileDependency, subject: "a", line: 3, detail: "a -> b (y)")
        let caution = ProfileFinding(claim: ProfileClaim(kind: .problem(finding), sentence: ""), severity: .caution,
                                     correction: "check")
        let report = ProfileReport(findings: [caution])
        #expect(report.verdict == .caution && report.corrections == ["check"])
        #expect(report.summary == "caution: 1 claim(s), 0 wrong, 1 caution")
        let keys = [
            ProfileClaim(kind: .rule(.flagTakesList, affirmed: true), sentence: "").repeatKey,
            ProfileClaim(kind: .start(command: "c", service: "s", statedStarts: true, outcome: .unknown),
                         sentence: "").repeatKey,
            ProfileClaim(kind: .refusal(command: "c", statedRefused: true, outcome: .unknown), sentence: "").repeatKey,
            caution.claim.repeatKey
        ]
        #expect(keys == ["rule:flagTakesList:true", "start:c:s:true", "refusal:c:true",
                         "problem:crossProfileDependency:a -> b (y)"])
        #expect(ProfileFinding.Severity.holds < .wrong)
        #expect(ProfileReport(findings: []).verdict == .noClaims)
        #expect(checker.judge(caution.claim).severity == .caution)
    }
}
