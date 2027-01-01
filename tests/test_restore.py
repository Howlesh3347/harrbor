"""The restore tool must bring back all that is backed up, ask in a way anyone can
follow, never keep a password and never let a trial near the real thing.

The whole restore is tried on real machines by .github/workflows/restore.yml.
"""

import os
import pty
import re
import select
import signal
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "server/restore/restore.sh"
text = SCRIPT.read_text()
backup = (ROOT / "server/backups/nightly-backup.sh").read_text()

# Whatever gets added to the backup must be put back too.
paths = re.findall(r"^  (/\S+?)(?: \\|; do)$", backup[backup.index("for item in") :], re.M)
assert len(paths) > 20
for path in paths:
    if path.startswith("/opt/harrbor/"):
        continue  # the whole folder is put back
    words = [Path(path).name, re.sub(r"(rclone-|nextcloud-work-|harrbor-mcp).*?(\.\w+)?$", r"\1*\2", Path(path).name)]
    assert path.startswith("/mnt/") or any(w in text for w in words), f"{path} is backed up but not restored"
for dump in re.findall(r'\$STAGE_DIR/([\w.-]+\.(?:sql|db|txt))"', backup):
    assert dump in text, f"{dump} is backed up but not restored"

trial = text[text.index("fetch_backup()") : text.index("adopt()")].split("else")[0]
for kept_out in ("/home/ubuntu/.config", "/etc", "$HOME_DIR/cloudflared", "$HOME_DIR/direct", "$HOME_DIR/backups"):
    assert f"--exclude {kept_out}" in trial or f'--exclude "{kept_out}"' in trial, f"a trial would unpack {kept_out}"

starter = (ROOT / "server/restore/Restore Harrbor.cmd").read_bytes()
assert starter.count(b"\n") == starter.count(b"\r\n"), "Windows needs its own line ends"
assert starter.isascii()
labels = set(re.findall(rb"^:(\w+)\r", starter, re.M))
assert {g for g in re.findall(rb"goto (\w+)", starter)} <= labels


def talk(folder: Path, body: str, answers: list[tuple[str, str]]) -> str:
    """Runs a part of the script at a terminal and types the answers."""
    tools = folder / "bin"
    tools.mkdir()
    fakes = {
        # The Storage Box knows the key once the right name and password were given.
        "sftp": f'cat >/dev/null; [ -e {folder}/known ] && [[ "$*" == *u123456@* ]]',
        "ssh": f'printf "password: " >/dev/tty; read -r -s p </dev/tty; cat >/dev/null; [ "$p" = box-pass ] && touch {folder}/known',
        "ssh-keygen": f"touch {folder}/state/key {folder}/state/key.pub",
        "restic": 'if [ "$RESTIC_PASSWORD" != right-pass ]; then echo "Fatal: wrong password or no key found" >&2; exit 1; fi\n'
        'echo \'[{"short_id":"old1","time":"2026-12-31T03:00:00Z"},{"short_id":"new1","time":"2027-01-01T03:00:00Z"}]\'',
    }
    for name, code in fakes.items():
        (tools / name).write_text(f"#!/bin/bash\n{code}\n")
        (tools / name).chmod(0o755)
    functions = text[: text.index('if [ "${1:-}" = view ]')]
    functions = functions.replace("STATE=/var/lib/harrbor-restore", f"STATE={folder}/state").replace("LOG=/var/log/harrbor-restore.log", f"LOG={folder}/log")
    (folder / "part.sh").write_text(functions + f"\nmkdir -p $STATE/done\n{body}\n")
    pid, terminal = pty.fork()
    if pid == 0:
        os.environ["PATH"] = f"{tools}:{os.environ['PATH']}"
        os.execvp("bash", ["bash", str(folder / "part.sh")])
    said, seen, end = "", 0, time.time() + 30
    while time.time() < end:
        if not select.select([terminal], [], [], 1)[0]:
            continue
        try:
            said += os.read(terminal, 4096).decode()
        except OSError:
            break
        if answers and answers[0][0] in said[seen:]:
            seen = len(said)
            os.write(terminal, (answers.pop(0)[1] + "\n").encode())
    else:
        os.kill(pid, signal.SIGKILL)
    os.waitpid(pid, 0)
    assert not answers, f"never asked: {answers}\n{said}"
    return said


with tempfile.TemporaryDirectory() as name:
    folder = Path(name)
    said = talk(
        folder,
        'choose_mode; open_storage; open_backup; echo "REPO $RESTIC_REPOSITORY"; echo "OPTIONS ${RESTIC_OPTIONS[*]}"',
        [
            ("Type 1 or 2:", "3"),
            ("Type 1 or 2:", "1"),
            ("Storage Box name:", "my box"),
            ("Storage Box name:", "u123456"),
            ("password: ", "wrong"),
            ("Storage Box name:", "u123456"),
            ("password: ", "box-pass"),
            ("Backup password:", "nope"),
            ("Backup password:", "right-pass"),
            ("or type a number:", ""),
        ],
    )
    assert "That is not the right password." in said and "did not open the Storage Box" in said
    assert "REPO sftp://u123456@u123456.your-storagebox.de:23/harrbor-backups" in said
    assert "--no-lock" in said, "a trial may leave nothing in the real backup"
    assert (folder / "state/snapshot").read_text().strip() == "new1", "Enter takes the newest"
    kept = " ".join(p.read_text(errors="replace") for p in [*(folder / "state").rglob("*"), folder / "log"] if p.is_file())
    for secret in ("right-pass", "box-pass"):
        assert secret not in kept and secret not in said, "a password was kept or shown"

subprocess.run(["bash", "-n", str(SCRIPT)], check=True)
print("Restore OK")
