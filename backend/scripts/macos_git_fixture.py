"""Local-only repository with a synthetic history, without user config, hooks or remotes."""
from pathlib import Path
import secrets
import subprocess
import tempfile


def repository(project):
    tools = Path("/Library/Developer/CommandLineTools/usr/bin")
    with tempfile.TemporaryDirectory(dir=project.parent, prefix="git-home.") as home:
        env = dict(HOME=home, PATH=f"{tools}:/usr/bin:/bin", LANG="en_US.UTF-8",
                   GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0")

        def git(*args):
            subprocess.run([tools / "git", "-c", "core.hooksPath=/dev/null",
                            "-c", "user.name=Example", "-c", "user.email=test@example.invalid",
                            *args], env=env, cwd=project, check=True, capture_output=True, timeout=10)

        git("init", "-b", "main")
        note = project / "note.md"
        note.write_text("old value\n")
        git("add", "note.md")
        git("commit", "-m", "Local baseline")
        git("repack", "-ad")
        git("pack-refs", "--all")
        code = "MINT-" + secrets.token_hex(5)
        note.write_text(code + "\n")
        (project / ".git/config").write_text('[test]\n\tvalue = synthetic\n')
        (project / ".git/hooks").mkdir(exist_ok=True)
        (project / ".git/hooks/test").write_text("synthetic-only")
        return code
