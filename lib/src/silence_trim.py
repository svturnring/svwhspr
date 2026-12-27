"""Lightweight silence trimming for audio sent to remote (REST) backends.

Energy-based (RMS) trimming: removes leading/trailing silence and shortens
long internal pauses. No extra dependencies beyond numpy, which every
backend already requires.
"""

try:
    from .service_log import log
except ImportError:
    from service_log import log

import numpy as np

DEFAULT_THRESHOLD = 0.01   # RMS below this counts as silence
DEFAULT_PADDING = 0.20     # seconds of silence kept around speech
DEFAULT_MAX_GAP = 0.30     # internal silences longer than this are shortened


def trim_silence(audio_data, sample_rate,
                 threshold=DEFAULT_THRESHOLD,
                 padding=DEFAULT_PADDING,
                 max_gap=DEFAULT_MAX_GAP):
    """Trim silence from float32 mono audio.

    Returns a new array; on any problem returns the original unchanged so
    transcription never fails because of this pre-processing.
    """
    try:
        if audio_data is None or getattr(audio_data, 'size', 0) == 0:
            return audio_data

        samples = np.asarray(audio_data, dtype=np.float32)
        if samples.ndim != 1:
            return audio_data

        # Frame-wise RMS (10 ms frames); drop the trailing partial frame
        frame = max(1, int(sample_rate * 0.01))
        n_frames = len(samples) // frame
        if n_frames < 3:
            return audio_data
        samples = samples[:n_frames * frame]
        frames = samples.reshape(n_frames, frame)
        rms = np.sqrt(np.mean(frames * frames, axis=1))

        loud = rms >= threshold
        if not loud.any():
            log('[REST][vad] No speech detected in recording; sending original audio')
            return audio_data

        frame_pad = max(1, int(padding / 0.01))
        max_gap_frames = max(1, int(max_gap / 0.01))

        # First / last loud frame, with padding
        first = max(0, int(np.argmax(loud)) - frame_pad)
        last = min(n_frames - 1, int(np.nonzero(loud)[0][-1]) + frame_pad)

        keep = np.ones(n_frames, dtype=bool)
        keep[:first] = False
        keep[last + 1:] = False

        # Shorten internal silent runs longer than max_gap
        silent = ~loud
        idx = np.nonzero(keep & silent)[0]
        if idx.size:
            # Find run boundaries
            breaks = np.nonzero(np.diff(idx) > 1)[0]
            starts = np.concatenate(([idx[0]], idx[breaks + 1]))
            ends = np.concatenate((idx[breaks], [idx[-1]]))
            for start, end in zip(starts, ends):
                run_len = end - start + 1
                if run_len > max_gap_frames:
                    # Keep max_gap_frames total, split evenly: half after the
                    # previous phrase ends, half before the next one starts.
                    start_keep = (max_gap_frames + 1) // 2
                    end_keep = max_gap_frames // 2
                    keep[start + start_keep:end + 1 - end_keep] = False

        trimmed = samples[keep.repeat(frame)]
        # Keep the trailing partial frame only if its frame had speech nearby
        if keep[-1] and len(samples) > n_frames * frame:
            trimmed = np.concatenate((trimmed, samples[n_frames * frame:]))

        removed = len(samples) - len(trimmed)
        if removed > 0:
            log(f'[REST][vad] Trimmed {removed / sample_rate:.2f}s of silence '
                f'({len(samples) / sample_rate:.2f}s -> {len(trimmed) / sample_rate:.2f}s)')
            return trimmed
        return audio_data
    except Exception as exc:
        log(f'WARNING: [REST][vad] Silence trim failed, sending original audio: {type(exc).__name__}: {exc}')
        return audio_data
