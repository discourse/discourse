import Component from "@glimmer/component";

export default class FKBaseControl extends Component {
  get field() {
    return this.args.field;
  }
}
