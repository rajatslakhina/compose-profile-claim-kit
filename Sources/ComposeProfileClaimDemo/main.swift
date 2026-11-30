import ComposeProfileClaimKit

let question = """
My compose file has a debug tool. How do I start `adminer`?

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
```
"""

let answers: [(title: String, text: String)] = [
    ("Answer 1 (common mistakes)", """
    Run `docker compose --profile debug up` to start `adminer`. `--profile debug` starts only the services in \
    the `debug` profile. Compose also enables the profiles of its dependencies, so `db` is pulled in.
    """),
    ("Answer 2 (rewrite)", """
    `docker compose up` starts `web` and nothing else, because `db` and `adminer` have profiles. Naming a \
    profiled service starts it without `--profile`, but compose never enables the profiles of its dependencies: \
    `docker compose up adminer` fails with `no such service: db`. Run `docker compose --profile dev --profile \
    debug up` to start `adminer` with `db`; `--profile` takes one name, so repeat the flag.
    """),
    ("Answer 3 (a command and a file of its own)", """
    Put both in one profile and pass it after `up`:

    ```sh
    docker compose up --profile tools
    ```

    ```yaml
    services:
      web:
        image: nginx:1.27
        depends_on: [db]
      db:
        image: postgres:18
        profiles: [tools]
      adminer:
        image: adminer:4
        profiles: [tools]
        depends_on: [db]
    ```
    """)
]

let checker = ProfileClaimChecker()
print("ComposeProfileClaimKit demo: what an answer says compose profiles do, checked against the file")
print("")
for (title, text) in answers {
    let report = checker.check(text, context: question)
    print("\(title): \(report.summary)")
    for finding in report.findings {
        let mark = finding.severity == .holds ? "ok   " : finding.severity == .caution ? "check" : "WRONG"
        switch finding.claim.kind {
        case let .rule(rule, affirmed):
            print("  \(mark) rule \(rule.rawValue) stated \(affirmed ? "true" : "false")")
        case let .start(command, service, stated, _):
            print("  \(mark) `\(command)` \(stated ? "starts" : "does not start") `\(service)`")
        case let .refusal(command, stated, _):
            print("  \(mark) `\(command)` \(stated ? "is refused" : "is accepted")")
        case let .problem(problem):
            print("  \(mark) \(problem.problem.rawValue): \(problem.detail)")
        }
        if let correction = finding.correction { print("        -> \(correction)") }
    }
    print("")
}

print("What each command does with the question's file (the two-stage model):")
let file = """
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
"""
for command in ["docker compose up", "docker compose --profile dev up", "docker compose --profile debug up",
                "docker compose up adminer", "docker compose up db adminer",
                "docker compose --profile dev up adminer",
                "COMPOSE_PROFILES=dev,debug docker compose up", "docker compose --profile dev,debug up",
                "docker compose --profile '*' up", "docker compose up --profile dev"] {
    switch checker.outcome(of: command, composeFile: file) {
    case let .starts(services): print("  \(command)  ->  starts \(services.joined(separator: ", "))")
    case let .refused(message): print("  \(command)  ->  refused: \(message)")
    case .unknown: print("  \(command)  ->  unknown")
    }
}
print("")

let ledger = ProfileLedger()
let turns = [answers[0].text, answers[2].text,
             "Again: `--profile debug` starts only the services in the `debug` profile."]
for turn in turns {
    _ = await ledger.review(turn, context: question)
}
let stats = await ledger.statistics
print("Ledger over \(stats.reviews) turns: \(stats.claims) claims, \(stats.flagged) flagged, "
    + "\(stats.repeated) repeated")
