import { withPluginApi } from "discourse/lib/plugin-api";
import Site from "discourse/models/site";
import NestedRootAd from "../components/nested-root-ad.gjs";
import PostBottomAd from "../components/post-bottom-ad.gjs";

export default {
  name: "initialize-ad-plugin",
  initialize(container) {
    withPluginApi((api) => {
      customizePost(api);
    });

    const messageBus = container.lookup("service:message-bus");
    const currentUser = container.lookup("service:current-user");

    // Anonymous viewers are pushed the set they would be served anyway, which is
    // identical for all of them. A member's set depends on their groups and
    // category access, so members get a ping and refetch their own.
    if (currentUser) {
      const houseCreatives = container.lookup("service:house-creatives-config");
      messageBus.subscribe("/site/house-creatives/changed", function () {
        houseCreatives.onSignal();
      });
    } else {
      messageBus.subscribe(
        "/site/house-creatives/anonymous",
        function (houseCreatives) {
          Site.currentProp("house_creatives", houseCreatives);
        }
      );
    }

    const dfpConfig = container.lookup("service:dfp-config");
    messageBus.subscribe(
      "/site/dfp-category-settings/changed",
      function (payload) {
        dfpConfig.onSignal(payload);
      }
    );
  },
};

function customizePost(api) {
  api.renderAfterWrapperOutlet(
    "post-article",
    <template>
      {{#unless @nestedReplyView}}
        <div class="ad-connector">
          <PostBottomAd @model={{@post}} />
        </div>
      {{/unless}}
    </template>
  );

  api.renderInOutlet("nested-roots-between", NestedRootAd);
}
