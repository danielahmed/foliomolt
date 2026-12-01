"""Install the local engine in user-selected storage, without elevated privileges."""
from collections import deque
import contextlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import textwrap

MODEL = "ibm-granite/granite-docling-v2-2b-mlx"
REVISION = "515519298eb1958b1e57518b653c60a8d898e4d8"
protocol = sys.stdout


def emit(kind, **values):
    print(json.dumps({"kind": kind, **values}), file=protocol, flush=True)


def run(command, env):
    output = deque(maxlen=12)
    with subprocess.Popen(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, errors="replace") as child:
        for line in child.stdout:
            output.append(line.strip())
        if child.wait():
            raise RuntimeError("\n".join(output) or "Engine setup stopped unexpectedly.")


def setup(root):
    root.mkdir(parents=True, exist_ok=True)
    if shutil.disk_usage(root).free < 8 * 1024**3 and not (root / "engine-ready").exists():
        raise RuntimeError("Choose a drive with at least 8 GB available to set up the engine.")
    cache = root / "cache"
    temp = cache / "tmp"
    temp.mkdir(parents=True, exist_ok=True)
    (root / "output").mkdir(exist_ok=True)
    env = os.environ.copy()
    for variable in ("HF_HUB_OFFLINE", "TRANSFORMERS_OFFLINE", "PYTHONHOME", "PYTHONPATH",
                     "PIP_INDEX_URL", "PIP_EXTRA_INDEX_URL", "PIP_FIND_LINKS", "PIP_TRUSTED_HOST"):
        env.pop(variable, None)
    env.update(
        HF_ENDPOINT="https://huggingface.co", HF_HOME=str(root / "models"),
        HF_HUB_CACHE=str(root / "models/hub"), HF_XET_CACHE=str(root / "models/xet"),
        HF_HUB_DISABLE_TELEMETRY="1", HF_HUB_DISABLE_IMPLICIT_TOKEN="1",
        XDG_CACHE_HOME=str(cache), TMPDIR=str(temp), PIP_CACHE_DIR=str(cache / "pip"),
        PIP_CONFIG_FILE=os.devnull, PIP_DISABLE_PIP_VERSION_CHECK="1",
        PYTHONDONTWRITEBYTECODE="1",
    )
    python = root / ".venv/bin/python"
    emit("status", message="Preparing the isolated Python environment…")
    if not python.is_file():
        run([sys.executable, "-I", "-m", "venv", str(root / ".venv")], env)
    emit("status", message="Installing engine dependencies from PyPI…")
    requirements = Path(__file__).with_name("requirements.txt")
    run([str(python), "-m", "pip", "install", "--only-binary=:all:",
         "--index-url", "https://pypi.org/simple", "-r", str(requirements)], env)
    emit("status", message="Downloading IBM’s 8-bit model from Hugging Face…")
    run([str(python), "-c", textwrap.dedent(f"""
        from huggingface_hub import snapshot_download
        snapshot_download({MODEL!r}, revision={REVISION!r},
                          allow_patterns=["*.json", "*.jinja", "*.safetensors", "README.md",
                                          "LICENSE*", "NOTICE*"],
                          ignore_patterns=["mtp/*", "assets/*"])
    """)], env)
    emit("status", message="Checking Apple GPU and DocLang support…")
    run([str(python), "-c",
         "import mlx.core as mx; mx.eval(mx.array([1]) + 1); "
         "from mlx_vlm import load; "
         "from docling_core.transforms.deserializer.doclang import DocLangDocDeserializer"], env)
    (root / "engine-ready").write_text(REVISION + "\n")
    emit("installed")


if __name__ == "__main__":
    try:
        with contextlib.redirect_stdout(sys.stderr):
            setup(Path(sys.argv[1]))
    except Exception as error:
        emit("error", message=str(error))
        sys.exit(1)
