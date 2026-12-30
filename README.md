# FrameBatch

Native macOS 14+ application for converting PNG product photos into two solid-background JPEGs. The entire interface uses SwiftUI. No storyboard, third-party dependencies, network connectivity, or generative AI is used.

## Build and run

1. Open `FrameBatch.xcodeproj` in Xcode (15 or newer).
2. Select the shared **FrameBatch** scheme and **My Mac** as the destination.
3. Press Cmd-R to build and run. The app has App Sandbox enabled, with read/write access limited to user-selected locations. For distribution, configure the appropriate signing and submission or notarization.

## Sandboxed folder access

FrameBatch uses native macOS open panels for source and destination folders. The sandbox grants access to each selected folder and its descendants. The grant stays active across background scans, previews and exports, and is released when no longer needed. Folder access is not persisted between launches; select the folders again as needed. No broad file-system or network entitlements are required.

## Use

1. In the **Source folder** group, select **Choose Folder…**.
2. Enable **Include subfolders** to scan recursively; otherwise only the selected folder is scanned.
3. In the **JPEG output** group, adjust the **Big** and **Small** widths and filename prefixes on the main window. They default to 2133 px / `big_` and 708 px / `small_`. In **Image processing**, set the canvas **Aspect ratio** using two steppers or by typing positive whole numbers (16:9 by default); use **Reset to 16:9** to restore the default. The selected ratio applies to both outputs. Use the native **Background color** picker to choose an opaque color (white by default); **Reset to White** restores the default. The color panel opens centered on the app’s display. Set the **Opacity threshold** slider (2% by default, range 0–20% in 1% increments) to ignore faint pixels when detecting vertical margins; 0% preserves the original strict alpha behavior. Valid changes are saved in macOS app preferences and restored at launch. Widths must be 16–16,384 px; prefixes may be blank or contain up to 64 ASCII letters, digits, hyphens, and underscores, and must differ (case-insensitively).
4. Select a PNG in the source list to preview the actual encoded `big_` JPEG. Its source size and vertical trim are displayed below the preview.
5. Select **Export JPGs**, then choose a destination folder (or create a new one). Both JPEGs are written to the destination, preserving the source-relative subfolder structure. To continue exporting alongside the original files, choose the source folder itself. Canceling the chooser changes no files.
6. Existing JPEGs are skipped by default. If only the small output is missing, it will be generated from the existing big JPEG. Enable **Replace existing JPEGs** to regenerate both outputs, and confirm before proceeding.
7. Use **Stop** to finish the current file and then halt the batch. Per-file status and final output counts are displayed.

## Image processing

- PNGs are decoded using Image I/O. Rows containing only pixels at or below the selected opacity threshold are removed from the upper and lower edges. The default of 2% ignores alpha values 0–5 out of 255. The setting only affects crop detection; pixels within the retained rows are unchanged. At 0%, only fully transparent rows are removed. If no pixels exceed the threshold, the original image bounds are retained. Horizontal framing is preserved.
- The trimmed image is proportionally fitted and centered on an sRGB canvas with the selected aspect ratio (16:9 by default) filled with the selected background color (white by default). Big copies are capped at the configured width and its corresponding rounded height (2133 × 1200 by default); smaller sources are not upscaled. The integer-sized maximum canvas approximates the selected ratio.
- Small copies are created from the encoded big JPEG at the configured small width (708 px by default), preserving its aspect ratio (typically 708 × 398).
- Both copies are encoded as JPEG at 95% quality. For example, `Example_Product Photo.PNG` becomes `big_example-product-photo.jpg` and `small_example-product-photo.jpg`.
- Originals are never modified. Hidden files, package contents and symbolic-link PNGs are excluded, and filename collisions from normalization are reported instead of overwritten.
- Preview and export share the same image pipeline.

## Source organization

Each top-level struct, class, and enum lives in its own Swift file. Types internal to a parent object may remain in the parent file. The project follows an MVVM folder structure, mirrored in Xcode groups:

- `App/`: SwiftUI application entry point
- `Models/`: settings, row data, output paths and conversion results
- `Views/`: SwiftUI user interface
- `ViewModels/`: observable presentation state and batch orchestration
- `Services/`: image-processing pipeline and its error type
- `Resources/`: application assets
- `Tests/`: standalone pipeline smoke test

## Smoke test

From the project directory, run:

```sh
swiftc -O FrameBatch/Services/*.swift FrameBatch/Models/*.swift Tests/PipelineSmokeTest.swift -o /tmp/framebatch-smoke
/tmp/framebatch-smoke
```

The test creates a temporary synthetic PNG (not a user image), checks scan scope, destination folder mapping, vertical trimming and opacity thresholds, default and custom image dimensions, output names, preview/export parity, existing-output handling, settings persistence, background colors, custom aspect ratios, collision safety, and original preservation, then removes its temporary folder.
