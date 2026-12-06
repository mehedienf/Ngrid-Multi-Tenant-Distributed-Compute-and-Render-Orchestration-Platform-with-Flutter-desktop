enum OutputResolution { original, p1080, p720 }

enum OutputCodec { h264, h265 }

class RenderPreset {
  const RenderPreset({
    this.resolution = OutputResolution.original,
    this.codec = OutputCodec.h264,
    this.crf = 23,
    this.threadLimit = 4,
  });

  final OutputResolution resolution;
  final OutputCodec codec;
  final int crf;
  final int threadLimit;

  String get ffmpegCodec => codec == OutputCodec.h264 ? 'libx264' : 'libx265';

  String? get scaleFilter => switch (resolution) {
    OutputResolution.original => null,
    OutputResolution.p1080 => 'scale=-2:1080',
    OutputResolution.p720 => 'scale=-2:720',
  };

  Map<String, Object?> toJson() => {
    'resolution': resolution.name,
    'codec': codec.name,
    'crf': crf,
    'threadLimit': threadLimit,
  };

  factory RenderPreset.fromJson(Map<String, dynamic> json) => RenderPreset(
    resolution: OutputResolution.values.firstWhere(
      (value) => value.name == json['resolution'],
    ),
    codec: OutputCodec.values.firstWhere(
      (value) => value.name == json['codec'],
    ),
    crf: (json['crf'] as num).toInt(),
    threadLimit: (json['threadLimit'] as num).toInt(),
  );
}
