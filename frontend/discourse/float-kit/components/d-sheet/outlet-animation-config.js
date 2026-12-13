import { createTweenFunction } from "./animation.js";
import { toKebabCase, TRANSFORM_PROPS } from "./css-utils.js";

function addTransformTemplate(templates, property, animate) {
  const transform =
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

export function normalizeOutletAnimationConfig(config) {
  const templates = new Map();
  const staticStyles = new Map();
  const willChangeProperties = new Set();

  const properties =
    config && Object.hasOwn(config, "properties")
      ? config.properties
      : (config ?? {});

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

    const animationFunction = ({ tween }) => tween(value[0], value[1]);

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

  const animatedProperties = new Set();
  const styleTemplates = [];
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

export function createOutletAnimationKeyframe(templates, progress) {
  const keyframe = {};
  const tween = createTweenFunction(progress);

  for (const [property, animationFunction] of templates) {
    keyframe[property] = animationFunction({ progress, tween });
  }

  return keyframe;
}
