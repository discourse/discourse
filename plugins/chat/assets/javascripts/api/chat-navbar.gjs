import Component from "@glimmer/component";
import curryComponent from "ember-curry-component";
import DAsyncContent from "discourse/ui-kit/d-async-content";

let loaded;

export default class LazyChatNavbar extends Component {
  get module() {
    return (loaded ??= import("../discourse/components/chat/navbar/index.gjs"));
  }

  <template>
    <DAsyncContent @asyncData={{this.module}}>
      <:loading>
        <div class="c-navbar-container"><nav class="c-navbar"></nav></div>
      </:loading>
      <:content as |module|>
        {{#let (curryComponent module.default this.args) as |ChatNavbar|}}
          <ChatNavbar as |navbar|>{{yield navbar}}</ChatNavbar>
        {{/let}}
      </:content>
    </DAsyncContent>
  </template>
}
