import { get } from "@ember/object";
import { cloneJSON } from "discourse/lib/object";

const originalSettings = {};
const currentSettings = {};
const settings = {};

export function registerSettings(themeId, settingsObject) {
  if (settings[themeId] && currentSettings[themeId]) {
    return;
  }
  originalSettings[themeId] = cloneJSON(settingsObject);
  currentSettings[themeId] = settingsObject;
  const s = (settings[themeId] ??= {});
  Object.keys(s).forEach((key) => {
    if (!Object.hasOwn(settingsObject, key)) {
      delete s[key];
    }
  });
  Object.keys(settingsObject).forEach((key) => {
    if (!Object.hasOwn(s, key)) {
      Object.defineProperty(s, key, {
        configurable: true,
        enumerable: true,
        get() {
          return currentSettings[themeId]?.[key];
        },
        set(newVal) {
          if (currentSettings[themeId]) {
            currentSettings[themeId][key] = newVal;
          }
        },
      });
    }
  });
}

export function getSetting(themeId, settingKey) {
  if (settings[themeId]) {
    return get(settings[themeId], settingKey);
  }
  return null;
}

export function getObjectForTheme(themeId) {
  return settings[themeId];
}

export function resetSettings() {
  Object.keys(originalSettings).forEach((themeId) => {
    Object.keys(originalSettings[themeId]).forEach((key) => {
      const original = originalSettings[themeId][key];
      if (original && typeof original === "object") {
        // special handling for the theme_uploads and theme_uploads_local magic
        // objects in settings
        settings[themeId][key] = cloneJSON(original);
      } else {
        settings[themeId][key] = original;
      }
    });
  });
}

export function clearSettings() {
  Object.keys(originalSettings).forEach((themeId) => {
    delete originalSettings[themeId];
  });
  Object.keys(currentSettings).forEach((themeId) => {
    delete currentSettings[themeId];
  });
  Object.keys(settings).forEach((themeId) => {
    Object.keys(settings[themeId]).forEach((key) => {
      delete settings[themeId][key];
    });
  });
}
