// Choice settings whose options must be created elsewhere first.
const CREATE_CHOICE_LINKS = {
  ai_default_llm_model: {
    route: "adminPlugins.show.discourse-ai-llms.new",
    query: {},
    labelKey: "discourse_ai.features.setup.add_llm",
    descriptionKey: "discourse_ai.features.setup.no_llms",
  },
  ai_reviewable_action_decision_model: {
    route: "adminPlugins.show.discourse-ai-models.new",
    query: { type: "decision" },
    labelKey: "discourse_ai.features.review_queue.add_model",
    descriptionKey: "discourse_ai.features.review_queue.no_models",
  },
  ai_embeddings_selected_model: {
    route: "adminPlugins.show.discourse-ai-models.new",
    query: { type: "embedding" },
    labelKey: "discourse_ai.features.embeddings.add_model",
    descriptionKey: "discourse_ai.features.embeddings.no_models",
  },
};

/**
 * Where to create the first option for a choice setting that has none, so a
 * form offers that instead of an empty dropdown.
 *
 * @param {{ setting: string, valid_values?: Array }} [setting]
 * @returns {{ route: string, query: Object, labelKey: string,
 *   descriptionKey: string } | null}
 */
export function missingChoicesLink(setting) {
  if (setting?.valid_values?.length) {
    return null;
  }
  return CREATE_CHOICE_LINKS[setting?.setting] ?? null;
}
