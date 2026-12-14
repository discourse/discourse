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

// The result is placed inside a CSS `url('')`, so anything that could end it is encoded.
function encodeForCssUrl(url) {
  return url.replace(
    /['"()\\\s]/g,
    (char) => `%${char.charCodeAt(0).toString(16).toUpperCase()}`
  );
}

export function resolveStoryboardImageUrl(vttUrl, ref) {
  const [rawPath, fragment] = ref.split("#");
  let resolved = null;
  try {
    const base = new URL(vttUrl, window.location.origin);
    const target = new URL(rawPath, base);
    // A sprite on another origin is not part of the storyboard and must not receive its
    // signed query.
    if (target.origin === base.origin) {
      if (!target.search && base.search) {
        target.search = base.search;
      }
      resolved = encodeForCssUrl(target.toString());
    }
  } catch {
    resolved = null;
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
    const end = parseVttTimestamp(endRaw.trim().split(/\s+/)[0]);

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
      if (url) {
        cues.push({ start, end, url, rect });
      }
    }
  }

  return cues;
}

export function findStoryboardCue(cues, seconds) {
  if (!cues?.length) {
    return null;
  }
  if (seconds < cues[0].start) {
    return cues[0];
  }
  return (
    cues.find((cue) => seconds >= cue.start && seconds < cue.end) ||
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
