# frozen_string_literal: true

describe "Admin WebHook Events" do
  fab!(:web_hook)
  fab!(:admin)
  fab!(:web_hook_event1) { Fabricate(:web_hook_event, web_hook: web_hook, status: 200) }
  fab!(:web_hook_event2) { Fabricate(:web_hook_event, web_hook: web_hook, status: 404) }

  let(:admin_web_hooks_page) { PageObjects::Pages::AdminWebHookEvents.new }

  before { sign_in(admin) }

  it "shows all events by default and switches between delivered and failed events" do
    admin_web_hooks_page.visit(web_hook.id)

    expect(admin_web_hooks_page).to have_web_hook_event(web_hook_event1.id)
    expect(admin_web_hooks_page).to have_web_hook_event(web_hook_event2.id)

    admin_web_hooks_page.click_filter_all
    admin_web_hooks_page.click_filter_delivered

    expect(admin_web_hooks_page).to have_web_hook_event(web_hook_event1.id)
    expect(admin_web_hooks_page).to have_no_web_hook_event(web_hook_event2.id)

    admin_web_hooks_page.open_filter(
      I18n.t("admin_js.admin.web_hooks.events.filter_status.successful"),
    )
    admin_web_hooks_page.click_filter_failed

    expect(admin_web_hooks_page).to have_web_hook_event(web_hook_event2.id)
    expect(admin_web_hooks_page).to have_no_web_hook_event(web_hook_event1.id)
  end
end
