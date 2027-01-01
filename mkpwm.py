# Convert audio from any media file supported by ffmpeg, to samples suitable
# for playing with 'pwmplay' - a DOS audio player targeting the PC speaker.
import av
import numpy as np
import argparse

parser = argparse.ArgumentParser(description="Convert audio from media files for playback on PC speaker under DOS.")

parser.add_argument("mediafile", help="Input Media file")
parser.add_argument("pwmfile", help="Output PWM file")
parser.add_argument("-g", "--gain", type=float, default=1, help="Gain to apply (after normalization)")
parser.add_argument("-m", "--mu", type=float, default=7, help="MU for PCM to uLaw conversion")

args = parser.parse_args()

sample_rate = 18356/2

def pcm_to_mulaw(x, mu):
    x = np.clip(x, -1.0, 1.0)
    return np.sign(x) * np.log1p(mu * np.abs(x)) / np.log1p(mu)

def load_raw_audio(file_path, target_sr=sample_rate):
    container = av.open(file_path)
    resampler = av.AudioResampler(format="fltp", layout="mono", rate=target_sr)
    
    chunks = []
    for frame in container.decode(audio=0):
        resampled_frames = resampler.resample(frame)
        for r_frame in resampled_frames:
            chunks.append(r_frame.to_ndarray())
            
    # Flush remaining buffered samples from the resampler
    for r_frame in resampler.resample(None):
        chunks.append(r_frame.to_ndarray())
        
    container.close()
    return np.concatenate(chunks, axis=1).squeeze()

pcm_data = load_raw_audio(args.mediafile, target_sr=sample_rate)

# Increases volume without clipping
pcm_data = pcm_to_mulaw(pcm_data, args.mu)

# Normalize to [0, 1]
pcm_data = pcm_data - pcm_data.min()
pcm_data = pcm_data / pcm_data.max()

pcm_data *= args.gain
pcm_data = np.minimum(pcm_data, 1)

pcm_data = np.uint8(pcm_data * 63)

# For the 8253 PIT, zero is the maximum interval.  Make zeros into ones
# to avoid clicks.
pcm_data = np.maximum(pcm_data, 1)

pcm_data.tofile(args.pwmfile)
