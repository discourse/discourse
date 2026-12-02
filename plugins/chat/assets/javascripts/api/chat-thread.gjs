import Component from "@glimmer/component";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import ChatSkeleton from "../discourse/components/chat-skeleton.gjs";

let loaded;

export default class LazyChatThread extends Component {
  get module() {
    return (loaded ??= import("../discourse/components/chat-thread.gjs"));
  }

  <template>
    <DAsyncContent @asyncData={{this.module}}>
      <:loading><ChatSkeleton /></:loading>
      <:content as |module|>
        <module.default
          @channel={{@channel}}
          @initialDraft={{@initialDraft}}
          @targetMessageId={{@targetMessageId}}
          @thread={{@thread}}
        />
      </:content>
    </DAsyncContent>
  </template>
}
