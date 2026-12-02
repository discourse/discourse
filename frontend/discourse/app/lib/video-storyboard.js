export function parseVttTimestamp(raw) {
  if (!raw) {
    return 0;
  }
  const parts = raw.trim().split(":").map(Number);
  if (parts.some(Number.isNaN)) {
    return 0;
  }
  if (parts.length === 3) {
    return parts[0] * 3600 + parts[1] * 60 + parts[2];
  }
  if (parts.length === 2) {
    return parts[0] * 60 + parts[1];
  }
  return parts[0] || 0;
}

export function resolveStoryboardImageUrl(vttUrl, ref) {
  const [rawPath, fragment] = ref.split("#");
  let resolved;
  try {
    const base = new URL(vttUrl, window.location.origin);
    const target = new URL(rawPath, base);
    // Preserve signed query parameters (Mode B/C) if sprite ref has none
    if (!target.search && base.search) {
      target.search = base.search;
    }
    resolved = target.toString();
  } catch {
    resolved = rawPath;
  }

  let rect = null;
  if (fragment) {
    const match = fragment.match(/xywh=(\d+),(\d+),(\d+),(\d+)/);
    if (match) {
      rect = {
        x: Number(match[1]),
        y: Number(match[2]),
        w: Number(match[3]),
        h: Number(match[4]),
      };
    }
  }

  return { url: resolved, rect };
}

export function parseStoryboardVtt(vttText, vttUrl) {
  if (!vttText) {
    return [];
  }

  const cues = [];
  const lines = vttText.replace(/\r\n/g, "\n").split("\n");

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line.includes("-->")) {
      continue;
    }
    const [startRaw, endRaw] = line.split("-->");
    const start = parseVttTimestamp(startRaw);
    const end = parseVttTimestamp(endRaw.split(/\s+/)[0]);

    let payloadLine = "";
    for (let j = i + 1; j < lines.length; j++) {
      const candidate = lines[j].trim();
      if (!candidate) {
        break;
      }
      payloadLine = candidate;
      i = j;
      break;
    }

    if (payloadLine) {
      const { url, rect } = resolveStoryboardImageUrl(vttUrl, payloadLine);
      cues.push({ start, end, url, rect });
    }
  }

  return cues;
}

export function findStoryboardCue(cues, seconds) {
  if (!cues?.length) {
    return null;
  }
  return (
    cues.find((cue) => seconds >= cue.start && seconds <= cue.end) ||
    cues[cues.length - 1]
  );
}

export function formatVideoDuration(msOrSeconds, isMilliseconds = true) {
  const totalSeconds = Math.max(
    0,
    Math.round(isMilliseconds ? (msOrSeconds || 0) / 1000 : msOrSeconds || 0)
  );
  const hours = Math.floor(totalSeconds / 3600);
  const minutes = Math.floor((totalSeconds % 3600) / 60);
  const seconds = totalSeconds % 60;
  const secStr = String(seconds).padStart(2, "0");

  if (hours > 0) {
    return `${hours}:${String(minutes).padStart(2, "0")}:${secStr}`;
  }
  return `${minutes}:${secStr}`;
}

export function parseTimestampHash(hash = window.location.hash) {
  const match = (hash || "").match(/[#&?]t=(\d+(?:\.\d+)?)/i);
  return match ? Number(match[1]) : null;
}
