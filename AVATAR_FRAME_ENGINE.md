# Avatar Frame Engine

## Migration plan

1. Keep the existing `user_decoration_items` rows and `profile.frame` values. A frame collection ID remains the ownership and purchase key.
2. Render every avatar through `AvatarFrameWidget`. Existing one-image frames use the legacy fallback values until their collection receives layered metadata.
3. Store the new frame specification inside the collection `style.frame` object. This avoids a destructive schema migration and lets the catalog revision update clients atomically.
4. Upload source assets through the admin content asset API. The API validates transparency, dimensions, animation frame count, and creates a review preview for frame assets.
5. Publish only after the layer references and metadata pass validation. A published frame can be replaced or archived without changing ownership records.

## Metadata contract

```json
{
  "frameId": "aurora-01",
  "backgroundAsset": "asset-uuid-or-null",
  "foregroundAsset": "asset-uuid-or-null",
  "canvasWidth": 512,
  "canvasHeight": 512,
  "avatarSize": 320,
  "avatarOffsetX": 256,
  "avatarOffsetY": 256,
  "avatarShape": "circle",
  "animationType": "static"
}
```

The default canvas is 512 x 512 and the default opening is a 320 px circle centered at 256, 256. The mobile renderer scales these coordinates to the requested avatar size. It clips the avatar layer before compositing the foreground layer, so the avatar cannot bleed into decorative artwork.

The requested `Face.size` is always the final diameter of the user's avatar photo. The decorative canvas is rendered at `Face.size * 512 / 320` and is allowed to extend outside the avatar layout box. `frameScale`, `frameOffsetX`, and `frameOffsetY` apply only to the decorative canvas, so wearing a frame or calibrating it never changes the user's avatar size.

## Asset preparation workflow

- `ContentStorage.inspect` rejects invalid formats, oversized canvases, opaque frame files, and excessive animation pages.
- Frame uploads preserve the original file. The server reports `animationType` and creates a 256 x 256 preview with a standardized sample avatar underneath the uploaded decoration.
- Background and foreground layers can be uploaded independently through the decoration editor. Both can use the existing `frame` asset kind, so old asset permissions and storage records remain valid.
- The preview is stored as a separate `preview` asset and never becomes the runtime frame. This keeps quality review separate from the immutable public asset URL.
- `AvatarFrameWidget` applies the circular or configured shape mask at render time. Decorative elements are never flattened into the user's avatar.

## Runtime layers

`AvatarFrameWidget` renders three independent layers in a `Stack`.

1. Background asset
2. Standardized avatar layer with metadata positioning and clipping
3. Foreground asset

When `backgroundAsset` and `foregroundAsset` are absent, the widget uses the existing `frameAsset` as the foreground layer. If `style.frame` exists, its canvas and avatar calibration still apply to that single-image frame. Frames with no `style.frame` metadata use the older `avatarScale` and `frameScale` fallback, preserving all current user records.

## Coverage

The shared `Face` widget is used by profiles, contacts, chat lists, chat messages, search, space comments, calls, stories, and decoration previews. The engine therefore keeps one rendering contract across those surfaces. The development-only “头像框引擎预览” screen shows the first ten published frames with their metadata and layer mode.

## Performance and future formats

`ContentImage` uses the existing cached network image provider. Layer assets are keyed by frame ID and layer, so the same asset is reused across all surfaces. Static PNG/WebP and animated GIF/WebP are handled by Flutter's image provider. The metadata's `animationType` is intentionally separate from the layout contract so an SVGA renderer can be added without changing ownership, catalog, or avatar placement data.
