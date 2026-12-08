import Component from "@glimmer/component";
import lazyComponent from "../../lib/lazy-component.gjs";
import { showPostAIHelper } from "../../lib/show-ai-helper.js";

const AiSplitTopicSuggester = lazyComponent(
  () => import("../../components/ai-split-topic-suggester.gjs")
);

export default class AiTitleSuggestion extends Component {
  static shouldRender(args, context) {
    return showPostAIHelper(args, context);
  }

  <template>
    <AiSplitTopicSuggester
      @mode="suggest_title"
      @selectedPosts={{@outletArgs.selectedPosts}}
      @updateAction={{@outletArgs.updateTopicName}}
    />
  </template>
}
