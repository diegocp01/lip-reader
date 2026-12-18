"""Make an optional quiet test track from the SAME public clip, never the mic."""
from prepare_sample import BASE, SOURCES, OUT
from urllib.request import urlopen
import av, hashlib, io, numpy as np
ident, name, _, digest = SOURCES[0]
content = urlopen(BASE + ident + '.mp4',timeout=20).read()
assert hashlib.sha256(content).hexdigest()==digest
with av.open(io.BytesIO(content)) as media:
    assert len(media.streams.audio)==1
    resampler=av.AudioResampler(format='flt',layout='mono',rate=48000)
    chunks=[s.to_ndarray().flatten() for f in media.decode(audio=0) for s in resampler.resample(f)]
    chunks.extend(s.to_ndarray().flatten() for s in resampler.resample(None))
    signal=np.concatenate(chunks)
    assert len(signal)>=65000 and abs(signal).max()>0
    signal=signal[:67200] * (0.001/abs(signal).max())
    signal.astype('<f4').tofile(OUT/'quiet.f32')
    print(len(signal),'mono samples at 48 kHz, peak',20*np.log10(abs(signal).max()),'dBFS')
