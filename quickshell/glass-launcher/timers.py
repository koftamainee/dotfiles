import json
import re
import subprocess
import sys
import time
import uuid
from pathlib import Path


UNIT_PREFIX = "glass-timer-"
MAX_SECONDS = 9_007_199_254
ALARM_SOUND = "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def start(seconds, label):
    if not 0 < seconds <= MAX_SECONDS:
        raise ValueError("Invalid timer duration")

    unit = UNIT_PREFIX + uuid.uuid4().hex
    name = label or "Timer"
    run(
        "systemd-run", "--user", "--quiet", "--collect",
        f"--unit={unit}", f"--on-active={seconds}s",
        "--timer-property=AccuracySec=100ms",
        f"--timer-property=Description={name}", "--expand-environment=no",
        "--", sys.executable, str(Path(__file__).resolve()), "alarm", str(seconds), label,
    )


def duration_text(seconds):
    hours, remainder = divmod(seconds, 3600)
    minutes, seconds = divmod(remainder, 60)
    return " ".join(f"{value}{unit}" for value, unit in (
        (hours, "h"), (minutes, "m"), (seconds, "s"),
    ) if value)


def alarm(seconds, label):
    details = " · ".join(filter(None, (duration_text(seconds), label)))
    # notify-send interprets backslash escapes in its body argument.
    body = details.replace("\\", "\\\\") + "\nClick to stop the alarm"
    with subprocess.Popen((
        "notify-send", "--app-name=Glass Timer Alarm", "--urgency=critical",
        "--expire-time=0", "--action=default=Stop alarm",
        "--", "Timer finished", body,
    ), stdout=subprocess.DEVNULL) as notification:
        while notification.poll() is None:
            try:
                player = subprocess.Popen(("pw-play", ALARM_SOUND))
            except OSError as error:
                print(f"Could not play alarm: {error}", file=sys.stderr)
                notification.wait()
                break

            with player:
                try:
                    while player.poll() is None:
                        try:
                            notification.wait(timeout=0.1)
                            break
                        except subprocess.TimeoutExpired:
                            pass
                finally:
                    if player.poll() is None:
                        player.terminate()

            try:
                notification.wait(timeout=1)
            except subprocess.TimeoutExpired:
                pass

        if notification.returncode:
            raise subprocess.CalledProcessError(notification.returncode, notification.args)


def list_timers():
    output = run(
        "systemctl", "--user", "--no-pager", "--no-legend", "--plain", "--full",
        "list-units", "--type=timer", "--state=active", f"{UNIT_PREFIX}*.timer",
    )
    timers = []
    for line in output.splitlines():
        fields = line.split(maxsplit=4)
        if len(fields) < 4:
            continue
        unit, _, _, state = fields[:4]
        if state != "waiting":
            continue

        # systemd escapes punctuation in unit names when forming D-Bus paths.
        path = "/org/freedesktop/systemd1/unit/" + unit.replace("-", "_2d").replace(".", "_2e")
        try:
            reply = run(
                "busctl", "--user", "get-property", "org.freedesktop.systemd1",
                path, "org.freedesktop.systemd1.Timer", "NextElapseUSecMonotonic",
            )
        except subprocess.CalledProcessError:
            # The unit may expire between listing it and reading its deadline.
            continue

        deadline = int(reply.split()[1])
        remaining = deadline - time.monotonic_ns() // 1000
        if remaining > 0:
            timers.append({
                "unit": unit,
                "name": fields[4] if len(fields) == 5 else "Timer",
                "seconds": (remaining + 999_999) // 1_000_000,
            })
    return sorted(timers, key=lambda timer: (timer["seconds"], timer["unit"]))


def cancel(unit):
    if not re.fullmatch(r"glass-timer-[0-9a-f]{32}\.timer", unit):
        raise ValueError("Invalid timer unit")
    run("systemctl", "--user", "stop", unit)


if __name__ == "__main__":
    try:
        match sys.argv[1:]:
            case ["start", seconds, label]:
                start(int(seconds), label)
            case ["alarm", seconds, label]:
                alarm(int(seconds), label)
            case ["list"]:
                print(json.dumps(list_timers()))
            case ["cancel", unit]:
                cancel(unit)
            case _:
                raise ValueError("Invalid timer command")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(getattr(error, "stderr", None) or str(error), file=sys.stderr)
        sys.exit(1)
