@testable import ComposeProfileClaimKit
import Testing

@Suite("Reading a compose file's profiles")
struct ModelTests {
    func project(_ text: String, variables: Variables = Variables()) -> ProfileProject? {
        if case let .project(project) = ProfileProject.read(text, variables: variables) { return project }
        return nil
    }

    @Test func profilesAndDependencies() throws {
        let file = """
        services:
          web:
            image: nginx
            depends_on:
              db:
                condition: service_started
                required: false
              cache:
                condition: service_healthy
            links: ["cache:redis"]
            volumes_from: [db, "container:other", "cache:ro"]
          db:
            image: postgres
            profiles: [dev, "${EXTRA}"]
          cache:
            image: redis
            profiles:
            network_mode: service:db
          api:
            extends: web
        """
        let project = try #require(project(file, variables: Variables(dotEnv: ["EXTRA": "full"])))
        let web = try #require(project.service("web"))
        #expect(web.dependencies.map(\.service) == ["db", "cache", "cache", "db", "cache"])
        #expect(web.dependencies.map(\.kind) == [.dependsOn, .dependsOn, .links, .volumesFrom, .volumesFrom])
        #expect(web.dependencies.map(\.required) == [false, true, true, true, true])
        #expect(!web.isProfiled)
        #expect(project.service("db")?.profiles == ["dev", "full"])
        #expect(project.service("cache")?.profiles == [])
        #expect(project.service("cache")?.dependencies.first?.kind == .networkMode)
        #expect(project.service("api")?.isUnknown == true)
        #expect(project.profileNames == ["dev", "full"])
        #expect(project.service("nope") == nil)
        #expect(project.schemaError == nil)
    }

    @Test func blockLists() throws {
        let file = "services:\n  web:\n    image: x\n    depends_on:\n      - api\n      - db\n  api:\n    image: x\n"
            + "  db:\n    image: x\n    profiles:\n      - dev"
        let parsed = try #require(project(file))
        #expect(parsed.service("web")?.dependencies.map(\.line) == [5, 6])
        #expect(parsed.problems.map(\.line) == [6])
        let reader = ProjectReader(variables: Variables(), lines: ["a"])
        #expect(reader.itemLine("zzz", after: 0) == 0)
        let scalar = try #require(project("services:\n  web:\n    image: x\n    links: db"))
        #expect(scalar.service("web")?.dependencies.isEmpty == true)
    }

    @Test func unknownProfileNames() throws {
        let project = try #require(project("services:\n  a:\n    profiles: [\"${UNSET}\"]\n  b:\n    profiles: [\"\"]"))
        #expect(project.services.allSatisfy { $0.isUnknown })
    }

    @Test func schemaErrors() throws {
        let scalar = try #require(project("services:\n  web:\n    image: x\n    profiles: dev"))
        #expect(scalar.schemaError == "services.web.profiles must be a list")
        #expect(scalar.problems.map(\.problem) == [.profilesNotList])
        #expect(scalar.problems.first?.line == 4)
        let network = try #require(project("services:\n  web:\n    image: x\nnetworks:\n  n1:\n    profiles: [dev]"))
        #expect(network.schemaError == "networks.n1 Additional property profiles is not allowed")
        #expect(network.problems.map(\.problem) == [.profilesOutsideServices])
        #expect(network.problems.first?.line == 6)
    }

    @Test func dependencyProblems() throws {
        let file = """
        services:
          web:
            depends_on: [db]
          db:
            profiles: [dev]
          a:
            profiles: [x]
            depends_on: [b, db, gone]
          b:
            profiles: [y]
          c:
            profiles: [dev]
            depends_on: [db]
        """
        let plain = try #require(project(file))
        #expect(plain.problems.map(\.problem) == [.profiledDependency, .crossProfileDependency,
                                                  .crossProfileDependency])
        #expect(plain.problems.map(\.detail) == ["web -> db (dev)", "a -> b (y)", "a -> db (dev)"])
        #expect(plain.problems.map(\.line) == [3, 8, 8])
        let enabled = try #require(project(file, variables: Variables(dotEnv: ["COMPOSE_PROFILES": "dev"])))
        #expect(!enabled.problems.contains { $0.problem == .profiledDependency })
        let all = try #require(project(file, variables: Variables(shell: ["COMPOSE_PROFILES": "*"])))
        #expect(!all.problems.contains { $0.problem == .profiledDependency })
    }

    @Test func readings() {
        #expect(ProfileProject.read("networks:\n  n: {}", variables: Variables()) == .none)
        if case let .project(empty) = ProfileProject.read("services: none", variables: Variables()) {
            #expect(empty.services.isEmpty)
        } else {
            Issue.record("a scalar services key is still a compose file")
        }
        if case .unfollowed = ProfileProject.read("services:\n\tweb: {}", variables: Variables()) {} else {
            Issue.record("tabs should not be followed")
        }
        #expect(ProfileProject.looksLikeCompose("x: 1\nservices:\n  a: {}"))
        #expect(!ProfileProject.looksLikeCompose("  services:"))
        let finding = ProfileProblemFinding(problem: .refusedCommand, subject: "docker compose up", line: 0, detail: "x")
        #expect(finding.problem.isCommandProblem && finding.problem.isWrong)
        #expect(!ProfileProblem.crossProfileDependency.isWrong && !ProfileProblem.profilesNotList.isCommandProblem)
    }
}

@Suite("Reading compose commands")
struct CommandTests {
    @Test func globalsAndSubcommands() throws {
        let command = try #require(ComposeCommand.parse(
            "$ sudo COMPOSE_PROFILES=dev,debug FOO=1 docker compose -f a.yml -p demo --profile=one --profile two "
                + "--ansi never up -d --scale web=2 --no-deps adminer db && echo done"))
        #expect(command.subcommand == "up")
        #expect(command.profileFlags == ["one", "two"])
        #expect(command.inlineProfiles == "dev,debug")
        #expect(command.targets == ["adminer", "db"])
        #expect(command.noDeps && !command.readsOtherFiles && !command.readsOtherEnvFile)
        #expect(!command.profileFlagAfterSubcommand)
    }

    @Test func runTakesOneService() throws {
        let run = try #require(ComposeCommand.parse("docker-compose run --rm -e A=1 --name x adminer sh -c 'ls -la'"))
        #expect(run.subcommand == "run" && run.targets == ["adminer"])
        let late = try #require(ComposeCommand.parse("docker compose up --profile=dev"))
        #expect(late.profileFlagAfterSubcommand)
    }

    @Test func otherFiles() throws {
        #expect(try #require(ComposeCommand.parse("docker compose -f a.yml -f b.yml up")).readsOtherFiles)
        #expect(try #require(ComposeCommand.parse("docker compose --project-directory x up")).readsOtherFiles)
        #expect(try #require(ComposeCommand.parse("env docker compose --env-file e up")).readsOtherEnvFile)
        #expect(try #require(ComposeCommand.parse("docker compose --profile")).profileFlags.isEmpty)
        #expect(try #require(ComposeCommand.parse("docker compose --dry-run")).subcommand.isEmpty)
        #expect(try #require(ComposeCommand.parse("docker compose --profile \"a b\" up '' x")).targets == ["", "x"])
        #expect(ComposeCommand.parse("docker ps") == nil)
        #expect(ComposeCommand.parse("kubectl apply") == nil)
        #expect(ComposeCommand.tokenize("docker compose up # comment") == ["docker", "compose", "up"])
        #expect(!ComposeCommand.isAssignment("=x") && !ComposeCommand.isAssignment("plain"))
    }
}
