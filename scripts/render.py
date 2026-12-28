"""Render original periodic animation and stereo environmental noise."""
import subprocess as sp
from pathlib import Path
import numpy as np

out = Path('content/masters')
out.mkdir(exist_ok=True, parents=True)
sp.run(['c++', '-O3', '-std=c++17', 'scripts/landscape.cpp', '-o', 'build/landscape'], check=True)
for rain, name, seconds in [(0, 'northern-lake', 16), (1, 'gentle-rain', 48)]:
    rng = np.random.default_rng(42)
    n = seconds * 48000
    t = np.arange(n) * 2 * np.pi / n
    f = np.fft.rfftfreq(n, 1/48000)
    def wind(cutoff):
        # Circular filtering avoids an abrupt change at the loop point.
        spectrum = np.fft.rfft(rng.normal(size=n))
        a = np.fft.irfft(spectrum * np.minimum(1, f/80) / (1 + (f/cutoff)**1.5))
        return a / a.std()
    bed = wind(320)
    stereo = np.stack([.023*bed + .026*wind(3400 if rain else 720) *
                       (.87 + .2*np.sin(t*5+i) + .13*np.cos(t*3)) for i in [0, .8]], axis=1)
    stereo.astype('<f4').tofile('build/sound.raw')
    with sp.Popen(['build/landscape', str(rain), str(seconds*24)], stdout=sp.PIPE) as proc:
        sp.run(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24',
                '-s', '1920x1080', '-r', '24', '-i', '-', '-f', 'f32le', '-ar', '48000',
                '-ac', '2', '-i', 'build/sound.raw', '-vf', 'scale=out_color_matrix=bt709',
                '-pix_fmt', 'yuv420p', '-colorspace', 'bt709', '-color_trc', 'bt709',
                '-color_primaries', 'bt709', '-c:v', 'libx265', '-preset', 'fast',
                '-x265-params', 'log-level=error:pools=4', '-b:v', '3200k' if rain else '2300k',
                '-tag:v', 'hvc1', '-c:a', 'aac', '-b:a', '160k', '-movflags', '+faststart',
                str(out / (name+'.mp4'))], stdin=proc.stdout, check=True)
        assert proc.wait() == 0
