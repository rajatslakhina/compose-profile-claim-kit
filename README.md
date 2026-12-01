# ComposeProfileClaimKit

Ask a model how to start the `adminer` service in your compose file and it will often say
`docker compose --profile debug up`. On a file where `adminer` depends on `db`, and `db` sits in a `dev` profile,
compose refuses that command: "service "adminer" depends on undefined service "db"". Compose never enables a
dependency's profiles. Ask what `--profile debug` starts and you may hear "only the `debug` services". It starts those
*and* every service without `profiles`. Ask how to enable two profiles and you may get `--profile dev,debug`, which
enables one profile called `dev,debug`.

ComposeProfileClaimKit reads what an answer says about compose `profiles` and checks it against what Docker Compose
2.32.4 does with the file in the conversation. It works out which services a command starts, or how compose refuses it,
using a two-stage model that matches compose on 70 real `docker compose` runs. It also checks the `profiles` lines and
the commands of any compose file or shell block the answer writes. It is part of an ecosystem of Swift packages around
[ProviderGatewayKit](https://github.com/rajatslakhina/foundation-model-provider-gateway): the gateway gets the answer,
this kit says which parts of it are wrong and what is true instead.

![Architecture](Screenshots/architecture.svg)

## What it checks

**What a command does with the conversation's file.** The sentences that matter most:
- "`docker compose --profile dev up` starts `web` and `db`", "`docker compose up` skips `worker`",
  "`adminer` won't start unless you pass `--profile debug`", "Run `docker compose up db adminer` to start `adminer`",
  "Without `--profile jobs`, `worker` doesn't start", "`docker compose up` starts only `web`" (every other service is
  then said not to start).
- "`docker compose up adminer` fails", "`docker compose --profile dev up adminer` works", "... is enough",
  "fails unless you add `--profile dev`".

Each one is judged by running the command through the model below, with the `--profile` flags, `COMPOSE_PROFILES`
(inline, `export`ed, or from `.env`), the named services and `--no-deps` it carries.

**General statements** (10 rules: 5 wrong statements and the 5 that hold), only where the Docker docs and Compose
2.32.4 agree:

| Rule | Wrong when the answer says | What compose does |
|---|---|---|
| `flagStartsOnlyProfile` | `--profile x` starts only the services in `x` | services without `profiles` start too |
| `targetNeedsProfile` | a service named on the command line still needs `--profile` | naming it enables its own profiles |
| `dependencyProfilesEnabled` | compose enables the profiles of a service's dependencies | it never does: a dependency in another profile is refused |
| `flagTakesList` | `--profile` takes a comma-separated list | one name per flag; commas work only in `COMPOSE_PROFILES` |
| `resourcesTakeProfiles` | networks, volumes, secrets or configs can have `profiles` | compose refuses the file ("Additional property profiles is not allowed") |

**Problems in the answer's own file and commands** (7):

| Problem | Where | What compose does |
|---|---|---|
| `profiledDependency` | a service without profiles depends on a profiled one (`depends_on`, `links`, `network_mode: service:`, `volumes_from`) | refuses every command, `config` too, until that profile is enabled; `required: false` avoids it |
| `crossProfileDependency` (caution) | a profiled service depends on one that shares none of its profiles | enabling its profile, or naming it, is refused until the other profile is enabled |
| `profilesNotList` | `profiles: dev` | refuses the file ("profiles must be a list") |
| `profilesOutsideServices` | `profiles:` on a network, volume, secret or config | refuses the file |
| `refusedCommand` | a shell-block command compose refuses on the file | compose's own message, unless a file problem already explains it |
| `commaInProfileFlag` | `--profile dev,debug` (shell block, or prose not shown as a mistake) | enables one profile named `dev,debug` |
| `profileFlagAfterSubcommand` | `docker compose up --profile dev` | "unknown flag: --profile" |

`ProfileLedger` (an actor) keeps the file and variables across turns and marks a mistake stated again after it was
flagged.

## Install

```swift
.package(url: "https://github.com/rajatslakhina/compose-profile-claim-kit.git", from: "1.0.0")
```

```swift
.product(name: "ComposeProfileClaimKit", package: "compose-profile-claim-kit")
```

No dependencies. Swift 6, macOS 13, iOS 16, tvOS 16, watchOS 9.

## Usage

```swift
import ComposeProfileClaimKit

let checker = ProfileClaimChecker()
let report = checker.check(answer, context: question)   // the question carries the compose file
switch report.verdict {
case .noClaims, .verified: break
case .caution, .wrong:
    for correction in report.corrections { print(correction) }
}

// What a command does with a file, without an answer around it.
let outcome = checker.outcome(of: "docker compose --profile debug up", composeFile: yaml)
// .refused("service \"adminer\" depends on undefined service \"db\": invalid compose project")

// One conversation, turn by turn.
let ledger = ProfileLedger()
let first = await ledger.review(answer1, context: question)
let second = await ledger.review(answer2)   // the file from turn 1 still counts
```

With ProviderGatewayKit, run it on the text the gateway returns, before the user reads it, and show the corrections
as a note under the answer.

## The two-stage model

Settled with `docker compose config --services` and `up -d` on real containers (Compose 2.32.4, Engine 27.4):

1. **Load.** The enabled profiles are the `--profile` flags if there are any (they *replace* `COMPOSE_PROFILES`), else
   `COMPOSE_PROFILES` (the shell's, else `.env`'s); `*` enables all. Services without `profiles` are always enabled.
   An enabled service with a required dependency on a disabled one stops compose: "service \"web\" depends on undefined
   service \"db\": invalid compose project" (exit 15), for every command.
2. **Targets.** Each service named on the command line enables its *own* profiles. The named services and their
   dependencies start; a dependency still disabled is refused: "no such service: db" (exit 1). Other services that
   share the named service's profile do not start. `up` with no names starts every enabled service.

This is why `docker compose up db adminer` works and `docker compose up web db` (with `web` unprofiled and depending on
profiled `db`) does not: the second fails at stage 1, before the names are read.

## What the oracle showed

Facts new to this series, each probed on Compose 2.32.4 with `alpine:3.20` containers (`Scripts/parity.py` keeps 70 of
them as a test fixture):
- `--profile` flags replace `COMPOSE_PROFILES` (an env `debug` plus `--profile dev` gives `dev` only); a shell value
  beats `.env`; `--profile dev,debug` is one name; `--profile` after the subcommand is "unknown flag".
- A dependency in another profile is refused even when its container is already running, and with `--no-deps`.
- `links`, `network_mode: service:` and `volumes_from` count as dependencies; `depends_on` with `required: false` does
  not (the dependent starts alone, also with `condition: service_healthy`).
- A profile name nobody uses is ignored silently; names like `-bad`, `a b`, `.x` are accepted (the docs give a regex
  that 2.32.4 does not enforce).
- Plain `docker compose down`, `stop` and `--profile x down` removed or stopped the profiled containers too. The Docker
  docs say plain `down` leaves them; they describe a newer Compose (they mention jobs). Because the two disagree, the kit
  says nothing about `down`/`stop` scope, about "start the dependency first", or about profile names.
- Running `docker compose up` again without the profile leaves profiled containers running, even with
  `--remove-orphans`; `ps`, `logs`, `stop`, `restart`, `exec` and `rm` reach them without the profile.

## How it reads an answer

Only conversations about compose profiles are read (a compose marker plus `profiles:`, `--profile`, `COMPOSE_PROFILES`
or the word next to "compose"). Sentences about AWS, Spring, Maven, Gradle, Chrome, shell profiles, profilers,
Kubernetes, Swarm and other tools state nothing. Headings, blockquotes, table rows, quoted text, parenthesised asides
and the items of a list whose lead line denies or compares state nothing either.

A stated start needs one command in the clause (a full `docker compose ...` span, or a `--profile` / `COMPOSE_PROFILES=`
span merged into one), a start verb, and services named in code that the file defines. Clauses with another
negation, a hypothetical, a comparison, "except", or "avoid" state nothing. A sentence about the file after a change
("If you move `db` into `debug`, ...", or "Now ..." when the answer shows no new file) states nothing, because the
file shown is not the file it describes. A `COMPOSE_PROFILES=` said in prose counts as the `.env` value when the
sentence names `.env`; anywhere else it makes plain commands unknown. A command with two `-f` files, `--env-file` or
`--project-directory`, a service with `extends`, or a profile from an unset variable makes the outcome unknown, and
unknown outcomes are never judged.

## Demo

`swift run ComposeProfileClaimDemo` checks three answers to one question, prints what ten commands do with the
question's file, and runs a three-turn ledger (37 lines, identical on every run):

![Demo](Screenshots/demo-output.svg)

## Quality

![Quality gates](Screenshots/quality-gates.svg)

- `swift build`: 0 errors, 0 warnings. `swift test --enable-code-coverage --no-parallel`: **52 tests in 13 suites**.
- `llvm-cov`: **100.00% of lines (2107) and functions (463)** on all 23 library files; regions 98.89%. Measure with
  `--no-parallel` (`Scripts/coverage.sh`): parallel Swift Testing can drop profile counts.
- `swiftlint lint --strict` (SwiftLint 0.63.2): 0 violations.
- **Parity:** 70 of 70 `docker compose` runs on 13 files match the model, the started set or compose's refusal.
- **Probes:** 40 correct and 10 other-domain sentences get no note; 16 wrong ones each get theirs.
- **Blind sets** (agents that read no code and no probes): set 1, 40 correct answers flagged 1 before a fix (a
  `.env` setting stated in the question's prose), 0 after; 7 of 10 wrong caught after the fixes. Set 2, measured before
  any change it could prompt: **0 of 30 correct answers flagged**, 3 of 10 wrong caught (5 of 10 after two recall fixes,
  with 0 of 30 still). Both sets are test suites.

- **Linux** (`swift:6.0` image): 0 diagnostics, 52 tests pass, demo output byte-identical to macOS.

Versions: `1.0.2` stops reading a run-time failure as a refusal ("If `seed` exits non-zero, `docker compose up`
fails" and "an unhealthy `db` makes `docker compose up` fail" are about a job's exit code or a healthcheck, which the
file does not decide) and ends a verb's services at "still" ("skips `mailhog` and still starts `api`"); 5 of the 110
correct answers in [ComposeDependsOnClaimKit](https://github.com/rajatslakhina/compose-depends-on-claim-kit)'s blind
sets were flagged by 1.0.1, none by 1.0.2, and the demo output is unchanged. `1.0.1` renames a test helper that
Swift 6.0 read as a circular reference (`1.0.0`'s test target did not
compile on Linux); the library and the demo are identical in 1.0.0 and 1.0.1.

Recall is the weak side: a wrong answer that names no command or service in code, or puts the claim in the sentence
after the command ("`docker compose --profile dev,debug up`. That enables both profiles."), gets no note.

## Still open

- `--profile` versus `COMPOSE_PROFILES` precedence and `.env` versus shell precedence, stated in prose (the model
  knows them; the reader does not read those statements).
- Claims without code spans ("all eight services start"), and claims about a command named in an earlier sentence.
- `down`/`stop` scope and "start the dependency first": the docs and 2.32.4 disagree.
- Multi-file projects (`-f a.yml -f b.yml`) and `extends`.
- Compose jobs (newer Compose than this oracle).

## License

MIT. See [LICENSE](LICENSE).
