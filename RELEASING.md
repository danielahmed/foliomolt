# Page Foundry for macOS

Page Foundry is an independent document-to-Markdown app for Apple silicon. It uses IBM Granite Docling V2 2B MLX at 8-bit precision. The app supports PDF, PNG, JPEG, TIFF, WebP, and BMP, with a formatted preview and options to copy or save Markdown.

## Install a test copy

1. Use an Apple silicon Mac running macOS 14 or later. Install the native [Python 3.14 macOS package from Python.org](https://www.python.org/downloads/macos/) or install `python@3.14` with Homebrew. Plan for at least 8 GB free at the engine location.
2. Open **Page Foundry.pkg** and install the app into Applications. The included package is an unsigned test build for the development workflow. For recipients, use the signed and notarized package described below.
3. Open **Page Foundry**. Select **Set Up Local Engine…** for your user Library, or **Choose Engine Location…** to place the environment, weights, and caches on a different drive. Keep an external drive connected throughout setup and conversion.
4. Once setup finishes, open or drop a document, then select **Convert to Markdown**. The app reads documents locally. Conversion uses the cached checkpoint and can run offline.

Initial setup contacts PyPI and Hugging Face to download the engine and model. It does not use documents as part of setup. App preferences keep the selected engine path. Each macOS user sets up their own engine. The installer requires the usual macOS authorization for Applications. Engine setup runs under the recipient’s account.

To uninstall, remove **Page Foundry.app** from Applications and remove the engine’s `PageFoundry` folder if you no longer need it. Move any Markdown files you want to retain out of its `output` folder first.

## Build for public distribution

The source bundle includes the macOS frontend, the Python conversion and setup scripts, top-level version pins, the packaging script, and third-party license texts. Apple requires separate Developer ID identities for the app and installer when preparing this distribution for notarization. [Apple’s Developer ID overview](https://developer.apple.com/developer-id/) · [Apple’s packaging instructions](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)

1. Confirm the product name and choose a license or distribution terms for the original frontend and setup code. Replace the development bundle identifier `local.pagefoundry.app` with a stable identifier under your control before shipping.
2. On an Apple silicon Mac with Xcode, use your Apple Developer account’s **Developer ID Application** and **Developer ID Installer** identities. From the extracted source bundle, run the commands below with your identity names and a configured notary credentials profile.
3. Test the staple-verified package on a clean Apple silicon Mac, including the oldest supported macOS, fresh dependency and model setup, offline conversion, external storage, and copy and save. Publish the signed package and the third-party notices together.

```bash
export APP_IDENTITY="Developer ID Application: YOUR LEGAL NAME (TEAMID)"
export INSTALLER_IDENTITY="Developer ID Installer: YOUR LEGAL NAME (TEAMID)"
bash Source/package.sh "$PWD/Page Foundry.pkg"
xcrun notarytool submit "Page Foundry.pkg" --keychain-profile "pagefoundry-notary" --wait
xcrun stapler staple "Page Foundry.pkg"
xcrun stapler validate "Page Foundry.pkg"
spctl --assess --type install --verbose "Page Foundry.pkg"
```

[Apple’s notarization workflow](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

## Licensing and distribution

The checkpoint is published by IBM under Apache 2.0 and downloaded directly from its pinned official repository. The package also includes the license and notice files for the direct engine dependencies verified on the development Mac. Users can open those files from **Engine → Show Third-Party Licenses**. The engine’s downloaded packages retain their installed license metadata. [IBM model card](https://huggingface.co/ibm-granite/granite-docling-v2-2b-mlx) · [Apache 2.0 license](https://www.apache.org/licenses/LICENSE-2.0)

The included third-party terms cover upstream components. The release owner still needs to choose terms for the original frontend, confirm the distribution name, and review the final package and public listing. If you later bundle a Python runtime, wheels, or weights, re-audit the exact payload and carry through its applicable notices and obligations. See **Third-Party-Notices.md** in this folder for attribution and license details.
