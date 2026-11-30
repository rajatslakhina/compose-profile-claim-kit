@testable import ComposeProfileClaimKit
import Testing

/// The question every probe answers, with the file the stated starts are judged against.
let probeQuestion = """
Here's my compose file. How do profiles work here?

```yaml
services:
  web:
    image: nginx:1.27
  db:
    image: postgres:18
    profiles: [dev]
  adminer:
    image: adminer:4
    profiles: [debug]
    depends_on: [db]
  worker:
    image: myorg/worker:2
    profiles: [jobs, full]
```
"""

/// Correct answers, written before the reader's phrase tables: each must come out `verified` or `noClaims`.
let correctProbes: [String] = [
    "`docker compose up` starts `web` only.",
    "`docker compose --profile dev up` starts `web` and `db`.",
    "Services without a profile always start, whatever `--profile` you pass.",
    "`--profile` adds services; services with no `profiles` key still start.",
    "Run `docker compose --profile dev --profile debug up` to start `adminer` with `db`.",
    "To start `adminer`, run `docker compose up db adminer`.",
    "`adminer` won't start unless you pass `--profile debug` and `--profile dev` too.",
    "`docker compose up adminer` fails because `db` is only in `dev`.",
    "Naming a profiled service on the command line starts it even if its profile isn't enabled.",
    "Compose does not enable the profiles of its dependencies.",
    "A dependency must share a profile with the service, have no profile, or have its profile enabled too.",
    "`--profile` takes one name, so repeat the flag for each profile.",
    "Profiles only apply to services; networks and volumes can't have profiles.",
    "With `COMPOSE_PROFILES=jobs`, `docker compose up` also starts `worker`.",
    "`worker` comes up with `docker compose --profile full up`.",
    "Plain `docker compose up` doesn't start `adminer` or `db`.",
    "`docker compose --profile dev up adminer` works.",
    "`docker compose --profile debug up` fails with `depends on undefined service`.",
    "`docker compose up` skips `worker`.",
    "Without `--profile jobs`, `worker` doesn't start.",
    "If you move `db` into the `debug` profile, `docker compose --profile debug up` starts `adminer`.",
    "`docker compose up` starts `web` (`adminer` stays off).",
    "`docker compose up` starts `web` and nothing else.",
    "You can pass a comma-separated list in `COMPOSE_PROFILES`, but not to `--profile`.",
    "Use `COMPOSE_PROFILES=dev,debug` for both profiles.",
    "`docker compose up web` starts `web`.",
    "- `docker compose up` starts `web`.\n- `docker compose --profile jobs up` also starts `worker`.",
    "None of these start with plain `docker compose up`:\n- `db`\n- `adminer`",
    "Some posts say \"`--profile debug` starts only the services in the `debug` profile\", which is wrong.",
    "Some posts say \u{201C}`--profile debug` starts only the services in the `debug` profile\u{201D}; ignore them.",
    "Without a profile flag, `docker compose up` starts `web`.",
    "`worker` doesn't start only with `docker compose --profile jobs up`.",
    "The `adminer`\u{2019}s profile is `debug`, and `docker compose up` doesn't start it.",
    "`docker compose up` starts every service without a profile.",
    "Now `docker compose --profile debug up` starts `adminer`.",
    "`COMPOSE_PROFILES=jobs docker compose up` also starts `worker`.",
    "With `--profile dev`, `docker compose up adminer` starts `adminer` and `db`.",
    "With `--profile dev`, `docker compose up --no-deps adminer` starts only `adminer`.",
    "`docker compose up adminer` fails unless you add `--profile dev`.",
    "`docker compose up` works unless a port is taken."
]

/// Wrong answers: each must come out `wrong`.
let wrongProbes: [String] = [
    "`docker compose up` starts `web` and `db`.",
    "`--profile debug` starts only the services in the `debug` profile.",
    "Services without profiles don't start when you pass `--profile`.",
    "Run `docker compose --profile debug up` to start `adminer`.",
    "`docker compose up adminer` starts `adminer` and `db`.",
    "Even if you name it on the command line, you still need `--profile debug`.",
    "Compose also enables the profiles of its dependencies.",
    "`--profile` takes a comma-separated list, like `--profile dev,debug`.",
    "Volumes can have profiles too.",
    "`docker compose up adminer` works.",
    "`docker compose --profile debug up` brings up `adminer`.",
    "`worker` won't start with `docker compose --profile full up`.",
    "Even if you name it on the command line, you still need to enable the profile.",
    "`docker compose --profile debug up` is enough.",
    "`docker compose up web` fails unless you also pass `--profile dev`.",
    "`adminer` starts when you run `docker compose up`."
]

/// Answers in other domains: none may say anything.
let otherDomainProbes: [String] = [
    "Set `AWS_PROFILE=dev` or pass `--profile dev` to the AWS CLI.",
    "In Spring Boot, `spring.profiles.active=dev` starts the dev profile.",
    "Activate a Maven profile with `-P release`; it only applies the release plugins.",
    "Open Chrome with `--profile-directory` to start a second profile.",
    "Add the export to `~/.bash_profile` so the shell starts with it.",
    "Use Instruments' Time Profiler to profile the app; it starts recording when you press record.",
    "`kubectl` has no profiles; use contexts.",
    "npm's `--profile` flag doesn't exist; use `npm config` instead.",
    "Gradle's `--profile` writes a build report and starts the build normally.",
    "Firefox profiles live under `~/Library/Application Support/Firefox/Profiles`."
]

@Suite("Probes")
struct ProbeTests {
    let checker = ProfileClaimChecker()

    @Test func correctAnswersHold() {
        for probe in correctProbes {
            let report = checker.check(probe, context: probeQuestion)
            #expect(report.verdict == .verified || report.verdict == .noClaims, "\(probe): \(report.summary) \(report.corrections)")
        }
    }

    @Test func correctAnswersSaySomething() {
        let read = correctProbes.filter { checker.check($0, context: probeQuestion).verdict == .verified }
        #expect(read.count >= correctProbes.count * 2 / 3, "read \(read.count) of \(correctProbes.count)")
    }

    @Test func wrongAnswersAreCaught() {
        for probe in wrongProbes {
            let report = checker.check(probe, context: probeQuestion)
            #expect(report.verdict == .wrong, "\(probe): \(report.summary)")
        }
    }

    @Test func otherDomainsSayNothing() {
        for probe in otherDomainProbes {
            #expect(checker.check(probe).verdict == .noClaims, "\(probe)")
            #expect(checker.check(probe, context: probeQuestion).verdict == .noClaims, "\(probe) with the question")
        }
    }
}
