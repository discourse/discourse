import { prefersReducedMotion } from "discourse/lib/utilities";
import { capabilities } from "discourse/services/capabilities";
import type {
  AnimationFrame,
  AnimationOptions,
  AnimationSettings,
} from "./types.ts";

export type TravelType = "entering" | "exiting" | "stepping";

type BezierPoints = [number, number, number, number];

const NEWTON_RAPHSON_ITERATIONS = 4;
const BINARY_SUBDIVISION_THRESHOLD = 1e-7;
const BINARY_SUBDIVISION_ITERATIONS = 10;
const BEZIER_SAMPLE_SIZE = 11;
const BEZIER_SAMPLE_INTERVAL = 0.1;
const DERIVATIVE_THRESHOLD = 0.001;

const DEFAULT_ANIMATION_DURATION = 250;
const SPRING_STIFFNESS_DEFAULT = 300;
const SPRING_DAMPING_DEFAULT = 34;
const SPRING_MASS_DEFAULT = 1;
const SPRING_PRECISION_DEFAULT = 0.1;
const MAX_SPRING_SAMPLES = 10_000;

const SPRING_CONSTANT_SCALE = 0.000001;
const DAMPING_CONSTANT_SCALE = 0.001;
const VELOCITY_THRESHOLD_SCALE = 22;
const POSITION_THRESHOLD_SCALE = 10;
const EASE: BezierPoints = [0.25, 0.1, 0.25, 1];
const STANDARD_EASINGS = new Map<string, BezierPoints>([
  ["ease", EASE],
  ["ease-in", [0.42, 0, 1, 1]],
  ["ease-out", [0, 0, 0.58, 1]],
  ["ease-in-out", [0.42, 0, 0.58, 1]],
]);

const SMOOTH_SPRING = { stiffness: 580, damping: 60, mass: 1.35 };
const EXITING_SPRING = {
  easing: "spring",
  stiffness: 520,
  damping: 44,
  mass: 1,
};
const SPRING_PRESETS = new Map([
  ["gentle", { stiffness: 560, damping: 68, mass: 1.85 }],
  ["smooth", SMOOTH_SPRING],
  ["snappy", { stiffness: 350, damping: 34, mass: 0.9 }],
  ["brisk", { stiffness: 350, damping: 28, mass: 0.65 }],
  ["bouncy", { stiffness: 240, damping: 19, mass: 0.7 }],
  ["elastic", { stiffness: 260, damping: 20, mass: 1 }],
]);

/** Apply the phase's spring defaults unless a preset or named easing takes precedence. */
export function resolveAnimationSettings(
  settings: AnimationSettings,
  type: TravelType
): AnimationOptions {
  const options: AnimationOptions =
    typeof settings === "string" ? { preset: settings } : (settings ?? {});
  const { preset, easing } = options;
  const spring = preset ? SPRING_PRESETS.get(preset) : undefined;
  const namedEasing =
    easing === "spring" ||
    easing === "linear" ||
    (easing && STANDARD_EASINGS.has(easing));
  const fallback = type === "exiting" ? EXITING_SPRING : SMOOTH_SPRING;

  return {
    skip: prefersReducedMotion(),
    easing: "spring",
    ...options,
    ...(spring ?? (namedEasing ? {} : fallback)),
  };
}

export function parseCubicBezier(easing: string) {
  const prefix = "cubic-bezier(";
  if (!easing.startsWith(prefix)) {
    return null;
  }

  const points = easing
    .slice(prefix.length, -1)
    .split(",")
    .map((p) => parseFloat(p.trim()));

  return points.length === 4 && !points.some(isNaN)
    ? (points as BezierPoints)
    : null;
}

function bezierValue(t: number, p1: number, p2: number) {
  return (((1 - 3 * p2 + 3 * p1) * t + (3 * p2 - 6 * p1)) * t + 3 * p1) * t;
}

function bezierDerivative(t: number, p1: number, p2: number) {
  return 3 * (1 - 3 * p2 + 3 * p1) * t * t + 2 * (3 * p2 - 6 * p1) * t + 3 * p1;
}

function newtonRaphsonIterate(
  x: number,
  guessT: number,
  x1: number,
  x2: number
) {
  for (let i = 0; i < NEWTON_RAPHSON_ITERATIONS; ++i) {
    const derivative = bezierDerivative(guessT, x1, x2);
    if (derivative === 0) {
      break;
    }
    const currentX = bezierValue(guessT, x1, x2) - x;
    guessT -= currentX / derivative;
  }
  return guessT;
}

function binarySubdivide(
  x: number,
  start: number,
  end: number,
  x1: number,
  x2: number
) {
  let mid;
  let currentX;
  let iterations = 0;

  do {
    mid = start + (end - start) / 2;
    currentX = bezierValue(mid, x1, x2) - x;
    if (currentX > 0) {
      end = mid;
    } else {
      start = mid;
    }
  } while (
    Math.abs(currentX) > BINARY_SUBDIVISION_THRESHOLD &&
    ++iterations < BINARY_SUBDIVISION_ITERATIONS
  );

  return mid;
}

function getTForX(
  x: number,
  x1: number,
  x2: number,
  sampleValues: Float32Array
) {
  let intervalStart = 0;
  let i = 1;
  for (; i !== BEZIER_SAMPLE_SIZE - 1 && sampleValues[i] <= x; ++i) {
    intervalStart += BEZIER_SAMPLE_INTERVAL;
  }
  const guessT =
    intervalStart +
    ((x - sampleValues[--i]) / (sampleValues[i + 1] - sampleValues[i])) *
      BEZIER_SAMPLE_INTERVAL;
  const derivative = bezierDerivative(guessT, x1, x2);

  if (derivative >= DERIVATIVE_THRESHOLD) {
    return newtonRaphsonIterate(x, guessT, x1, x2);
  }

  if (derivative === 0) {
    return guessT;
  }

  return binarySubdivide(
    x,
    intervalStart,
    intervalStart + BEZIER_SAMPLE_INTERVAL,
    x1,
    x2
  );
}

export function createCubicBezierEasing(
  x1: number,
  y1: number,
  x2: number,
  y2: number
) {
  if (!(0 <= x1 && x1 <= 1 && 0 <= x2 && x2 <= 1)) {
    throw new Error("bezier x values must be in [0, 1] range");
  }

  if (x1 === y1 && x2 === y2) {
    return (t: number) => t;
  }

  const sampleValues = new Float32Array(BEZIER_SAMPLE_SIZE);

  for (let i = 0; i < BEZIER_SAMPLE_SIZE; ++i) {
    sampleValues[i] = bezierValue(i * BEZIER_SAMPLE_INTERVAL, x1, x2);
  }

  return (time: number) => {
    if (time === 0 || time === 1) {
      return time;
    }

    return bezierValue(getTForX(time, x1, x2, sampleValues), y1, y2);
  };
}

function calculateSpringAnimation(
  config: AnimationOptions & { fromPosition: number; toPosition: number }
) {
  const mass = config.mass ?? SPRING_MASS_DEFAULT;
  const stiffness = config.stiffness ?? SPRING_STIFFNESS_DEFAULT;
  const damping = config.damping ?? SPRING_DAMPING_DEFAULT;
  const initialVelocity = config.initialVelocity ?? 0;
  const fromPosition = config.fromPosition ?? 0;
  const toPosition = config.toPosition ?? 1;
  const precision = config.precision ?? SPRING_PRECISION_DEFAULT;

  const distance = Math.abs(toPosition - fromPosition);

  if (distance === 0) {
    return [];
  }

  const progressValues = [];
  let position = 0;
  let velocity = initialVelocity;

  const springConstant = -stiffness * SPRING_CONSTANT_SCALE;
  const dampingConstant = -damping * DAMPING_CONSTANT_SCALE;
  const velocityThreshold = precision / VELOCITY_THRESHOLD_SCALE;
  const positionThreshold = precision * POSITION_THRESHOLD_SCALE;

  do {
    const springForce = springConstant * (position - distance);
    const dampingForce = dampingConstant * velocity;
    const acceleration = (springForce + dampingForce) / mass;

    velocity += acceleration;
    position += velocity;

    // Custom springs may never settle. Finish instantly instead of blocking the UI.
    if (
      !Number.isFinite(position) ||
      progressValues.length >= MAX_SPRING_SAMPLES
    ) {
      return [];
    }

    progressValues.push(position / distance);
  } while (
    Math.abs(velocity) > velocityThreshold ||
    Math.abs(distance - position) > positionThreshold
  );

  return progressValues;
}

/** Sample a spring or timing curve at millisecond intervals. */
export function generateAnimationConfig(config: {
  origin?: number;
  destination?: number;
  animationConfig?: AnimationOptions;
}) {
  const origin = config.origin ?? 0;
  const destination = config.destination ?? 1;
  const animationConfig = config.animationConfig ?? {};

  const { easing, delay: requestedDelay = 0 } = animationConfig;
  const delay = Number.isFinite(requestedDelay) ? requestedDelay : 0;
  if (!easing || easing === "spring") {
    const progressValuesArray = calculateSpringAnimation({
      ...animationConfig,
      fromPosition: origin,
      toPosition: destination,
    });
    return {
      progressValuesArray,
      duration: progressValuesArray.length,
      easing: "linear",
      delay,
    };
  }

  const duration = animationConfig.duration ?? DEFAULT_ANIMATION_DURATION;
  const progressValues = [];

  if (!Number.isFinite(duration) || duration <= 0) {
    return {
      progressValuesArray: [],
      duration: 0,
      easing: "linear",
      delay,
    };
  }

  if (easing === "linear") {
    const steps = Math.max(1, Math.ceil(duration) - 1);
    for (let i = 0; i <= steps; i++) {
      progressValues.push(i / steps);
    }
  } else {
    const points =
      STANDARD_EASINGS.get(easing) ?? parseCubicBezier(easing) ?? EASE;
    const interpolate = createCubicBezierEasing(...points);
    const steps = Math.ceil(duration);
    for (let i = 0; i <= steps; i++) {
      progressValues.push(interpolate(i / steps));
    }
  }

  return {
    progressValuesArray: progressValues,
    easing: "linear",
    duration,
    delay,
  };
}

export function createTweenFunction(progress: number): AnimationFrame["tween"] {
  return (start, end) => `calc(${start} + (${end} - ${start}) * ${progress})`;
}

export function supportsLinearEasing() {
  return (
    CSS.supports("transition-timing-function", "linear(0, 1)") &&
    !capabilities.isWebKit
  );
}
