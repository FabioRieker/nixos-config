"""forge-corners: hot corners.

Rest the pointer in the top-left corner for a moment to see every window
(hyprshell's overview), in the bottom-right one to lock the screen. Nothing
happens in fullscreen or game mode, or when ~/.config/forge/hotcorners says
"off" (the control centre switch).
"""
import json
import os
import socket
import subprocess
import time

DWELL = 0.30  # seconds in the corner before it fires
EDGE = 2  # pixels that count as the corner
runtime = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
POLL = 0.15  # seconds between cursor checks
sock_path = ""


def find_socket():
    """The running Hyprland's socket; re-read after a compositor restart."""
    global sock_path
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    path = f"{runtime}/hypr/{sig}/.socket.sock"
    if not (sig and os.path.exists(path)):
        try:
            base = f"{runtime}/hypr"
            dirs = [d for d in os.listdir(base) if os.path.exists(f"{base}/{d}/.socket.sock")]
            dirs.sort(key=lambda d: os.path.getmtime(f"{base}/{d}"))
            path = f"{base}/{dirs[-1]}/.socket.sock" if dirs else path
        except OSError:
            pass
    sock_path = path


flag = os.path.expanduser("~/.config/forge/hotcorners")
game = f"{runtime}/forge/gamemode"


def ask(cmd):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(1)
        s.connect(sock_path)
        s.sendall(cmd.encode())
        data = b""
        while chunk := s.recv(65536):
            data += chunk
    return json.loads(data or b"null")


def enabled():
    try:
        with open(flag) as f:
            return f.read().strip() != "off"
    except OSError:
        return True


def corner(x, y, monitors):
    for m in monitors:
        sc = m.get("scale", 1) or 1
        w, h = m["width"] / sc, m["height"] / sc
        if m.get("transform", 0) % 2:
            w, h = h, w
        mx, my = m["x"], m["y"]
        if mx <= x < mx + w and my <= y < my + h:
            if x <= mx + EDGE and y <= my + EDGE:
                return "top-left"
            if x >= mx + w - 1 - EDGE and y >= my + h - 1 - EDGE:
                return "bottom-right"
    return None


def fire(which):
    if which == "top-left":
        subprocess.Popen(["forge-switcher", "overview"])
    elif which == "bottom-right":
        subprocess.Popen(["loginctl", "lock-session"])


def main():
    monitors, refreshed = [], 0
    inside, since, done = None, 0.0, False
    find_socket()
    while True:
        time.sleep(POLL)
        # Nothing to do in game mode or with the corners off: no requests,
        # just a slower look at the flags.
        if os.path.exists(game) or not enabled():
            inside = None
            time.sleep(1)
            continue
        try:
            if time.time() - refreshed > 10:
                monitors, refreshed = ask("j/monitors"), time.time()
            pos = ask("j/cursorpos")
        except (OSError, ValueError):
            time.sleep(2)
            find_socket()
            continue
        c = corner(pos["x"], pos["y"], monitors)
        if c != inside:
            inside, since, done = c, time.time(), False
            continue
        if c and not done and time.time() - since >= DWELL:
            done = True
            try:
                if (ask("j/activewindow") or {}).get("fullscreen", 0):
                    continue
            except (OSError, ValueError):
                pass
            fire(c)


if __name__ == "__main__":
    main()
