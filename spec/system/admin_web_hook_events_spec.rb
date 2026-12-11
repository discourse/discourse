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

    admin_web_hooks_page.open_filter("Delivered")
    admin_web_hooks_page.click_filter_failed

    expect(admin_web_hooks_page).to have_web_hook_event(web_hook_event2.id)
    expect(admin_web_hooks_page).to have_no_web_hook_event(web_hook_event1.id)
  end

  it "reports an active reservation after a bulk redelivery request" do
    RedeliveringWebhookEvent.reserve(web_hook_event2, processing: true)
    admin_web_hooks_page.visit(web_hook.id)
    admin_web_hooks_page.click_redeliver_failed

    dialog = PageObjects::Components::Dialog.new
    dialog.click_yes
    expect(dialog).to have_content("One event is already queued or being redelivered.")
  end

  it "clears a failed deferred redelivery and ignores events outside the current filter" do
    [web_hook_event1, web_hook_event2].each do |event|
      WebHookEvent.transaction do
        WebHookAdministration.redeliver(
          guardian: admin.guardian,
          webhook_id: web_hook.id,
          event_id: event.id,
          fingerprint: web_hook.destination_fingerprint,
          expected_event_status: event.status,
          confirmations: {
            "confirm_redelivery" => true,
          },
        )
      end
    end
    web_hook.update!(secret: "new webhook signing secret")
    admin_web_hooks_page.visit(web_hook.id)
    admin_web_hooks_page.click_filter_all
    admin_web_hooks_page.click_filter_failed

    expect(admin_web_hooks_page).to have_no_web_hook_event(web_hook_event1.id)
    expect(admin_web_hooks_page).to have_redelivering_status

    Jobs::RedeliverWebHookEvents.new.execute({})

    expect(admin_web_hooks_page).to have_delivery_status(web_hook_event2.status)
    expect(admin_web_hooks_page).to have_no_web_hook_event(web_hook_event1.id)
  end
end
