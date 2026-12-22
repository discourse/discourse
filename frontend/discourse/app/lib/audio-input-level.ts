/** Full scale of the speech input meter, in byte time-domain RMS units. */
export const METER_MAX_RMS = 50;

/** Convert a microphone level to a percentage of the speech meter. */
export function rmsToPercent(rms: number): number {
  return Math.max(0, Math.min(100, (rms / METER_MAX_RMS) * 100));
}

/** Sample one block of microphone audio using the caller's reusable buffer. */
export function sampleRms(
  analyser: AnalyserNode,
  buffer: Uint8Array<ArrayBuffer>
): number {
  analyser.getByteTimeDomainData(buffer);
  let sum = 0;
  for (const sample of buffer) {
    const deviation = sample - 128;
    sum += deviation * deviation;
  }
  return Math.sqrt(sum / buffer.length);
}
