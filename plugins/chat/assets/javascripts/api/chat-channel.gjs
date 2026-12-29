import Component from "@glimmer/component";
import curryComponent from "ember-curry-component";
import DAsyncContent from "discourse/ui-kit/d-async-content";
import ChatSkeleton from "../discourse/components/chat-skeleton.gjs";

let loaded;

export default class LazyChatChannel extends Component {
  get module() {
    return (loaded ??= import("../discourse/components/chat-channel.gjs"));
  }

  <template>
    <DAsyncContent @asyncData={{this.module}}>
      <:loading><ChatSkeleton /></:loading>
      <:content as |module|>
        {{#let (curryComponent module.default this.args) as |ChatChannel|}}
          <ChatChannel />
        {{/let}}
      </:content>
    </DAsyncContent>
  </template>
}
