import { createTweenFunction } from "./animation.ts";
import { toKebabCase, TRANSFORM_PROPS } from "./css-utils.ts";
import type {
  AnimationFrame,
  AnimationProperties,
  AnimationRegistration,
  AnimationTemplate,
  OutletAnimation,
} from "./types.ts";

type Templates = Map<string, AnimationTemplate>;

/** Attach an outlet for the lifetime of its modifier. */
export function registerOutletAnimation(
  animations: AnimationRegistration[],
  animation: AnimationRegistration
) {
  animations.push(animation);
  return () => {
    const index = animations.indexOf(animation);
    if (index !== -1) {
      animations.splice(index, 1);
    }
  };
}

/** Resolve flat property maps and the explicit properties wrapper. */
export function animationProperties(
  config: OutletAnimation | null | undefined
) {
  return (
    config && Object.hasOwn(config, "properties")
      ? config.properties
      : (config ?? {})
  ) as AnimationProperties;
}

function addTransformTemplate(
  templates: Templates,
  property: string,
  animate: AnimationTemplate
) {
  const transform: AnimationTemplate =
    property === "transform"
      ? animate
      : (params) => `${property}(${animate(params)})`;
  const previous = templates.get("transform");
  templates.set(
    "transform",
    previous
      ? (params) => `${previous(params)} ${transform(params)}`
      : transform
  );
}

export function normalizeOutletAnimationConfig(
  config: OutletAnimation | null | undefined
) {
  const templates: Templates = new Map();
  const staticStyles = new Map<string, string>();
  const willChangeProperties = new Set<string>();

  const properties = animationProperties(config);

  for (const [property, value] of Object.entries(properties)) {
    if (!value || property === "willChange") {
      continue;
    }

    const isTransform =
      TRANSFORM_PROPS.has(property) || property === "transform";
    if (isTransform) {
      willChangeProperties.add("transform");
    } else if (property === "opacity") {
      willChangeProperties.add("opacity");
    }

    if (value === "ignore") {
      continue;
    }

    if (typeof value === "string") {
      staticStyles.set(toKebabCase(property), value);
      continue;
    }

    if (typeof value === "function") {
      if (isTransform) {
        addTransformTemplate(templates, property, value);
      } else {
        templates.set(property, value);
      }
      continue;
    }

    if (!Array.isArray(value)) {
      continue;
    }

    const animationFunction = ({ tween }: AnimationFrame) =>
      tween(value[0], value[1]);

    if (property === "opacity") {
      templates.set(property, animationFunction);
      continue;
    }

    if (
      !property.startsWith("scale") &&
      (!isNaN(value[0]) || !isNaN(value[1]))
    ) {
      throw new Error(
        "Keyframe values used with a 'transform' property require a unit (e.g. 'px', 'em' or '%')."
      );
    }

    addTransformTemplate(templates, property, animationFunction);
  }

  const animatedProperties = new Set<string>();
  const styleTemplates: [string, AnimationTemplate][] = [];
  for (const [property, animate] of templates) {
    const cssProperty = toKebabCase(property);
    animatedProperties.add(cssProperty);
    styleTemplates.push([cssProperty, animate]);
  }

  return {
    animatedProperties,
    staticStyles,
    styleTemplates,
    templates: [...templates],
    willChangeProperties,
  };
}

export function createOutletAnimationKeyframe(
  templates: [string, AnimationTemplate][],
  progress: number
) {
  const keyframe: Record<string, string | number> = {};
  const tween = createTweenFunction(progress);

  for (const [property, animationFunction] of templates) {
    keyframe[property] = animationFunction({ progress, tween });
  }

  return keyframe;
}
