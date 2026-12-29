import discourseTemplateMap from "discourse/lib/discourse-template-map";

export default {
  initialize() {
    if (!discourseTemplateMap.isPopulated) {
      discourseTemplateMap.setModuleNames(Object.keys(requirejs.entries));
    }
  },
};
