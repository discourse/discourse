import ScrollContent from "./d-scroll/content.gjs";
import ScrollRoot from "./d-scroll/root.gjs";
import ScrollTrigger from "./d-scroll/trigger.gjs";
import ScrollView from "./d-scroll/view.gjs";
import Backdrop from "./d-sheet/backdrop.gjs";
import BleedingBackground from "./d-sheet/bleeding-background.gjs";
import Content from "./d-sheet/content.gjs";
import Description from "./d-sheet/description.gjs";
import Handle from "./d-sheet/handle.gjs";
import Header from "./d-sheet/header.gjs";
import Outlet from "./d-sheet/outlet.gjs";
import Portal from "./d-sheet/portal.gjs";
import Root from "./d-sheet/root.gjs";
import SpecialWrapperContent from "./d-sheet/special-wrapper/content.gjs";
import SpecialWrapperRoot from "./d-sheet/special-wrapper/root.gjs";
import Title from "./d-sheet/title.gjs";
import Trigger from "./d-sheet/trigger.gjs";
import View from "./d-sheet/view.gjs";
import StackRoot from "./d-sheet-stack.gjs";
import StackOutlet from "./d-sheet-stack-outlet.gjs";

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
  Scroll: {
    Root: ScrollRoot,
    View: ScrollView,
    Content: ScrollContent,
    Trigger: ScrollTrigger,
  },
  Stack: {
    Root: StackRoot,
    Outlet: StackOutlet,
  },
};

export default DSheet;
