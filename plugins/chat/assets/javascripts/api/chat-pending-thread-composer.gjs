import Component from "@glimmer/component";
import curryComponent from "ember-curry-component";
import DAsyncContent from "discourse/ui-kit/d-async-content";

let loaded;

export default class LazyChatPendingThreadComposer extends Component {
  get module() {
    return (loaded ??=
      import("../discourse/components/chat/composer/pending-thread.js"));
  }

  <template>
    <DAsyncContent @asyncData={{this.module}}>
      <:loading></:loading>
      <:content as |module|>
        {{#let
          (curryComponent module.default this.args)
          as |ChatPendingThreadComposer|
        }}
          <ChatPendingThreadComposer />
        {{/let}}
      </:content>
    </DAsyncContent>
  </template>
}
