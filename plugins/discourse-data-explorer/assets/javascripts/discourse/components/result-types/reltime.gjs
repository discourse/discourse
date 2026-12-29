import Component from "@glimmer/component";
import { trustHTML } from "@ember/template";
import { autoUpdatingRelativeAge } from "discourse/lib/formatter";

export default class Reltime extends Component {
  get relativeAge() {
    return trustHTML(
      autoUpdatingRelativeAge(new Date(this.args.ctx.value), { title: true })
    );
  }

  <template>{{this.relativeAge}}</template>
}
