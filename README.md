# Triquid Notes

A native [Trilium Notes](https://github.com/TriliumNext/Trilium) client for iPhone, iPhone Duo, iPad and Mac.
This is the source code of **version 1.7 (build 167)**, the version on the App Store.

Triquid Notes is a fork of [Trinote](https://github.com/StephenArg/Trinote) by StephenArg. Many names in the code
still say "Trinote" for that reason. Trinote's own README is kept in [README-Trinote.md](README-Trinote.md); parts of
it describe Trinote and not this app.

## Build

You need Xcode with the iOS 27 SDK and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
open Trinote.xcodeproj
```

Choose the **Trinote** scheme. The simulator needs no signing. To run on your own device, set your own development
team, bundle identifiers and App Group in `project.yml`, the entitlements files and
`TrinoteShared/SharedImportConstants.swift`.

The canvas and spreadsheet editors are included ready-built. Their sources are in
`Trinote/Resources/canvas-editor-build` and `Trinote/Resources/univer-editor-build`; run `npm ci` there first if you
want to rebuild them.

## What is not included

Store artwork, design files, planning notes and `node_modules` are left out. The app's source code is unchanged.

## License

[Mozilla Public License 2.0](LICENSE), the same as Trinote. Bundled third-party components keep their own licenses.

Triquid Notes is an independent app. It is not affiliated with or endorsed by the Trilium or TriliumNext projects.
