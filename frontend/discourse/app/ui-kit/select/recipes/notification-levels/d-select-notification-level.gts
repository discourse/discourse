import Component from "@glimmer/component";
import { action } from "@ember/object";
import { NotificationLevels } from "discourse/lib/notification-levels";
import DSelect, {
  type DSelectSignature,
} from "discourse/ui-kit/select/d-select";
import type { SelectRecipeArgs } from "discourse/ui-kit/select/recipes/-internals/recipe-args";
import type {
  SelectTexts,
  SelectValue,
} from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

/** A notification level the picker offers. */
export interface NotificationLevelRecord {
  id: number;
  name: string;
  /** The level's icon, shown in the list and in the trigger. */
  icon: string;
  /** What the level notifies about. */
  description?: string;
}

/** The notification level picker's arguments. */
interface DSelectNotificationLevelSignature {
  Args: Pick<
    DSelectSignature["Args"],
    | "ariaLabelledBy"
    | "ariaRequired"
    | "contentClass"
    | "describedBy"
    | "disabled"
    | "iconOnly"
    | "id"
    | "invalid"
    | "showCaret"
    | "texts"
  > &
    SelectRecipeArgs & {
      /** The levels offered, in order. */
      options: NotificationLevelRecord[];
      /** The held level's id. Holding none means the normal level. */
      value?: number | null;
      /** Receives the picked level's id. */
      onChange?: (level: number) => void;
    };
  Element: HTMLElement;
}

/** Picks how much to be notified about something. */
export default class DSelectNotificationLevel extends Component<DSelectNotificationLevelSignature> {
  kindTexts: SelectTexts = {
    ariaLabel: i18n("select_notification_level.level"),
  };

  get value(): number {
    return this.args.value ?? NotificationLevels.REGULAR;
  }

  /** A trigger without text needs an icon of its own; otherwise the held option draws it. */
  get icon(): string | undefined {
    return this.args.iconOnly
      ? this.args.options.find(({ id }) => id === this.value)?.icon
      : undefined;
  }

  /** Also reports the normal level when it is picked over none, which shows the same. */
  @action
  onSelect(value: SelectValue) {
    if (value !== this.args.value) {
      this.args.onChange?.(value as number);
    }
  }

  <template>
    <DSelect
      class="d-select-notification-level"
      ...attributes
      @ariaLabelledBy={{@ariaLabelledBy}}
      @ariaRequired={{@ariaRequired}}
      @clearMode="never"
      @contentClass={{@contentClass}}
      @describedBy={{@describedBy}}
      @descriptionField="description"
      @disabled={{@disabled}}
      @icon={{this.icon}}
      @iconField="icon"
      @iconOnly={{@iconOnly}}
      @id={{@id}}
      @identifier={{@identifier}}
      @instanceContext={{@instanceContext}}
      @invalid={{@invalid}}
      @kind="select-notification-level"
      @kindTexts={{this.kindTexts}}
      @onSelect={{this.onSelect}}
      @options={{@options}}
      @selectedIcon={{@selectedIcon}}
      @showCaret={{@showCaret}}
      @texts={{@texts}}
      @value={{this.value}}
      @variant="static"
    />
  </template>
}
