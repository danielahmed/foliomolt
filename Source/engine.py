"""Local Granite worker. Standard output is a line-delimited JSON protocol."""
import contextlib
import json
import os
from pathlib import Path
import re
import sys
import traceback

MODEL = "ibm-granite/granite-docling-v2-2b-mlx"
ROOT = Path(os.environ.get("GRANITE_ROOT", "/Volumes/Astraea/AI/GraniteDocling"))
os.environ.update(
    HF_HOME=str(ROOT / "models"), HF_HUB_CACHE=str(ROOT / "models/hub"),
    HF_XET_CACHE=str(ROOT / "models/xet"), XDG_CACHE_HOME=str(ROOT / "cache"),
    HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1",
)
protocol = sys.stdout


def emit(kind, **values):
    print(json.dumps({"kind": kind, **values}), file=protocol, flush=True)


def rgb(image):
    from PIL import Image, ImageOps
    image = ImageOps.exif_transpose(image).convert("RGBA")
    image.thumbnail((4096, 4096), Image.Resampling.LANCZOS)
    background = Image.new("RGB", image.size, "white")
    background.paste(image, mask=image.getchannel("A"))
    return background


def convert(source, separator):
    from PIL import Image
    from huggingface_hub import snapshot_download
    from docling_core.transforms.deserializer.doclang import DocLangDocDeserializer
    from mlx_vlm import generate, load
    from mlx_vlm.prompt_utils import apply_chat_template

    try:
        path = Path(snapshot_download(MODEL, revision="515519298eb1958b1e57518b653c60a8d898e4d8",
                                      local_files_only=True))
        config = json.loads((path / "config.json").read_text())
        if config.get("quantization", {}).get("bits") != 8:
            raise ValueError("Expected an 8-bit checkpoint.")
        index = json.loads((path / "model.safetensors.index.json").read_text())
        for filename in set(index["weight_map"].values()):
            if not (path / filename).is_file():
                raise FileNotFoundError(filename)
    except Exception as error:
        raise RuntimeError("The 8-bit model is missing or incomplete. Use Engine → Repair Local Engine.") from error

    output = []
    with contextlib.ExitStack() as stack:
        if source.suffix.lower() == ".pdf":
            from pypdfium2 import PdfDocument
            pdf = PdfDocument(source)
            stack.callback(pdf.close)
            total = len(pdf)

            def read_page(index):
                page = pdf[index]
                try:
                    bitmap = page.render(scale=min(2, 4096 / max(page.get_size())))
                    try:
                        return rgb(bitmap.to_pil())
                    finally:
                        bitmap.close()
                finally:
                    page.close()
        else:
            image = stack.enter_context(Image.open(source))
            total = getattr(image, "n_frames", 1) if image.format == "TIFF" else 1

            def read_page(index):
                image.seek(index)
                return rgb(image)

        if total < 1:
            raise ValueError("The source contains no pages.")
        emit("loading", total=total)
        model, processor = load(str(path), trust_remote_code=False)
        prompt = apply_chat_template(processor, model.config, "<doclang>", num_images=1)
        parser = DocLangDocDeserializer()
        for index in range(total):
            emit("page", page=index + 1, total=total)
            with read_page(index) as page:
                result = generate(model, processor, prompt, image=[page], max_tokens=16384,
                                  temperature=0.0, skip_special_tokens=False)
            match = re.search(r"<doclang>.*?</doclang>", result.text, re.DOTALL)
            if not match:
                raise RuntimeError(f"Page {index + 1} did not return complete DocLang markup.")
            markdown = parser.deserialize_str(match.group()).export_to_markdown().strip()
            output.append(markdown)
    glue = "\n\n---\n\n" if separator else "\n\n"
    from markdown_it import MarkdownIt
    markdown = glue.join(output).strip() + "\n" if any(output) else ""
    html = MarkdownIt("commonmark", {"html": False}).enable("table").render(markdown)
    emit("done", markdown=markdown, html=html, total=total)


if __name__ == "__main__":
    try:
        with contextlib.redirect_stdout(sys.stderr):
            convert(Path(sys.argv[1]), "--page-breaks" in sys.argv[2:])
    except Exception as error:
        traceback.print_exc()
        emit("error", message=str(error))
        sys.exit(1)
