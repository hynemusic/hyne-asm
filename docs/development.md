# Development

- **Mac:** Swift package (macOS 13+, Swift 6) in `Sources/` and `Tests/`.
- **Windows:** .NET 8 in `windows/`: `HyneAsm.Core` (the logic, plain `net8.0`) and `HyneAsm.App` (WPF).
- **Shared:** the Python Live script in `bridge/ASMbridge`, and `spec/fixtures`: test cases both `swift test` and
  `dotnet test` run, so the two apps behave the same. The Swift app is the reference (`spec/record-fixtures.sh`
  records its answers). See [parity.md](parity.md) for every feature on both platforms.

## Tests

```bash
swift test
dotnet test windows/HyneAsm.sln
python3 -m unittest discover -s bridge/tests
HM_LIVE_TEST=1 swift test --filter LiveIntegrationTests   # needs Live running with ASMbridge selected
```

## Build & install from source (Mac)

The app needs a stable code signature, otherwise macOS drops the Accessibility permission after every build. Any
code-signing identity in your keychain works, for example a free "Apple Development" certificate from Xcode
(Settings → Accounts → Manage Certificates) or a self-signed one. `security find-identity -p codesigning` lists them.

```bash
HM_SIGN_IDENTITY="<your identity name>" scripts/build-app.sh --install
```

Then in the HYNE ASM menu bar menu → "Install Live Script …", restart Live, and select "ASMbridge" as the control
surface (Input/Output: None).

## Build from source (Windows)

Needs the .NET 8 SDK. The app compiles on macOS and Linux too, but only runs on Windows. It uses the .NET Desktop
Runtime installed on the PC, so the exe stays small (2.5 MB, precompiled for a fast start); `windows/installer/HyneAsm.iss` (Inno Setup) wraps it in the
setup, which adds the runtime when it's missing.

```bash
dotnet publish windows/HyneAsm.App/HyneAsm.App.csproj -c Release -r win-x64 --self-contained false -p:PublishSingleFile=true -o publish
```

Every pull request also builds the setup as a downloadable test build (Actions → the run → Artifacts).

## Releases

- **Mac:** pushing a tag `vX.Y.Z` runs `.github/workflows/release.yml`: it tests, builds with `HM_VERSION=X.Y.Z`, signs
  with the project's "HYNE ASM" certificate (stored as repository secrets), checks tag, version, certificate
  fingerprint and architectures with `scripts/verify-release.sh`, packages a DMG with `scripts/make-dmg.sh` and
  publishes it with its SHA-256 checksum on the Releases page.
- **Windows:** pushing a tag `win-vX.Y.Z` runs `.github/workflows/release-windows.yml`: it tests, builds
  `HYNE ASM.exe` with that version, wraps it in `HYNE-ASM-Windows-Setup-X.Y.Z.exe` and publishes it with its SHA-256
  checksum, then points the README's Windows links at the
  new release. Windows releases are never marked "latest", so the README's Mac download link
  keeps pointing at the Mac app.
