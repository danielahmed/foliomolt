# Third-party notices

Page Foundry is an independent macOS frontend for IBM Granite Docling. It is not affiliated with or endorsed by IBM, the Docling project, Apple, or Hugging Face. Product names identify the technology used.

## Model

IBM Granite Docling V2 2B MLX, 8-bit. Publisher and upstream source [IBM Granite on Hugging Face](https://huggingface.co/ibm-granite/granite-docling-v2-2b-mlx/tree/515519298eb1958b1e57518b653c60a8d898e4d8). License [Apache License, Version 2.0](https://www.apache.org/licenses/LICENSE-2.0). A copy is included in this directory. Setup retrieves the original checkpoint files from IBM’s repository. It does not modify the weights.

## Downloaded engine packages

The installer contains Page Foundry and these documents. First-run setup downloads packages from PyPI into a user-owned Python environment, where installed distributions carry their own metadata and license files. The copies here document the direct dependencies verified on the development Mac.

| Package | Tested version | License |
| --- | --- | --- |
| MLX | 0.32.5 | MIT |
| MLX-VLM | 0.8.1 | MIT |
| Docling Core | 2.109.0 | MIT |
| pypdfium2 | 5.15.2 | BSD-3-Clause or Apache-2.0 for bindings, with separate PDFium and bundled-code notices |
| Pillow | 13.0.0 | MIT-CMU with bundled dependency terms in the upstream license file |
| markdown-it-py | 4.3.0 | MIT |
| huggingface-hub | 2.5.0 | Apache-2.0 |

Python is installed separately from Python.org or Homebrew. The Python.org distribution includes the [Python Software Foundation license and bundled terms](https://docs.python.org/3.14/license.html). Transitive packages may change when resolved on the recipient’s Mac. For any future release that bundles or mirrors Python, model files, or dependency wheels, inventory the actual files, preserve upstream copyright and license notices, include any applicable NOTICE files and required bundled-library terms, and mark any changed upstream files as required. Apache 2.0 section 6 does not grant general trademark rights. These notices do not set the license for the Page Foundry frontend.
