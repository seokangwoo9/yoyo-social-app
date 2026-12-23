part of 'main.dart';

enum _Lens {
  noir('黑白', Color(0xff9b9b9b), [
    .24,
    .66,
    .1,
    0,
    0,
    .24,
    .66,
    .1,
    0,
    0,
    .24,
    .66,
    .1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]),
  gold('暖阳', Color(0xFFFFBF65), [
    1.09,
    .04,
    0,
    0,
    9,
    0,
    1.02,
    0,
    0,
    4,
    0,
    .04,
    .81,
    0,
    1,
    0,
    0,
    0,
    1,
    0,
  ]),
  original('原图', white, []),
  cool('晴空', Color(0xFF94CFFF), [
    .86,
    0,
    0,
    0,
    0,
    0,
    1,
    .06,
    0,
    2,
    0,
    0,
    1.16,
    0,
    5,
    0,
    0,
    0,
    1,
    0,
  ]),
  rose('玫瑰', Color(0xFFF9A3BB), [
    1.07,
    0,
    .06,
    0,
    11,
    0,
    .92,
    0,
    0,
    4,
    .06,
    0,
    .97,
    0,
    6,
    0,
    0,
    0,
    1,
    0,
  ]);

  const _Lens(this.label, this.color, this.matrix);
  final String label;
  final Color color;
  final List<double> matrix;
  Widget wrap(Widget child) => matrix.isEmpty
      ? child
      : ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: child);
}

Widget _filterStory(String effect, Widget child) =>
    (_Lens.values.asNameMap()[effect] ?? _Lens.original).wrap(child);

Future<void> _discardCapture(File file) async {
  try {
    await FileImage(file).evict();
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // Temporary app cache may already have been reclaimed.
  }
}

Future<File> _storyFile(Uint8List bytes, String type) async {
  final base = await getTemporaryDirectory();
  final dir = await Directory(
    '${base.path}/yoyo/camera',
  ).create(recursive: true);
  return File('${dir.path}/${requestId()}.$type').writeAsBytes(bytes);
}

// Capture only the edited canvas. Buttons, text input and camera chrome are siblings.
Future<File> _exportStory(GlobalKey key) async {
  await WidgetsBinding.instance.endOfFrame;
  final boundary =
      key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null || !boundary.hasSize) {
    throw const ClientError('无法读取画面，请重试');
  }
  final image = await boundary.toImage(pixelRatio: 1080 / boundary.size.width);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw const ClientError('图片保存失败');
    return _storyFile(bytes.buffer.asUint8List(), 'png');
  } finally {
    image.dispose();
  }
}

// The Android camera supplies strided YUV planes. iOS supplies already oriented BGRA.
im.Image _sampleFrame(CameraImage frame, int degrees, bool mirror) {
  final bgra = frame.format.group == ImageFormatGroup.bgra8888;
  final planes = frame.planes;
  final w = frame.width, h = frame.height;
  final scale = (w > h ? w : h) / 576;
  final image = im.Image(
    width: (w / scale).round(),
    height: (h / scale).round(),
  );
  final first = planes[0];
  for (int row = 0; row < image.height; row++) {
    final y = (row * scale).floor();
    for (int col = 0; col < image.width; col++) {
      final x = (col * scale).floor();
      if (bgra) {
        final p = y * first.bytesPerRow + 4 * x;
        image.setPixelRgb(
          col,
          row,
          first.bytes[p + 2],
          first.bytes[p + 1],
          first.bytes[p],
        );
      } else {
        final light =
            first.bytes[y * first.bytesPerRow + x * (first.bytesPerPixel ?? 1)];
        final u = planes[1], v = planes[2];
        final cb =
            u.bytes[(y >> 1) * u.bytesPerRow +
                (x >> 1) * (u.bytesPerPixel ?? 1)] -
            128;
        final cr =
            v.bytes[(y >> 1) * v.bytesPerRow +
                (x >> 1) * (v.bytesPerPixel ?? 1)] -
            128;
        image.setPixelRgb(
          col,
          row,
          (light + 1.402 * cr).round().clamp(0, 255),
          (light - .344 * cb - .714 * cr).round().clamp(0, 255),
          (light + 1.772 * cb).round().clamp(0, 255),
        );
      }
    }
  }
  final rotated = bgra || degrees == 0
      ? image
      : im.copyRotate(image, angle: degrees);
  return mirror ? im.flipHorizontal(rotated) : rotated;
}

typedef _Burst = ({List<CameraImage> frames, int angle, bool mirror});
Uint8List _encodeBounce(_Burst burst) {
  final frames = burst.frames
      .map((frame) => _sampleFrame(frame, burst.angle, burst.mirror))
      .toList();
  final encoder = im.GifEncoder(dither: im.DitherKernel.none);
  for (final frame in [
    ...frames,
    ...frames.reversed.skip(1).take(frames.length - 2),
  ]) {
    encoder.addFrame(frame, duration: 9);
  }
  return encoder.finish()!;
}

Future<File> _bounce(CameraController camera) async {
  final frames = <CameraImage>[];
  final clock = Stopwatch();
  final done = Completer<void>();
  var previous = -100;
  await camera.startImageStream((frame) {
    if (done.isCompleted) return;
    if (!clock.isRunning) clock.start();
    if (clock.elapsedMilliseconds - previous < 85) return;
    previous = clock.elapsedMilliseconds;
    frames.add(frame);
    if (frames.length == 12 || clock.elapsedMilliseconds > 1250) {
      done.complete();
    }
  });
  try {
    await done.future.timeout(const Duration(seconds: 4), onTimeout: () {});
  } finally {
    if (camera.value.isStreamingImages) await camera.stopImageStream();
  }
  if (frames.length < 3) throw const ClientError('连续拍摄失败，请重试');
  final bytes = await compute(_encodeBounce, (
    frames: frames,
    angle: camera.description.sensorOrientation,
    mirror: camera.description.lensDirection == CameraLensDirection.front,
  ));
  return _storyFile(bytes, 'gif');
}
