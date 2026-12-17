const MAX_FINITE_LOOKAHEAD_LEN = 1024;
const STICKY_PREFIX_LIMIT = 64;

function isHexDigit(ch) {
  return (
    (ch >= "0" && ch <= "9") ||
    (ch >= "a" && ch <= "f") ||
    (ch >= "A" && ch <= "F")
  );
}

function isHex4(source, startIdx) {
  return (
    startIdx + 3 < source.length &&
    isHexDigit(source[startIdx]) &&
    isHexDigit(source[startIdx + 1]) &&
    isHexDigit(source[startIdx + 2]) &&
    isHexDigit(source[startIdx + 3])
  );
}

function isAsciiLetter(ch) {
  return (ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z");
}

function scanRegexEscape(source, startIdx) {
  const esc = source[startIdx + 1];
  if (!esc) {
    return null;
  }
  if (esc === "b" || esc === "B") {
    return { kind: "boundary", nextIdx: startIdx + 2 };
  }
  if (esc === "k" && source[startIdx + 2] === "<") {
    const close = source.indexOf(">", startIdx + 3);
    if (close === -1) {
      return null;
    }
    return { kind: "namedBackref", nextIdx: close + 1 };
  }
  if (
    esc === "x" &&
    isHexDigit(source[startIdx + 2]) &&
    isHexDigit(source[startIdx + 3])
  ) {
    return { kind: "char", nextIdx: startIdx + 4 };
  }
  if (esc === "u" && isHex4(source, startIdx + 2)) {
    return { kind: "char", nextIdx: startIdx + 6 };
  }
  if (esc === "c") {
    if (isAsciiLetter(source[startIdx + 2])) {
      return { kind: "char", nextIdx: startIdx + 3 };
    }
    return { kind: "otherControl", nextIdx: startIdx + 2 };
  }
  if (
    esc === "0" &&
    !(source[startIdx + 2] >= "0" && source[startIdx + 2] <= "7")
  ) {
    return { kind: "char", nextIdx: startIdx + 2 };
  }
  if (esc >= "0" && esc <= "9") {
    return { kind: "numeric", nextIdx: startIdx + 2 };
  }
  if (esc === "p" || esc === "P") {
    return { kind: "property", nextIdx: startIdx + 2 };
  }
  return { kind: "char", nextIdx: startIdx + 2 };
}

export function overlapsRange(
  ranges,
  start,
  end,
  includeTouchingEmpty = false
) {
  if (!ranges || ranges.length === 0 || start > end) {
    return false;
  }
  let lo = 0;
  let hi = ranges.length - 1;
  while (lo <= hi) {
    const mid = Math.floor((lo + hi) / 2);
    const range = ranges[mid];
    if (includeTouchingEmpty && start === end) {
      if (range.end < start) {
        lo = mid + 1;
      } else if (range.start > end) {
        hi = mid - 1;
      } else {
        return true;
      }
    } else if (range.end <= start) {
      lo = mid + 1;
    } else if (range.start >= end) {
      hi = mid - 1;
    } else {
      return true;
    }
  }
  return false;
}

function pushCapturedMatch(match, out, blockedRanges = null) {
  const captured = match[1];
  const span = match.indices?.[1];
  if (
    captured !== undefined &&
    span &&
    !overlapsRange(blockedRanges, span[0], span[1])
  ) {
    out.push({
      start: span[0],
      end: span[1],
    });
  }
}

function skipCharClass(source, startIdx) {
  let i = startIdx + 1;
  while (i < source.length && source[i] !== "]") {
    i += source[i] === "\\" ? 2 : 1;
  }
  return i < source.length ? i + 1 : source.length;
}

function findMatchingParen(source, openIdx) {
  let depth = 0;
  for (let i = openIdx; i < source.length; i++) {
    const ch = source[i];
    if (ch === "\\") {
      i++;
    } else if (ch === "[") {
      i = skipCharClass(source, i) - 1;
    } else if (ch === "(") {
      depth++;
    } else if (ch === ")") {
      depth--;
      if (depth === 0) {
        return i;
      }
    }
  }
  return -1;
}

function skipQuantifier(source, startIdx) {
  let i = startIdx;
  const q = source[i];
  if (q === "*" || q === "+" || q === "?") {
    i++;
    if (source[i] === "?") {
      i++;
    }
    return i;
  }
  if (q === "{") {
    let j = i + 1;
    let minDigits = 0;
    while (j < source.length && source[j] >= "0" && source[j] <= "9") {
      minDigits++;
      j++;
    }
    if (minDigits > 0 && (source[j] === "}" || source[j] === ",")) {
      if (source[j] === "}") {
        j++;
      } else {
        j++;
        while (j < source.length && source[j] >= "0" && source[j] <= "9") {
          j++;
        }
        if (source[j] !== "}") {
          return startIdx;
        }
        j++;
      }
      if (source[j] === "?") {
        j++;
      }
      return j;
    }
  }
  return startIdx;
}

function hasTopLevelAlternation(source) {
  let depth = 0;
  for (let i = 0; i < source.length; i++) {
    const ch = source[i];
    if (ch === "\\") {
      i++;
    } else if (ch === "[") {
      i = skipCharClass(source, i) - 1;
    } else if (ch === "(") {
      depth++;
    } else if (ch === ")") {
      depth--;
    } else if (ch === "|" && depth === 0) {
      return true;
    }
  }
  return false;
}

function measureAssertionSequence(source, startIdx, direction, atBoundary) {
  const isBehind = direction === "behind";
  let i = startIdx;
  let branchAdvance = 0;
  let branchMaxReach = 0;
  let maxAdvance = 0;
  let maxReach = 0;
  let hasCapture = false;
  let isBranchStart = true;

  while (i < source.length && source[i] !== ")") {
    const ch = source[i];
    if (ch === "|") {
      if (branchAdvance > maxAdvance) {
        maxAdvance = branchAdvance;
      }
      if (branchMaxReach > maxReach) {
        maxReach = branchMaxReach;
      }
      branchAdvance = 0;
      branchMaxReach = 0;
      isBranchStart = true;
      i++;
      continue;
    }

    let atomAdvance;
    let atomReach;
    let atomHasCapture = false;

    if (ch === "\\") {
      const esc = scanRegexEscape(source, i);
      if (!esc) {
        return null;
      }
      if (esc.kind === "boundary") {
        atomAdvance = 0;
        atomReach = 1;
        i = esc.nextIdx;
      } else if (esc.kind === "char") {
        atomAdvance = 1;
        atomReach = 1;
        i = esc.nextIdx;
      } else {
        return null;
      }
    } else if (ch === "[") {
      i = skipCharClass(source, i);
      atomAdvance = 1;
      atomReach = 1;
    } else if (ch === "$") {
      atomAdvance = 0;
      atomReach = isBehind ? 0 : 1;
      i++;
    } else if (ch === "^") {
      atomAdvance = 0;
      atomReach = isBehind ? 1 : 0;
      i++;
    } else if (ch === "(") {
      if (source[i + 1] === "?") {
        const kind = source[i + 2];
        if (kind === "=" || kind === "!") {
          if (isBehind) {
            return null;
          }
          const sub = measureAssertionSequence(source, i + 3, "ahead", true);
          if (!sub) {
            return null;
          }
          atomHasCapture = sub.hasCapture;
          atomAdvance = 0;
          atomReach = sub.maxReach;
          i = sub.endIdx;
        } else if (
          kind === "<" &&
          (source[i + 3] === "=" || source[i + 3] === "!")
        ) {
          if (!isBehind) {
            return null;
          }
          const sub = measureAssertionSequence(source, i + 4, "behind", true);
          if (!sub) {
            return null;
          }
          atomHasCapture = sub.hasCapture;
          atomAdvance = 0;
          atomReach = sub.maxReach;
          i = sub.endIdx;
        } else if (kind === ":") {
          const groupClose = findMatchingParen(source, i);
          if (groupClose === -1) {
            return null;
          }
          const afterGroup = source[groupClose + 1];
          const subAtBoundary = isBehind
            ? atBoundary &&
              isBranchStart &&
              afterGroup !== "*" &&
              afterGroup !== "+" &&
              afterGroup !== "?" &&
              afterGroup !== "{"
            : atBoundary && (afterGroup === ")" || afterGroup === "|");
          const sub = measureAssertionSequence(
            source,
            i + 3,
            direction,
            subAtBoundary
          );
          if (!sub) {
            return null;
          }
          atomHasCapture = sub.hasCapture;
          atomAdvance = sub.maxAdvance;
          atomReach = sub.maxReach;
          i = sub.endIdx;
        } else if (
          kind === "<" &&
          source[i + 3] !== "=" &&
          source[i + 3] !== "!"
        ) {
          const close = source.indexOf(">", i + 3);
          if (close === -1) {
            return null;
          }
          const sub = measureAssertionSequence(
            source,
            close + 1,
            direction,
            false
          );
          if (!sub) {
            return null;
          }
          atomHasCapture = true;
          atomAdvance = sub.maxAdvance;
          atomReach = sub.maxReach;
          i = sub.endIdx;
        } else {
          return null;
        }
      } else {
        const sub = measureAssertionSequence(source, i + 1, direction, false);
        if (!sub) {
          return null;
        }
        atomHasCapture = true;
        atomAdvance = sub.maxAdvance;
        atomReach = sub.maxReach;
        i = sub.endIdx;
      }
    } else if (ch === "*" || ch === "+" || ch === "?") {
      return null;
    } else {
      atomAdvance = 1;
      atomReach = 1;
      i++;
    }

    if (atomHasCapture) {
      hasCapture = true;
    }

    const q = source[i];
    if (q === "*" || q === "+") {
      let j = i + 1;
      if (source[j] === "?") {
        j++;
      }
      const canReduceUnbounded = isBehind
        ? atBoundary && isBranchStart && !atomHasCapture
        : atBoundary &&
          !atomHasCapture &&
          (source[j] === ")" || source[j] === "|");
      if (!canReduceUnbounded) {
        return null;
      }
      i = j;
      if (q === "*") {
        atomAdvance = 0;
        atomReach = 0;
      }
    } else if (q === "?") {
      i++;
      if (source[i] === "?") {
        i++;
      }
    } else if (q === "{") {
      let j = i + 1;
      let minDigits = "";
      while (j < source.length && source[j] >= "0" && source[j] <= "9") {
        minDigits += source[j++];
      }
      if (minDigits.length > 0 && (source[j] === "}" || source[j] === ",")) {
        let maxCount;
        let unbounded = false;
        if (source[j] === "}") {
          maxCount = Number(minDigits);
          j++;
        } else {
          j++;
          let maxDigits = "";
          while (j < source.length && source[j] >= "0" && source[j] <= "9") {
            maxDigits += source[j++];
          }
          if (source[j] !== "}") {
            return null;
          }
          if (maxDigits.length === 0) {
            unbounded = true;
            maxCount = Number(minDigits);
          } else {
            maxCount = Number(maxDigits);
          }
          j++;
        }
        if (source[j] === "?") {
          j++;
        }
        if (unbounded) {
          const canReduceUnbounded = isBehind
            ? atBoundary && isBranchStart && !atomHasCapture
            : atBoundary &&
              !atomHasCapture &&
              (source[j] === ")" || source[j] === "|");
          if (!canReduceUnbounded) {
            return null;
          }
        }
        i = j;
        if (maxCount === 0) {
          atomAdvance = 0;
          atomReach = 0;
        } else {
          atomReach = atomAdvance * (maxCount - 1) + atomReach;
          atomAdvance *= maxCount;
        }
      }
    }

    if (isBehind) {
      branchMaxReach = Math.max(branchMaxReach + atomAdvance, atomReach);
    } else if (branchAdvance + atomReach > branchMaxReach) {
      branchMaxReach = branchAdvance + atomReach;
    }
    branchAdvance += atomAdvance;
    isBranchStart = false;
    if (
      branchMaxReach > MAX_FINITE_LOOKAHEAD_LEN ||
      branchAdvance > MAX_FINITE_LOOKAHEAD_LEN
    ) {
      return null;
    }
  }

  if (i >= source.length || source[i] !== ")") {
    return null;
  }

  if (branchAdvance > maxAdvance) {
    maxAdvance = branchAdvance;
  }
  if (branchMaxReach > maxReach) {
    maxReach = branchMaxReach;
  }

  return { endIdx: i + 1, maxAdvance, maxReach, hasCapture };
}

function minConsumedSequence(source, startIdx, stopAtParen) {
  let i = startIdx;
  let branchMin = 0;
  let minAcrossBranches = Infinity;

  while (i < source.length && (!stopAtParen || source[i] !== ")")) {
    const ch = source[i];
    if (ch === "|") {
      if (branchMin < minAcrossBranches) {
        minAcrossBranches = branchMin;
      }
      branchMin = 0;
      i++;
      continue;
    }

    let atomMin;
    if (ch === "\\") {
      const esc = scanRegexEscape(source, i);
      if (!esc) {
        return null;
      }
      if (esc.kind === "numeric") {
        return null;
      }
      atomMin = esc.kind === "boundary" || esc.kind === "namedBackref" ? 0 : 1;
      i = esc.nextIdx;
    } else if (ch === "[") {
      i = skipCharClass(source, i);
      atomMin = 1;
    } else if (ch === "^" || ch === "$") {
      atomMin = 0;
      i++;
    } else if (ch === "(") {
      if (source[i + 1] === "?") {
        const kind = source[i + 2];
        if (
          kind === "=" ||
          kind === "!" ||
          (kind === "<" && (source[i + 3] === "=" || source[i + 3] === "!"))
        ) {
          const close = findMatchingParen(source, i);
          if (close === -1) {
            return null;
          }
          atomMin = 0;
          i = close + 1;
        } else if (kind === ":") {
          const sub = minConsumedSequence(source, i + 3, true);
          if (!sub) {
            return null;
          }
          atomMin = sub.minLen;
          i = sub.endIdx;
        } else if (kind === "<") {
          const close = source.indexOf(">", i + 3);
          if (close === -1) {
            return null;
          }
          const sub = minConsumedSequence(source, close + 1, true);
          if (!sub) {
            return null;
          }
          atomMin = sub.minLen;
          i = sub.endIdx;
        } else {
          return null;
        }
      } else {
        const sub = minConsumedSequence(source, i + 1, true);
        if (!sub) {
          return null;
        }
        atomMin = sub.minLen;
        i = sub.endIdx;
      }
    } else if (ch === "*" || ch === "+" || ch === "?") {
      return null;
    } else {
      atomMin = 1;
      i++;
    }

    const q = source[i];
    if (q === "*" || q === "?") {
      atomMin = 0;
      i++;
      if (source[i] === "?") {
        i++;
      }
    } else if (q === "+") {
      i++;
      if (source[i] === "?") {
        i++;
      }
    } else if (q === "{") {
      let j = i + 1;
      let minDigits = "";
      while (j < source.length && source[j] >= "0" && source[j] <= "9") {
        minDigits += source[j++];
      }
      if (minDigits.length > 0 && (source[j] === "}" || source[j] === ",")) {
        if (source[j] === "}") {
          j++;
        } else {
          j++;
          while (j < source.length && source[j] >= "0" && source[j] <= "9") {
            j++;
          }
          if (source[j] !== "}") {
            return null;
          }
          j++;
        }
        if (source[j] === "?") {
          j++;
        }
        atomMin *= Number(minDigits);
        i = j;
      }
    }

    branchMin += atomMin;
  }

  if (stopAtParen && (i >= source.length || source[i] !== ")")) {
    return null;
  }

  if (branchMin < minAcrossBranches) {
    minAcrossBranches = branchMin;
  }

  return { endIdx: stopAtParen ? i + 1 : i, minLen: minAcrossBranches };
}

function getMinConsumedLen(source) {
  const res = minConsumedSequence(source, 0, false);
  return res ? res.minLen : 0;
}

function extractTrailingAssertion(part, baseFlags) {
  let s = part;
  while (
    s.length >= 2 &&
    s[0] === "(" &&
    findMatchingParen(s, 0) === s.length - 1
  ) {
    let innerStart = -1;
    if (s[1] !== "?") {
      innerStart = 1;
    } else if (s[2] === ":") {
      innerStart = 3;
    } else if (s[2] === "<" && s[3] !== "=" && s[3] !== "!") {
      const close = s.indexOf(">", 3);
      if (close !== -1) {
        innerStart = close + 1;
      }
    }
    if (innerStart === -1) {
      break;
    }
    const inner = s.slice(innerStart, -1);
    if (hasTopLevelAlternation(inner)) {
      break;
    }
    s = inner;
  }

  let trailingStart = -1;
  let i = 0;
  while (i < s.length) {
    const atomStart = i;
    const ch = s[i];
    let isAssertion = false;
    let atomEnd;

    if (ch === "\\") {
      const esc = scanRegexEscape(s, i);
      if (!esc) {
        return null;
      }
      isAssertion = esc.kind === "boundary";
      atomEnd = esc.nextIdx;
    } else if (ch === "[") {
      atomEnd = skipCharClass(s, i);
    } else if (ch === "(") {
      const close = findMatchingParen(s, i);
      if (close === -1) {
        return null;
      }
      if (
        s[i + 1] === "?" &&
        (s[i + 2] === "=" ||
          s[i + 2] === "!" ||
          (s[i + 2] === "<" && (s[i + 3] === "=" || s[i + 3] === "!")))
      ) {
        isAssertion = true;
      }
      atomEnd = close + 1;
    } else if (ch === "^" || ch === "$") {
      isAssertion = true;
      atomEnd = i + 1;
    } else if (ch === "|") {
      return null;
    } else {
      atomEnd = i + 1;
    }

    const quantEnd = skipQuantifier(s, atomEnd);
    if (quantEnd > atomEnd) {
      isAssertion = false;
      atomEnd = quantEnd;
    }

    if (isAssertion) {
      if (trailingStart === -1) {
        trailingStart = atomStart;
      }
    } else {
      trailingStart = -1;
    }
    i = atomEnd;
  }

  if (trailingStart === -1) {
    return null;
  }

  const tail = s.slice(trailingStart);
  if (analyzeRightContext(tail).maxLookaheadLen !== Infinity) {
    return null;
  }

  const relaxedFlags = baseFlags.replace("d", "");
  try {
    return new RegExp(tail, `${relaxedFlags}g`);
  } catch {
    return null;
  }
}

function buildRelaxedBody(source, baseFlags) {
  let out = "";
  let i = 0;
  while (i < source.length) {
    const ch = source[i];
    if (ch === "\\") {
      const esc = scanRegexEscape(source, i);
      if (!esc) {
        return null;
      }
      if (esc.kind === "boundary") {
        out += "(?:)";
      } else {
        out += source.slice(i, esc.nextIdx);
      }
      i = esc.nextIdx;
    } else if (ch === "[") {
      const end = skipCharClass(source, i);
      out += source.slice(i, end);
      i = end;
    } else if (ch === "$") {
      out += "(?:)";
      i++;
    } else if (ch === "(" && source[i + 1] === "?") {
      const kind = source[i + 2];
      if (kind === "=" || kind === "!") {
        const close = findMatchingParen(source, i);
        if (close === -1) {
          return null;
        }
        out += "(?:)";
        i = close + 1;
      } else if (kind === "<") {
        if (source[i + 3] === "=" || source[i + 3] === "!") {
          const close = findMatchingParen(source, i);
          if (close === -1) {
            return null;
          }
          const lookbehind = source.slice(i, close + 1);
          if (analyzeRightContext(lookbehind).hasRightContext) {
            return null;
          }
          out += lookbehind;
          i = close + 1;
        } else {
          const close = source.indexOf(">", i + 3);
          if (close === -1) {
            return null;
          }
          out += source.slice(i, close + 1);
          i = close + 1;
        }
      } else {
        out += "(";
        i++;
      }
    } else {
      out += ch;
      i++;
    }
  }

  const relaxedFlags = baseFlags.replace("d", "");
  try {
    return {
      global: new RegExp(out, `${relaxedFlags}g`),
      sticky: new RegExp(out, `${relaxedFlags}y`),
    };
  } catch {
    return null;
  }
}

function analyzeRightContext(source) {
  let hasRightContext = false;
  let maxLookaheadLen = 0;
  let maxLookbehindLen = 0;

  let i = 0;
  while (i < source.length) {
    const ch = source[i];
    if (ch === "\\") {
      const esc = scanRegexEscape(source, i);
      if (!esc) {
        i += 2;
        continue;
      }
      if (esc.kind === "boundary") {
        hasRightContext = true;
        if (maxLookaheadLen < 1) {
          maxLookaheadLen = 1;
        }
      }
      i = esc.nextIdx;
      continue;
    }

    if (ch === "[") {
      i = skipCharClass(source, i);
      continue;
    }

    if (ch === "$") {
      hasRightContext = true;
      if (maxLookaheadLen < 1) {
        maxLookaheadLen = 1;
      }
      i++;
      continue;
    }

    if (ch === "(" && source[i + 1] === "?") {
      const kind = source[i + 2];
      if (kind === "<") {
        if (source[i + 3] === "=" || source[i + 3] === "!") {
          if (maxLookbehindLen < Infinity) {
            const measured = measureAssertionSequence(
              source,
              i + 4,
              "behind",
              true
            );
            if (!measured) {
              maxLookbehindLen = Infinity;
            } else if (measured.maxReach > maxLookbehindLen) {
              maxLookbehindLen = measured.maxReach;
            }
          }
          i += 4;
          continue;
        }
        const close = source.indexOf(">", i + 3);
        if (close !== -1) {
          i = close + 1;
          continue;
        }
      } else if (kind === "=" || kind === "!") {
        hasRightContext = true;
        if (maxLookaheadLen < Infinity) {
          const measured = measureAssertionSequence(
            source,
            i + 3,
            "ahead",
            true
          );
          if (!measured) {
            maxLookaheadLen = Infinity;
            i += 3;
            continue;
          }
          if (measured.maxReach > maxLookaheadLen) {
            maxLookaheadLen = measured.maxReach;
          }
          i = measured.endIdx;
          continue;
        }
        i += 3;
        continue;
      }
    }

    i++;
  }

  const minConsumedLen = getMinConsumedLen(source);
  return {
    hasRightContext,
    maxLookaheadLen,
    maxLookbehindLen,
    minConsumedLen,
    canMatchEmpty: minConsumedLen === 0,
  };
}

function splitTopLevelAlternation(source, flags) {
  if (source.length < 3 || source[0] !== "(" || source[1] === "?") {
    return null;
  }

  if (findMatchingParen(source, 0) !== source.length - 1) {
    return null;
  }

  let inner = source.slice(1, -1);
  while (
    inner.length >= 4 &&
    inner[0] === "(" &&
    inner[1] === "?" &&
    inner[2] === ":" &&
    findMatchingParen(inner, 0) === inner.length - 1
  ) {
    inner = inner.slice(3, -1);
  }

  const parts = [];
  let partStart = 0;
  let depth = 0;
  for (let i = 0; i < inner.length; i++) {
    const ch = inner[i];
    if (ch === "\\") {
      const next = inner[i + 1];
      if (
        (next >= "1" && next <= "9") ||
        (next === "k" && inner[i + 2] === "<")
      ) {
        return null;
      }
      i++;
    } else if (ch === "[") {
      i = skipCharClass(inner, i) - 1;
    } else if (ch === "(") {
      depth++;
    } else if (ch === ")") {
      depth--;
    } else if (ch === "|" && depth === 0) {
      parts.push(inner.slice(partStart, i));
      partStart = i + 1;
    }
  }

  parts.push(inner.slice(partStart));

  const baseFlags = flags.replace("g", "").replace("y", "");
  const branches = [];
  let pendingFiniteParts = [];

  const flushFinite = () => {
    if (pendingFiniteParts.length === 0) {
      return;
    }
    const merged = `(${pendingFiniteParts.join("|")})`;
    branches.push({
      global: new RegExp(merged, `${baseFlags}g`),
      sticky: new RegExp(merged, `${baseFlags}y`),
      context: analyzeRightContext(merged),
    });
    pendingFiniteParts = [];
  };

  for (const part of parts) {
    const wrapped = `(${part})`;
    const context = analyzeRightContext(wrapped);
    if (context.maxLookaheadLen < Infinity) {
      pendingFiniteParts.push(part);
    } else {
      flushFinite();
      const relaxed = buildRelaxedBody(wrapped, baseFlags);
      branches.push({
        global: new RegExp(wrapped, `${baseFlags}g`),
        sticky: new RegExp(wrapped, `${baseFlags}y`),
        relaxedGlobal: relaxed?.global ?? null,
        relaxedSticky: relaxed?.sticky ?? null,
        tailGlobal: extractTrailingAssertion(part, baseFlags),
        context,
      });
    }
  }
  flushFinite();

  return branches;
}

function getBoundedRegex(regex, rem, sticky, cache) {
  let bounded = cache.get(rem);
  if (!bounded) {
    const baseFlags = regex.flags.replace("g", "").replace("y", "");
    bounded = new RegExp(
      `(?:${regex.source})(?=[\\s\\S]{${rem}})`,
      `${baseFlags}${sticky ? "y" : "g"}`
    );
    cache.set(rem, bounded);
  }
  return bounded;
}

function getPrefixBoundedStickyRegex(regex, limit, cache) {
  const key = -1 - limit;
  let bounded = cache.get(key);
  if (!bounded) {
    const baseFlags = regex.flags.replace("g", "").replace("y", "");
    bounded = new RegExp(
      `(?:${regex.source})(?<=^[\\s\\S]{0,${limit}})`,
      `${baseFlags}y`
    );
    cache.set(key, bounded);
  }
  return bounded;
}

function computeFiniteLookaheadWindow(str, gapEnd, maxLookaheadLen, unicode) {
  if (unicode) {
    let checkEnd = gapEnd;
    let rem = 0;
    while (checkEnd < str.length && rem < maxLookaheadLen) {
      checkEnd += str.codePointAt(checkEnd) > 0xffff ? 2 : 1;
      rem++;
    }
    return {
      checkStr: checkEnd < str.length ? str.slice(0, checkEnd) : str,
      rem,
    };
  }
  const checkEnd = Math.min(str.length, gapEnd + maxLookaheadLen);
  const checkStr = checkEnd < str.length ? str.slice(0, checkEnd) : str;
  return { checkStr, rem: checkStr.length - gapEnd };
}

function matchBoundedStickyAtStart(
  regex,
  rightContext,
  str,
  fullStart,
  gapEnd,
  cache
) {
  if (rightContext.maxLookaheadLen < Infinity) {
    const { checkStr, rem } = computeFiniteLookaheadWindow(
      str,
      gapEnd,
      rightContext.maxLookaheadLen,
      regex.unicode
    );
    const bounded = getBoundedRegex(regex, rem, true, cache);
    bounded.lastIndex = fullStart;
    return bounded.exec(checkStr);
  }

  if (rightContext.maxLookbehindLen < Infinity && !regex.multiline) {
    const leftPad = Math.max(1, rightContext.maxLookbehindLen);
    const sliceStart = fullStart > leftPad ? fullStart - leftPad : 0;
    const offset = fullStart - sliceStart;
    const limit = offset + (gapEnd - fullStart);
    const subStr = sliceStart > 0 ? str.slice(sliceStart) : str;
    const bounded = getPrefixBoundedStickyRegex(regex, limit, cache);
    bounded.lastIndex = offset;
    const match = bounded.exec(subStr);
    if (match && sliceStart > 0) {
      match.index += sliceStart;
      if (match.indices) {
        for (let k = 0; k < match.indices.length; k++) {
          if (match.indices[k]) {
            match.indices[k] = [
              match.indices[k][0] + sliceStart,
              match.indices[k][1] + sliceStart,
            ];
          }
        }
      }
    }
    return match;
  }

  const rem = str.length - gapEnd;
  if (!regex.multiline && gapEnd <= rem) {
    const bounded = getPrefixBoundedStickyRegex(regex, gapEnd, cache);
    bounded.lastIndex = fullStart;
    return bounded.exec(str);
  }
  const bounded = getBoundedRegex(regex, rem, true, cache);
  bounded.lastIndex = fullStart;
  return bounded.exec(str);
}

function scanUncensoredGap(regex, str, gapStart, gapEnd, out, blockedRanges) {
  const gapSlice = str.slice(0, gapEnd);
  regex.lastIndex = gapStart;
  let match = regex.exec(gapSlice);
  while (match) {
    pushCapturedMatch(match, out, blockedRanges);
    if (match[0].length === 0) {
      regex.lastIndex =
        match.index +
        (regex.unicode && gapSlice.codePointAt(match.index) > 0xffff ? 2 : 1);
      if (regex.lastIndex > gapEnd) {
        break;
      }
    }
    match = regex.exec(gapSlice);
  }
}

function scanFiniteContextGap(
  regex,
  str,
  gapStart,
  gapEnd,
  maxLookaheadLen,
  boundedGlobalCache,
  out,
  blockedRanges
) {
  const { checkStr, rem } = computeFiniteLookaheadWindow(
    str,
    gapEnd,
    maxLookaheadLen,
    regex.unicode
  );
  const boundedGlobal = getBoundedRegex(regex, rem, false, boundedGlobalCache);
  boundedGlobal.lastIndex = gapStart;
  let match = boundedGlobal.exec(checkStr);
  while (match) {
    pushCapturedMatch(match, out, blockedRanges);
    if (match[0].length === 0) {
      boundedGlobal.lastIndex =
        match.index +
        (regex.unicode && checkStr.codePointAt(match.index) > 0xffff ? 2 : 1);
      if (boundedGlobal.lastIndex > gapEnd) {
        break;
      }
    }
    match = boundedGlobal.exec(checkStr);
  }
}

function hasTailMatchInRange(tailGlobal, state, str, minEnd, gapEnd) {
  if (minEnd > gapEnd) {
    return false;
  }
  if (state.tailExhausted) {
    return false;
  }
  if (state.tailMatch && state.tailMatch.index >= minEnd) {
    return state.tailMatch.index <= gapEnd;
  }
  tailGlobal.lastIndex = minEnd;
  const match = tailGlobal.exec(str);
  state.tailMatch = match;
  if (!match) {
    state.tailExhausted = true;
    return false;
  }
  return match.index <= gapEnd;
}

function getNextRelaxedGapMatch(branch, branchGapRelaxed, b, gapSlice, pos) {
  if (!branch.relaxedGlobal) {
    return undefined;
  }
  let cached = branchGapRelaxed[b];
  if (cached === undefined || (cached && cached.index < pos)) {
    branch.relaxedGlobal.lastIndex = pos;
    cached = branch.relaxedGlobal.exec(gapSlice);
    branchGapRelaxed[b] = cached;
  }
  return cached;
}

function nextBranchGapMatch(
  branch,
  state,
  str,
  pos,
  gapEnd,
  gapSlice,
  branchGlobalCaches,
  branchStickyCaches,
  branchGapRelaxed,
  b
) {
  const ctx = branch.context;
  if (!ctx.hasRightContext) {
    branch.global.lastIndex = pos;
    return branch.global.exec(gapSlice);
  }

  if (ctx.maxLookaheadLen < Infinity) {
    const { checkStr, rem } = computeFiniteLookaheadWindow(
      str,
      gapEnd,
      ctx.maxLookaheadLen,
      branch.global.unicode
    );
    let cache = branchGlobalCaches.get(branch);
    if (!cache) {
      cache = new Map();
      branchGlobalCaches.set(branch, cache);
    }
    const bounded = getBoundedRegex(branch.global, rem, false, cache);
    bounded.lastIndex = pos;
    return bounded.exec(checkStr);
  }

  if (state.exhausted) {
    return null;
  }

  let searchPos = pos;
  if (state.match && state.match.index >= searchPos) {
    if (state.match.index > gapEnd) {
      return null;
    }
    if (state.match.index + state.match[0].length <= gapEnd) {
      return state.match;
    }
  }

  while (searchPos <= gapEnd) {
    if (
      branch.tailGlobal &&
      !hasTailMatchInRange(
        branch.tailGlobal,
        state,
        str,
        searchPos + ctx.minConsumedLen,
        gapEnd
      )
    ) {
      return null;
    }

    let m;
    if (state.match && state.match.index >= searchPos) {
      m = state.match;
    } else {
      branch.global.lastIndex = searchPos;
      m = branch.global.exec(str);
      state.match = m;
      if (!m) {
        state.exhausted = true;
        return null;
      }
    }

    if (m.index > gapEnd) {
      return null;
    }

    if (m.index + m[0].length <= gapEnd) {
      return m;
    }

    const relaxed = getNextRelaxedGapMatch(
      branch,
      branchGapRelaxed,
      b,
      gapSlice,
      m.index
    );
    if (relaxed === null) {
      return null;
    }
    if (relaxed && relaxed.index > m.index) {
      searchPos = relaxed.index;
      continue;
    }

    let stickyCache = branchStickyCaches.get(branch);
    if (!stickyCache) {
      stickyCache = new Map();
      branchStickyCaches.set(branch, stickyCache);
    }
    const shorter = matchBoundedStickyAtStart(
      branch.sticky,
      ctx,
      str,
      m.index,
      gapEnd,
      stickyCache
    );
    if (shorter) {
      return shorter;
    }
    searchPos = m.index + 1;
  }

  return null;
}

function matchBranchStickyAt(
  branch,
  state,
  str,
  p,
  gapEnd,
  gapSlice,
  branchStickyCaches
) {
  const ctx = branch.context;
  if (!ctx.hasRightContext) {
    branch.sticky.lastIndex = p;
    return branch.sticky.exec(gapSlice);
  }

  if (ctx.maxLookaheadLen === Infinity) {
    if (state.exhausted) {
      return null;
    }
    if (state.match && state.match.index > p) {
      return null;
    }
    if (
      state.match &&
      state.match.index === p &&
      state.match.index + state.match[0].length <= gapEnd
    ) {
      return state.match;
    }

    if (
      branch.tailGlobal &&
      !hasTailMatchInRange(
        branch.tailGlobal,
        state,
        str,
        p + ctx.minConsumedLen,
        gapEnd
      )
    ) {
      return null;
    }

    if (branch.relaxedSticky) {
      branch.relaxedSticky.lastIndex = p;
      if (!branch.relaxedSticky.exec(gapSlice)) {
        return null;
      }
    }

    branch.sticky.lastIndex = p;
    const full = branch.sticky.exec(str);
    if (!full) {
      return null;
    }
    if (full.index + full[0].length <= gapEnd) {
      return full;
    }
  }

  let stickyCache = branchStickyCaches.get(branch);
  if (!stickyCache) {
    stickyCache = new Map();
    branchStickyCaches.set(branch, stickyCache);
  }
  return matchBoundedStickyAtStart(
    branch.sticky,
    ctx,
    str,
    p,
    gapEnd,
    stickyCache
  );
}

function scanSplitBranchesGap(
  branches,
  branchStates,
  str,
  gapStart,
  gapEnd,
  branchGlobalCaches,
  branchStickyCaches,
  out,
  blockedRanges
) {
  const gapSlice = str.slice(0, gapEnd);
  const count = branches.length;
  const current = new Array(count).fill(undefined);
  const branchGapRelaxed = new Array(count).fill(undefined);
  const isLargeGap = gapEnd - gapStart > STICKY_PREFIX_LIMIT;
  let pos = gapStart;

  while (pos <= gapEnd) {
    let bestIdx = -1;
    let bestStart = Infinity;
    let bestMatch = null;

    for (let b = 0; b < count; b++) {
      if (bestStart === pos) {
        break;
      }

      let m = current[b];
      if (m === undefined) {
        const branch = branches[b];
        const ctx = branch.context;
        const maxStart = gapEnd - ctx.minConsumedLen;
        if (maxStart < pos) {
          current[b] = null;
          continue;
        }
        if (
          branch.tailGlobal &&
          !hasTailMatchInRange(
            branch.tailGlobal,
            branchStates[b],
            str,
            pos + ctx.minConsumedLen,
            gapEnd
          )
        ) {
          current[b] = null;
          continue;
        }
        const prefixEnd =
          bestStart < Infinity
            ? Math.min(bestStart, maxStart + 1)
            : maxStart + 1;

        if (isLargeGap && ctx.maxLookaheadLen === Infinity) {
          const state = branchStates[b];
          if (state.exhausted) {
            current[b] = null;
            continue;
          }
          if (!state.match || state.match.index < pos) {
            branch.global.lastIndex = pos;
            state.match = branch.global.exec(str);
            if (!state.match) {
              state.exhausted = true;
              current[b] = null;
              continue;
            }
          }
          if (state.match.index > gapEnd) {
            current[b] = null;
            continue;
          }
          if (state.match.index + state.match[0].length <= gapEnd) {
            m = state.match;
            current[b] = m;
          } else if (state.match.index >= prefixEnd) {
            continue;
          } else {
            const relaxed = getNextRelaxedGapMatch(
              branch,
              branchGapRelaxed,
              b,
              gapSlice,
              state.match.index
            );
            if (relaxed === null) {
              current[b] = null;
              continue;
            }
            const startPos = relaxed
              ? Math.max(state.match.index, relaxed.index)
              : state.match.index;
            if (startPos >= prefixEnd) {
              continue;
            }
            if (prefixEnd - startPos <= STICKY_PREFIX_LIMIT) {
              m = null;
              for (let p = startPos; p < prefixEnd; p++) {
                const found = matchBranchStickyAt(
                  branch,
                  state,
                  str,
                  p,
                  gapEnd,
                  gapSlice,
                  branchStickyCaches
                );
                if (found) {
                  m = found;
                  break;
                }
              }
              if (m || bestStart === Infinity) {
                current[b] = m;
              }
            } else {
              m = nextBranchGapMatch(
                branch,
                state,
                str,
                startPos,
                gapEnd,
                gapSlice,
                branchGlobalCaches,
                branchStickyCaches,
                branchGapRelaxed,
                b
              );
              current[b] = m;
            }
          }
        } else if (
          (bestStart < Infinity || ctx.maxLookaheadLen === Infinity) &&
          prefixEnd - pos <= STICKY_PREFIX_LIMIT
        ) {
          m = null;
          for (let p = pos; p < prefixEnd; p++) {
            const found = matchBranchStickyAt(
              branch,
              branchStates[b],
              str,
              p,
              gapEnd,
              gapSlice,
              branchStickyCaches
            );
            if (found) {
              m = found;
              break;
            }
          }
          if (m || bestStart === Infinity) {
            current[b] = m;
          }
        } else {
          m = nextBranchGapMatch(
            branch,
            branchStates[b],
            str,
            pos,
            gapEnd,
            gapSlice,
            branchGlobalCaches,
            branchStickyCaches,
            branchGapRelaxed,
            b
          );
          current[b] = m;
        }
      }

      if (m && m.index < bestStart) {
        bestStart = m.index;
        bestIdx = b;
        bestMatch = m;
      }
    }

    if (bestIdx === -1) {
      break;
    }

    pushCapturedMatch(bestMatch, out, blockedRanges);
    pos = bestMatch.index + Math.max(bestMatch[0].length, 1);

    if (pos > gapEnd) {
      break;
    }

    for (let b = 0; b < count; b++) {
      const m = current[b];
      if (m && m.index < pos) {
        current[b] = undefined;
      }
    }
  }
}

export function buildWatchedWordReplacers(watchedWordsReplace, unicode) {
  if (!watchedWordsReplace) {
    return null;
  }

  const flags = unicode ? "gud" : "gd";
  const replacers = Object.entries(watchedWordsReplace).map(
    ([regexpString, options]) => {
      const rightContext = unicode
        ? {
            hasRightContext: true,
            maxLookaheadLen: 1,
            maxLookbehindLen: 1,
            minConsumedLen: 0,
            canMatchEmpty: true,
          }
        : analyzeRightContext(regexpString);
      if (!unicode && rightContext.maxLookaheadLen === Infinity) {
        rightContext.branches = splitTopLevelAlternation(regexpString, flags);
      }
      return {
        regex: new RegExp(regexpString, flags),
        replacement: options.replacement ?? "",
        html: Boolean(options.html),
        unicode,
        rightContext,
      };
    }
  );

  return replacers.length > 0 ? replacers : null;
}

export function findReplacerMatches(
  regex,
  str,
  unicode,
  rightContext,
  blockedRanges
) {
  const out = [];
  regex.lastIndex = 0;
  let cIdx = 0;
  let boundedCache = null;
  let branchGlobalCaches = null;
  let branchStickyCaches = null;
  let branchStates = null;
  let match = regex.exec(str);
  while (match) {
    const captured = match[1];
    if (captured !== undefined) {
      const fullStart = match.index;
      const fullEnd = fullStart + match[0].length;

      if (blockedRanges) {
        while (
          cIdx < blockedRanges.length &&
          blockedRanges[cIdx].end <= fullStart
        ) {
          cIdx++;
        }
        if (
          cIdx < blockedRanges.length &&
          blockedRanges[cIdx].start < fullEnd
        ) {
          if (
            unicode ||
            rightContext.maxLookaheadLen < Infinity ||
            rightContext.branches
          ) {
            let lastOverlap = cIdx;
            while (
              lastOverlap + 1 < blockedRanges.length &&
              blockedRanges[lastOverlap + 1].start < fullEnd
            ) {
              lastOverlap++;
            }

            let searchPos = fullStart;
            const useSplitBranches =
              !unicode &&
              rightContext.maxLookaheadLen === Infinity &&
              rightContext.branches;
            const finiteRightContext =
              rightContext.hasRightContext &&
              rightContext.maxLookaheadLen < Infinity;

            if (finiteRightContext) {
              boundedCache ??= new Map();
            } else if (useSplitBranches) {
              branchGlobalCaches ??= new Map();
              branchStickyCaches ??= new Map();
              branchStates ??= rightContext.branches.map(() => ({
                match: null,
                exhausted: false,
                tailMatch: null,
                tailExhausted: false,
              }));
            }

            for (let r = cIdx; r <= lastOverlap; r++) {
              const gapEnd = blockedRanges[r].start;
              if (
                searchPos < gapEnd ||
                (searchPos === gapEnd && rightContext.canMatchEmpty)
              ) {
                if (useSplitBranches) {
                  scanSplitBranchesGap(
                    rightContext.branches,
                    branchStates,
                    str,
                    searchPos,
                    gapEnd,
                    branchGlobalCaches,
                    branchStickyCaches,
                    out,
                    blockedRanges
                  );
                } else if (finiteRightContext) {
                  scanFiniteContextGap(
                    regex,
                    str,
                    searchPos,
                    gapEnd,
                    rightContext.maxLookaheadLen,
                    boundedCache,
                    out,
                    blockedRanges
                  );
                } else {
                  scanUncensoredGap(
                    regex,
                    str,
                    searchPos,
                    gapEnd,
                    out,
                    blockedRanges
                  );
                }
              }
              searchPos = blockedRanges[r].end;
            }
            const minNext =
              fullStart +
              (unicode && str.codePointAt(fullStart) > 0xffff ? 2 : 1);
            regex.lastIndex = Math.max(searchPos, minNext);
            cIdx = lastOverlap + 1;
            if (regex.lastIndex > str.length) {
              break;
            }
          } else if (
            fullStart < blockedRanges[cIdx].start ||
            (fullStart === blockedRanges[cIdx].start &&
              rightContext.canMatchEmpty)
          ) {
            const gapEnd = blockedRanges[cIdx].start;
            boundedCache ??= new Map();
            const shorter = matchBoundedStickyAtStart(
              regex,
              rightContext,
              str,
              fullStart,
              gapEnd,
              boundedCache
            );
            if (shorter) {
              pushCapturedMatch(shorter, out, blockedRanges);
            }
            if (fullStart === gapEnd) {
              const minNext =
                fullStart +
                (unicode && str.codePointAt(fullStart) > 0xffff ? 2 : 1);
              regex.lastIndex = Math.max(blockedRanges[cIdx].end, minNext);
              cIdx++;
              if (regex.lastIndex > str.length) {
                break;
              }
            } else if (shorter) {
              regex.lastIndex = fullStart + Math.max(shorter[0].length, 1);
            } else {
              regex.lastIndex = fullStart + 1;
            }
          } else {
            const minNext =
              fullStart +
              (unicode && str.codePointAt(fullStart) > 0xffff ? 2 : 1);
            regex.lastIndex = Math.max(blockedRanges[cIdx].end, minNext);
            cIdx++;
            if (regex.lastIndex > str.length) {
              break;
            }
          }

          match = regex.exec(str);
          continue;
        }
      }

      pushCapturedMatch(match, out, blockedRanges);
    }
    if (match[0].length === 0) {
      regex.lastIndex =
        match.index +
        (unicode && str.codePointAt(match.index) > 0xffff ? 2 : 1);
    }
    match = regex.exec(str);
  }
  return out;
}
