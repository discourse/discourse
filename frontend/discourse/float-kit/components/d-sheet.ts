import type { WithBoundArgs } from "@glint/template";
import Scroll from "discourse/float-kit/components/d-scroll";
import Backdrop from "./d-sheet/backdrop.gts";
import BleedingBackground from "./d-sheet/bleeding-background.gts";
import Content from "./d-sheet/content.gts";
import Description from "./d-sheet/description.gts";
import Handle from "./d-sheet/handle.gts";
import Header from "./d-sheet/header.gts";
import Outlet from "./d-sheet/outlet.gts";
import Portal from "./d-sheet/portal.gts";
import Root from "./d-sheet/root.gts";
import SpecialWrapperContent from "./d-sheet/special-wrapper/content.gts";
import SpecialWrapperRoot from "./d-sheet/special-wrapper/root.gts";
import Title from "./d-sheet/title.gts";
import Trigger from "./d-sheet/trigger.gts";
import View from "./d-sheet/view.gts";
import StackRoot from "./d-sheet-stack.gts";
import StackOutlet from "./d-sheet-stack-outlet.gts";

export type { default as SheetController } from "./d-sheet/controller.ts";
export type { PresentationArgs } from "./d-sheet/types.ts";

/** Public controls shared by sheet presets. */
export interface SheetControls<Content> {
  /** Button that presents this sheet. */
  Trigger: WithBoundArgs<typeof Trigger, "sheet" | "forComponent">;
  /** Portaled dialog. Attributes and modifiers apply to the dialog itself. */
  Content: Content;
  /** Request presentation from a custom control. */
  present: () => void;
  /** Request dismissal from outside the dialog. */
  dismiss: () => void;
}

/** Components and actions available inside a sheet dialog. */
export interface SheetContent {
  /** Visible heading that names this dialog. */
  Title: WithBoundArgs<typeof Title, "sheet">;
  /** Supporting text announced with the heading. */
  Description: WithBoundArgs<typeof Description, "sheet">;
  /** Button for a sheet action such as dismissal. */
  Trigger: WithBoundArgs<typeof Trigger, "sheet">;
  /** Request dismissal after completing an action. */
  dismiss: () => void;
}

const DSheet = {
  Root,
  Backdrop,
  BleedingBackground,
  Handle,
  Outlet,
  Portal,
  View,
  Content,
  Description,
  Trigger,
  Header,
  Title,
  SpecialWrapper: {
    Root: SpecialWrapperRoot,
    Content: SpecialWrapperContent,
  },
  Scroll,
  Stack: {
    Root: StackRoot,
    Outlet: StackOutlet,
  },
};

export default DSheet;
