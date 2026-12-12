"""Exercise two real Factorio clients against the isolated base test save."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


def wait_for(log, token, process, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if token in log.read_text(errors="replace"):
            return
        if process.poll() is not None:
            break
        time.sleep(0.25)
    raise RuntimeError(f"Missing {token!r} in {log}\n{log.read_text(errors='replace')[-4500:]}")


def verify(log, marker):
    lines = [line for line in log.read_text(errors="replace").splitlines()
             if line.startswith(("PASS ", "FAIL "))]
    print("\n".join(lines), flush=True)
    if marker not in log.read_text(errors="replace").splitlines() or any(line.startswith("FAIL ") for line in lines):
        raise RuntimeError(f"Failed checks or no completion marker in {log}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path, help="base directory from a KEEP=1 tools/run_tests.sh run")
    parser.add_argument("factorio", type=Path)
    parser.add_argument("--port", default=34486, type=int)
    args = parser.parse_args()
    base = args.base.resolve()
    mod_directory = base / "mods"
    server_dir = Path(tempfile.mkdtemp(prefix="multiplayer.", dir=base))
    print(f"Client test logs in {server_dir}", flush=True)
    processes = []

    def launch(name, options, graphics=False):
        run = server_dir / name
        write_data = run / "write"
        write_data.mkdir(parents=True)
        mods = run / "mods"
        shutil.copytree(mod_directory, mods)
        config = run / "config.ini"
        config.write_text(f"[path]\nread-data=__PATH__system-read-data__\nwrite-data={write_data}\n")
        if graphics:
            (write_data / "player-data.json").write_text(json.dumps({"last-used-username": name}))
        log = run / "run.log"
        env = os.environ.copy()
        if graphics:
            env.update(SDL_VIDEODRIVER="x11", LIBGL_ALWAYS_SOFTWARE="1")
        with log.open("w") as output:
            process = subprocess.Popen(
                [str(args.factorio), "-c", str(config), "--mod-directory", str(mods), *map(str, options)],
                stdin=subprocess.PIPE, stdout=output, stderr=subprocess.STDOUT, env=env)
        processes.append(process)
        return process, log, write_data

    settings = server_dir / "server-settings.json"
    settings.write_text(json.dumps({
        "name": "Train Path Check local test",
        "visibility": {"public": False, "lan": False},
        "require_user_verification": False,
        "auto_pause": False
    }))
    address = f"127.0.0.1:{args.port}"
    try:
        server, log, write_data = launch("server", [
            "--start-server", base / "test.zip", "--server-settings", settings, "--bind", address
        ])
        wait_for(log, "InGame", server, 30)
        for name in ("RouteTestOne", "RouteTestTwo"):
            launch(name, ["--mp-connect", address, "--window-size", "960x540", "--disable-audio",
                          "--force-graphics-preset", "very-low"], graphics=True)
            wait_for(log, f"{name} joined the game", server, 60)
        wait_for(log, "COMPLETE route-multiplayer", server, 15)
        verify(log, "COMPLETE route-multiplayer")

        save = write_data / "saves" / "route-multiplayer-panel.zip"
        deadline = time.monotonic() + 15
        while not save.exists() and time.monotonic() < deadline:
            time.sleep(0.25)
        if not save.exists():
            raise RuntimeError(f"Server save missing at {save}")
        reload, reload_log, _ = launch("reload", [
            "--benchmark", save, "--benchmark-ticks", "10", "--benchmark-runs", "1"
        ])
        if reload.wait(timeout=30):
            raise RuntimeError(reload_log.read_text(errors="replace"))
        verify(reload_log, "COMPLETE route-reload")
    finally:
        for process in reversed(processes):
            if process.poll() is None:
                process.terminate()
        for process in reversed(processes):
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()


if __name__ == "__main__":
    main()
