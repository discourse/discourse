import { ajax } from "discourse/lib/ajax";
import { withPluginApi } from "discourse/lib/plugin-api";

export default {
  name: "ai-concepts-filter",

  initialize() {
    withPluginApi((api) => {
      api.registerFilterTypeSuggester("concept", async ({ searchTerm }) => {
        const response = await ajax(
          "/discourse-ai/concepts/filter/search.json",
          {
            data: { q: searchTerm || "", limit: 10 },
          }
        );

        return (response.results || []).map((concept) => ({
          term: concept.slug || concept.name,
          quote: !concept.slug,
          description:
            concept.count > 0
              ? `${concept.name} (${concept.count})`
              : concept.name,
        }));
      });
    });
  },
};
