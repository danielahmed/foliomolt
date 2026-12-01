# Page Foundry

Turn PDFs and images into Markdown on an Apple silicon Mac with IBM Granite Docling V2 2B MLX (8-bit). Drop in a document, preview the result, then copy or save the Markdown. Your documents stay on your Mac.

## Build and run

1. Use macOS 14 or later on an Apple silicon Mac. Install Xcode or its command-line tools and [Python 3.14](https://www.python.org/downloads/macos/).
2. From the repository root, run `bash Source/build.sh`, then open `Page Foundry.app`.
3. In the app, select **Set Up Local Engine…** or **Choose Engine Location…** to use an external drive. Allow at least 8 GB for initial setup. Setup downloads dependencies from PyPI and the model from IBM’s Hugging Face repository. Conversion runs offline after setup.

Supported inputs include PDF, PNG, JPEG, TIFF, WebP, and BMP. PDFs and multi-frame TIFFs are processed page by page.

The current version has been tested with the cached model on an M4 Mac. A fresh setup on a second Mac is pending. See [release instructions](RELEASING.md) for packaging and [third-party notices](Source/Licenses/Third-Party-Notices.md) for the engine and model terms.

The original frontend and setup code are [MIT licensed](LICENSE).
