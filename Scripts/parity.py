#!/usr/bin/env python3
"""Runs compose files and commands through Docker Compose (real containers, alpine:3.20, no pulls) and writes
Tests/ComposeProfileClaimKitTests/ParityFixture.swift with what each command started or compose's refusal.
Usage: python3 Scripts/parity.py  (needs a running Docker Engine and the alpine:3.20 image)."""
import json, os, subprocess, sys, tempfile

IMG = "    image: alpine:3.20\n    command: sleep infinity\n    pull_policy: never\n    init: true\n"

def svc(name, extra=""):
    s = f"  {name}:\n{IMG}"
    for line in extra.strip().split("\n") if extra.strip() else []:
        s += "    " + line + "\n"
    return s

FILES = {
    "docs-like": "services:\n" + svc("web") + svc("db", "profiles: [dev]") + svc("adminer", "profiles: [debug]\ndepends_on: [db]"),
    "unprofiled-on-profiled": "services:\n" + svc("web", "depends_on: [db]") + svc("db", "profiles: [dev]"),
    "required-false": "services:\n" + svc("web", "depends_on:\n  db:\n    condition: service_started\n    required: false") + svc("db", "profiles: [dev]"),
    "chain": "services:\n" + svc("web", "profiles: [a]\ndepends_on: [api]") + svc("api", "profiles: [a]\ndepends_on: [db]") + svc("db"),
    "multi": "services:\n" + svc("web") + svc("worker", "profiles: [jobs, full]") + svc("cron", "profiles: [full]"),
    "docs-example": "services:\n" + svc("frontend", "profiles: [frontend]") + svc("phpmyadmin", "depends_on: [db]\nprofiles: [debug]") + svc("backend") + svc("db"),
    "links": "services:\n" + svc("web", "links: [db]") + svc("db", "profiles: [dev]"),
    "network-mode": "services:\n" + svc("web", "network_mode: service:db") + svc("db", "profiles: [dev]"),
    "volumes-from": "services:\n" + svc("web", "volumes_from: [db]") + svc("db", "profiles: [dev]"),
    "profiles-string": "services:\n" + svc("web", "profiles: dev"),
    "profiles-on-network": "services:\n" + svc("web") + "networks:\n  n1:\n    profiles: [dev]\n",
    "cross": "services:\n" + svc("c") + svc("a", "profiles: [x]\ndepends_on: [b]") + svc("b", "profiles: [y]"),
    "shared-dep": "services:\n" + svc("web") + svc("db", "profiles: [dev, debug]") + svc("adminer", "profiles: [debug]\ndepends_on: [db]"),
}
DOTENV = {"docs-like+env": ("docs-like", "COMPOSE_PROFILES=dev\n")}

COMMANDS = {
    "docs-like": ["up -d", "--profile dev up -d", "--profile debug up -d", "--profile dev --profile debug up -d",
                  "--profile '*' up -d", "ENV=dev,debug up -d", "ENV=debug --profile dev up -d", "up -d adminer",
                  "up -d db", "up -d db adminer", "--profile dev up -d adminer", "run -d adminer", "run -d db",
                  "up -d --no-deps adminer", "--profile dev,debug up -d", "up -d --profile dev", "--profile nope up -d",
                  "--profile=debug --profile=dev up -d", "ENV= up -d", "up -d web"],
    "docs-like+env": ["up -d", "--profile debug up -d", "up -d adminer", "ENV=debug up -d", "--profile dev --profile debug up -d"],
    "unprofiled-on-profiled": ["up -d", "--profile dev up -d", "up -d web", "up -d web db", "up -d db", "ENV=dev up -d"],
    "required-false": ["up -d", "--profile dev up -d", "up -d web", "up -d db"],
    "chain": ["up -d", "up -d web", "--profile a up -d", "up -d api", "run -d web"],
    "multi": ["up -d", "--profile jobs up -d", "--profile full up -d", "up -d worker", "up -d cron", "ENV=jobs,full up -d"],
    "docs-example": ["up -d", "--profile debug up -d", "up -d phpmyadmin", "--profile frontend up -d", "run -d phpmyadmin",
                     "--profile debug --profile frontend up -d"],
    "links": ["up -d", "--profile dev up -d"],
    "network-mode": ["up -d", "--profile dev up -d"],
    "volumes-from": ["up -d", "--profile dev up -d"],
    "profiles-string": ["up -d"],
    "profiles-on-network": ["up -d"],
    "cross": ["up -d", "--profile x up -d", "--profile x --profile y up -d", "up -d a", "up -d a b", "--profile y up -d a"],
    "shared-dep": ["up -d", "--profile debug up -d", "up -d adminer", "--profile dev up -d"],
}

def sh(cmd, cwd, env):
    e = {"PATH": os.environ["PATH"], "HOME": os.environ["HOME"]}
    e.update(env)
    p = subprocess.run(cmd, cwd=cwd, env=e, shell=True, capture_output=True, text=True, timeout=120)
    return p.returncode, (p.stdout + p.stderr).strip()

def started(project):
    _, out = sh(f"docker ps -a --filter label=com.docker.compose.project={project} "
                "--format '{{.Label \"com.docker.compose.service\"}}'", "/tmp", {})
    return sorted(set(out.split())) if out else []

def clean(project):
    sh(f"docker ps -aq --filter label=com.docker.compose.project={project} | xargs docker rm -f", "/tmp", {})
    sh(f"docker network ls -q --filter label=com.docker.compose.project={project} | xargs docker network rm", "/tmp", {})

def main():
    cases = []
    index = 0
    for key, commands in COMMANDS.items():
        base, dotenv = DOTENV.get(key, (key, ""))
        for command in commands:
            env = {}
            words = command
            if words.startswith("ENV="):
                value, words = words[4:].split(" ", 1)
                env["COMPOSE_PROFILES"] = value
            d = tempfile.mkdtemp(prefix="pp-")
            open(os.path.join(d, "compose.yaml"), "w").write(FILES[base])
            if dotenv:
                open(os.path.join(d, ".env"), "w").write(dotenv)
            project = f"pp{index}"
            index += 1
            rc, out = sh(f"docker compose -p {project} {words}", d, env)
            result = {"file": FILES[base], "dotEnv": dotenv, "command": ("COMPOSE_PROFILES=" + env["COMPOSE_PROFILES"] + " " if env else "") + "docker compose " + words}
            if rc == 0:
                result["starts"] = started(project)
            else:
                result["refused"] = [l for l in out.split("\n") if l.strip()][-1]
            clean(project)
            cases.append(result)
            print(json.dumps({k: v for k, v in result.items() if k != "file"}), flush=True)
    write(cases)

def swift_string(text):
    return json.dumps(text)

def write(cases):
    lines = ["// Generated by Scripts/parity.py against Docker Compose 2.32.4 (real containers). Do not edit by hand.",
             "", "struct ParityCase: Sendable {", "    let file: String", "    let dotEnv: String", "    let command: String",
             "    let starts: [String]?", "    let refused: String?", "}", "", "enum ParityFixture {",
             "    static let files: [String: String] = ["]
    names = {}
    for name, text in FILES.items():
        names[text] = name
        lines.append(f"        {swift_string(name)}: {swift_string(text)},")
    lines += ["    ]", "", "    static let cases: [ParityCase] = ["]
    for case in cases:
        starts = "[" + ", ".join(swift_string(s) for s in case["starts"]) + "]" if "starts" in case else "nil"
        refused = swift_string(case["refused"]) if "refused" in case else "nil"
        lines.append(f"        ParityCase(file: files[{swift_string(names[case['file']])}] ?? \"\", dotEnv: {swift_string(case['dotEnv'])},")
        lines.append(f"                   command: {swift_string(case['command'])}, starts: {starts}, refused: {refused}),")
    lines += ["    ]", "}", ""]
    path = os.path.join(os.path.dirname(__file__), "..", "Tests", "ComposeProfileClaimKitTests", "ParityFixture.swift")
    open(path, "w").write("\n".join(lines))

if __name__ == "__main__":
    main()
