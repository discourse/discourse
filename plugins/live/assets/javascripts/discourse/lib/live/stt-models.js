import { i18n } from "discourse-i18n";

// The selectable speech-to-text models. Each entry maps to a folder under one
// model root (a site's `live_stt_model_base_url` mirror or HuggingFace) plus
// the worker engine ("parakeet" or "cohere") that knows how to load its files.
// Default URLs are pinned to a commit because the worker caches by URL:
// updated weights must arrive under a new URL to ever be downloaded.
//
// Order here is the order shown in the selector.
export const STT_MODELS = {
  cohere_2_nano: {
    engine: "cohere",
    path: "cohere-transcribe-2-nano-q4",
  },
  cohere_2: {
    engine: "cohere",
    path: "cohere-transcribe-2-q4",
  },
  ultra: {
    engine: "parakeet",
    path: "ultra-q4",
  },
  redux: {
    engine: "parakeet",
    path: "redux-w2a8",
  },
};

export const DEFAULT_STT_MODEL = "cohere_2_nano";

const DEFAULT_MODEL_ROOT =
  "https://huggingface.co/Discourse/Discourse-STT/resolve/adea09a3f301fb6f057b3911541789a700d3a25f";

// Pre-rename key, kept so saved preferences survive.
const STORAGE_KEY = "voice:stt-model";

export function isSttModel(model) {
  return Object.hasOwn(STT_MODELS, model);
}

export function sttModelEngine(model) {
  return STT_MODELS[model]?.engine || "parakeet";
}

export function sttModelUrl(model, modelRoot) {
  const root = (modelRoot || DEFAULT_MODEL_ROOT).replace(/\/$/, "");
  return `${root}/${STT_MODELS[model].path}`;
}

export function preferredSttModel() {
  try {
    const model = localStorage.getItem(STORAGE_KEY);
    if (isSttModel(model)) {
      return model;
    }
  } catch {
    // fall through to the default
  }
  return DEFAULT_STT_MODEL;
}

export function setPreferredSttModel(model) {
  if (!isSttModel(model)) {
    return;
  }
  try {
    localStorage.setItem(STORAGE_KEY, model);
  } catch {
    // ignore storage errors
  }
}

export function sttModelLabel(model) {
  return i18n(`live.caption_settings.models.${model}`);
}

export function sttModelDescription(model) {
  return i18n(`live.caption_settings.model_descriptions.${model}`);
}

export function sttModelLanguages(model) {
  return i18n(`live.caption_settings.model_languages.${sttModelEngine(model)}`);
}
