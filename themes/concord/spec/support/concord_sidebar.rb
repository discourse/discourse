# frozen_string_literal: true

RSpec.shared_context "with the Concord sidebar" do
  fab!(:admin)
  fab!(:group)
  fab!(:category) { Fabricate(:category, name: "Lounge") }
  fab!(:chat_channel) { Fabricate(:category_channel, chatable: category, name: "hangout") }
  fab!(:voice_room) { Fabricate(:live_room, name: "Campfire", public: true, creator: admin) }

  fab!(:theme) do
    # An earlier spec may have cached the compiler version for a different host.
    SiteSetting.force_hostname = Capybara.server_host
    Theme.clear_cache!
    SystemThemesManager.sync_theme!("concord")
    Theme.concord_theme
  end
  let(:sidebar) { find(".sidebar-wrapper") }
  let(:modal) { PageObjects::Modals::Base.new }

  before do
    theme.set_default!
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.live_enabled = true
    SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
    SiteSetting.live_create_room_allowed_groups = Group::AUTO_GROUPS[:admins]
    chat_system_bootstrap(admin, [chat_channel])
    group.add(admin)
    sign_in(admin)
  end

  def screenshot(name)
    dir = ENV["DCCK_SCREENSHOTS"]
    page.save_screenshot(File.join(dir, "#{name}.png")) if dir # rubocop:disable Lint/Debugger
  end

  # Whether the current channel's row is inside its list's scrolled view, and
  # not under the list's sticky server name.
  def row_in_view?(list)
    page.evaluate_script(<<~JS)
      (() => {
        const row = document.querySelector("#{list} .sidebar-section-link.active").getBoundingClientRect();
        let scroller = document.querySelector("#{list} .sidebar-section-link.active").parentElement;
        while (!["auto", "scroll"].includes(getComputedStyle(scroller).overflowY)) {
          scroller = scroller.parentElement;
        }
        const view = scroller.getBoundingClientRect();
        const header = document.querySelector("#{list} .concord-server-header");
        const covered = header && getComputedStyle(header).position === "sticky" ? header.offsetHeight : 0;
        return scroller.scrollTop > 0 && row.top >= view.top + covered && row.bottom <= view.bottom;
      })()
    JS
  end

  def channel_link(name)
    sidebar.find(".sidebar-section-link[data-link-name='#{name}']")
  end

  # The create and privacy modals keep their buttons in the modal's footer.
  def submit_modal
    find(".d-modal__footer .btn-primary").click
  end

  # TODO (select-kit-replacement-cleanup): Remove the SelectKit branches after rollout.
  def pick_group(group)
    selector = ".form-kit__field[data-name='groupIds']"
    if SiteSetting.enable_new_select_controls
      chooser = PageObjects::Components::UiKit::DSelect.at("#{selector} .d-select")
      chooser.search(group.name)
      chooser.select(group.id)
      chooser.close
    else
      chooser = PageObjects::Components::SelectKit.new("#{selector} .select-kit")
      chooser.expand
      chooser.search(group.name)
      chooser.select_row_by_name(group.name)
      chooser.collapse
    end
  end
end
