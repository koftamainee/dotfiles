import base64
import json
import os
import subprocess
import sys


def emacs_directory():
    expression = """(with-current-buffer (window-buffer (selected-window))
      (if (file-remote-p default-directory)
          nil
        (base64-encode-string (encode-coding-string default-directory 'utf-8-unix) t)))"""
    try:
        result = subprocess.run(
            ["emacsclient", "--eval", expression],
            check=True, capture_output=True, text=True, timeout=3,
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError) as error:
        raise ValueError("Could not get the current directory from Emacs") from error
    if result == "nil":
        raise ValueError("The current Emacs directory is remote")
    return base64.b64decode(json.loads(result), validate=True).decode("utf-8")


def list_directory(path):
    path = os.path.abspath(path)
    parent = os.path.dirname(path)
    entries = []
    with os.scandir(path) as directory:
        for entry in directory:
            try:
                is_directory = entry.is_dir()
            except OSError:
                is_directory = False
            entries.append({"name": entry.name, "path": entry.path, "directory": is_directory})
    return {"path": path, "parent": parent if parent != path else "", "entries": entries}


if __name__ == "__main__":
    try:
        print(json.dumps(list_directory(sys.argv[1] if len(sys.argv) > 1 else emacs_directory())))
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
