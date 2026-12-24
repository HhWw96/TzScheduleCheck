"""Run checks on the candidate checkout. First failure stops the pipeline."""
import subprocess
import sys
from build import ROOT, moon_path, tool_environment

def main():
    moon = moon_path(None)
    env = tool_environment(moon)
    checks = [
        [moon, "fmt", "--check"],
        [moon, "check", "--target", "js", "--deny-warn"],
        [moon, "test", "--target", "js", "--frozen"],
        [sys.executable, "scripts/build.py", "--moon", moon, "--frozen"],
        [sys.executable, "scripts/verify.py"],
        [sys.executable, "scripts/consumer_check.py", "--candidate", "--moon", moon],
    ]
    for command in checks:
        subprocess.run(command, cwd=ROOT, env=env, check=True, timeout=240)

if __name__ == "__main__":
    main()
