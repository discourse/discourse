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
