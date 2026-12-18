"""Optional public LRS3 test assets only. Run with uv run --no-project --with av==18.1.1 tests/prepare_sample.py.

Source: https://github.com/filby89/spectre/tree/0b339a8486ab0869466d145628be03c56eb6c2b9/samples/LRS3
For local research only. Do not redistribute the clips. The source depicts
ordinary spoken English, so these tests cannot establish silent mouthing accuracy.
"""

import argparse
import hashlib
import io
from fractions import Fraction
from pathlib import Path
from urllib.request import urlopen

import av


BASE = (
    "https://raw.githubusercontent.com/filby89/spectre/"
    "0b339a8486ab0869466d145628be03c56eb6c2b9/samples/LRS3/"
)
SOURCES = [
    ("PbgB2TaYhio_00007", "frontal", "still-frontal",
     "d09b57c7c643443d8d9f15bd08822b8ebf115a0f3026fdaf0225526c4370ce9c"),
    ("QoT0S2vu9m4_00002", "speech", "still",
     "d215afa92181703cbe14103c82876974a87f98ca1b5f4bedeffab7ab719efaeb"),
]
OUT = Path(__file__).resolve().parents[1] / ".test-media"


def pixels(plane):
    # Ignore FFmpeg's row padding.
    data = memoryview(plane)
    stride = plane.line_size
    return b"".join(
        data[i * stride:i * stride + plane.width] for i in range(plane.height)
    )


def write_clip(path, frames, still, y4m):
    with av.open(str(path), "w") as container:
        stream = container.add_stream("libx264", rate=25)
        stream.width = stream.height = 224
        stream.pix_fmt = "yuv420p"
        # Intra-only constant QP keeps repeats pixel-identical after decoding.
        stream.options = {"qp": "8", "g": "1", "preset": "fast"}
        for i, frame in enumerate(frames):
            frame.pts = i
            frame.time_base = Fraction(1, 25)
            frame.pict_type = 0
            container.mux(stream.encode(frame))
        container.mux(stream.encode())
    with av.open(str(path)) as check:
        assert len(check.streams) == 1 and len(check.streams.video) == 1
        assert check.streams.video[0].average_rate == 25
        decoded = list(check.decode(video=0))
        assert len(decoded) == len(frames)
        fingerprints = {hashlib.sha256(pixels(f.planes[0])).digest() for f in decoded}
        assert len(fingerprints) == (1 if still else len(frames))
        print(f"{path.name}: {len(frames)} frames at 25 fps, video only, {len(fingerprints)} distinct luma frames")
    if y4m:
        with path.with_suffix(".y4m").open("wb") as raw:
            raw.write(b"YUV4MPEG2 W224 H224 F25:1 Ip A1:1 C420jpeg\n")
            for frame in decoded:
                raw.write(b"FRAME\n")
                for plane in frame.planes:
                    raw.write(pixels(plane))


def prepare(sample_id, moving, stationary, checksum, y4m=False):
    with urlopen(BASE + sample_id + ".mp4", timeout=30) as response:
        payload = response.read()
    if hashlib.sha256(payload).hexdigest() != checksum:
        raise ValueError("Unexpected sample checksum")
    with av.open(io.BytesIO(payload)) as sample:
        frames = list(sample.decode(video=0))
    OUT.mkdir(exist_ok=True)
    write_clip(OUT / f"{moving}.mp4", frames, False, y4m)
    write_clip(OUT / f"{stationary}.mp4", [frames[0]] * len(frames), True, y4m)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--y4m", action="store_true", help="Also create Chromium mock camera inputs")
    args = parser.parse_args()
    for item in SOURCES:
        prepare(*item, args.y4m)
