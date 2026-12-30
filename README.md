# FrameBatch

Native macOS 14+ application for converting PNG product photos into two white-background JPEGs. The entire interface uses SwiftUI. No storyboard, third-party dependencies, network connectivity, or generative AI is used.

## Build and run

1. Open `FrameBatch.xcodeproj` in Xcode (15 or newer).
2. Select the shared **FrameBatch** scheme and **My Mac** as the destination.
3. Press Cmd-R to build and run. The default configuration uses local signing and no App Sandbox entitlement. For distribution outside your own computer, configure the appropriate signing and notarization.

## Use

1. Select **Choose Folder…**.
2. Enable **Include subfolders** to scan recursively; otherwise only the selected folder is scanned.
3. Select a PNG in the source list to preview the actual encoded `big_` JPEG. Its source size and vertical trim are displayed below the preview.
4. Select **Export JPGs**, then choose a destination folder (or create a new one). Both JPEGs are written to the destination, preserving the source-relative subfolder structure. To continue exporting alongside the original files, choose the source folder itself. Canceling the chooser changes no files.
5. Existing JPEGs are skipped by default. If only the small output is missing, it will be generated from the existing big JPEG. Enable **Replace existing JPEGs** to regenerate both outputs, and confirm before proceeding.
6. Use **Stop** to finish the current file and then halt the batch. Per-file status and final output counts are displayed.

## Image processing

- PNGs are decoded using Image I/O. Fully transparent rows are removed from the upper and lower edges using the alpha channel, preserving the original horizontal framing and visible pixels (including transparent shadows with nonzero alpha).
- The trimmed image is proportionally fitted and centered on a white sRGB 16:9 canvas. Big copies are capped at 2133 × 1200; smaller sources are not upscaled. The integer-sized maximum canvas approximates 16:9.
- Small copies are created from the encoded big JPEG at exactly 708 px wide, preserving its aspect ratio (typically 708 × 398).
- Both copies are encoded as JPEG at 95% quality. For example, `Example_Product Photo.PNG` becomes `big_example-product-photo.jpg` and `small_example-product-photo.jpg`.
- Originals are never modified. Hidden files, package contents and symbolic-link PNGs are excluded, and filename collisions from normalization are reported instead of overwritten.
- Preview and export share the same image pipeline.

## Smoke test

From the project directory, run:

```sh
swiftc -O FrameBatch/ImagePipeline.swift Tests/PipelineSmokeTest.swift -o /tmp/framebatch-smoke
/tmp/framebatch-smoke
```

The test creates a temporary synthetic PNG (not a user image), checks scan scope, destination folder mapping, vertical trimming, both image dimensions, output names, preview/export parity, existing-output handling, and original preservation, then removes its temporary folder.
