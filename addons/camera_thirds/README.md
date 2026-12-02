# Camera Composition Tools

Camera framing guides and alignment tools for the Godot 3D editor. Tested with Godot 4.7.2.

## Install

1. Copy the release archive's `addons/camera_thirds` folder into your Godot project.
2. Open **Project → Project Settings → Plugins** and enable **Camera Composition Tools**.
3. Open the **Grids** menu below the viewport's view controls.

## Features

- Overlay independent rule-of-thirds, center, square, and diagonal guides in the 3D viewport or camera preview.
- Preview aspect ratios from 4:3 to 2.39:1 with adjustable mask opacity.
- Preview the first scene camera, inspect view and optics values, and copy a selected camera's world position.
- Align the editor view to a selected camera or move the camera to the editor view with Undo support. Exit camera preview before moving a scene camera to the viewport.
- Save guide settings across the project or per saved scene. Reset All restores the defaults for both modes.

The addon uses Godot's internal preview controls. Only Godot 4.7.2 has been verified.

## License

MIT. See [LICENSE](LICENSE).
