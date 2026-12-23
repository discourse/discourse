# frozen_string_literal: true

require "rotp"

describe "Admin API Keys Page" do
  with_select_controls(false)

  fab!(:current_user, :admin)
  fab!(:bot)

  let(:api_keys_page) { PageObjects::Pages::AdminApiKeys.new }

  before do
    Fabricate(:api_key, description: "Integration")

    sign_in(current_user)
  end

  # parity: api-keys.happy-path
  it "lets an admin list, create, edit, revoke, restore and delete API keys" do
    api_keys_page.visit_page

    expect(api_keys_page).to have_api_key_listed("Integration")

    api_keys_page.add_api_key(description: "New service")

    expect(api_keys_page).to have_generated_api_key
    expect(api_keys_page).to have_copy_button
    expect(api_keys_page).to have_warning_banner

    api_keys_page.click_continue

    expect(api_keys_page).to have_api_key_listed("New service")
    expect(api_keys_page).to have_api_key_listed("Integration")

    api_keys_page.click_edit("New service")
    api_keys_page.click_revoke
    api_keys_page.click_delete
    expect(api_keys_page).to have_no_api_key_listed("New service")

    api_keys_page.click_edit("Integration")
    api_keys_page.edit_description("Old Integration")
    api_keys_page.click_back

    expect(api_keys_page).to have_api_key_listed("Old Integration")

    api_keys_page.click_edit("Old Integration")
    api_keys_page.click_revoke
    api_keys_page.click_back

    expect(api_keys_page).to have_revoked_api_key_listed("Old Integration")

    api_keys_page.click_edit("Old Integration")
    api_keys_page.click_unrevoke
    api_keys_page.click_back

    expect(api_keys_page).to have_unrevoked_api_key_listed("Old Integration")

    api_keys_page.click_edit("Old Integration")
    api_keys_page.click_revoke
    api_keys_page.click_delete

    expect(api_keys_page).to have_current_path("/admin/api/keys")
    expect(api_keys_page).to have_no_api_key_listed("Old Integration")
    expect(page).to have_css(
      ".admin-api_keys .admin-config-area-empty-list",
      text: I18n.t("admin_js.admin.api_keys.no_api_keys"),
    )
  end

  # parity: api-keys.new.2fa-returns-to-key
  it "returns to the new key screen with the one-time key after two-factor verification" do
    factor = Fabricate(:user_second_factor_totp, user: current_user)
    description = "Verified integration"
    visit "/admin/api/keys/new"
    form = PageObjects::Components::FormKit.new(".form-kit")
    form.field("description").fill_in(description)
    form.field("scope_mode").select("granular")
    form.field("scopes.private_messages.0.enabled").check
    form.field("scopes.private_messages.0.params.username").fill_in(current_user.username)
    form.submit

    expect(page).to have_content(I18n.t("second_factor_auth.actions.create_api_key.all_users"))
    expect(ApiKey.exists?(description:)).to eq(false)
    PageObjects::Pages::SecondFactorAuth.new.verify_totp(ROTP::TOTP.new(factor.data).now)

    expect(page).to have_current_path("/admin/api/keys/new")
    expect(api_keys_page).to have_generated_api_key
    expect(api_keys_page).to have_copy_button
    expect(page).to have_css(
      ".generated-api-key__scope-badge",
      text: "private_messages:list (username: #{current_user.username})",
    )
    expect(ApiKey.where(description:).count).to eq(1)

    page.refresh
    expect(api_keys_page).to have_no_generated_api_key
  end

  # parity: api-keys.restore.2fa-returns-to-edit
  it "returns to the key's edit screen after restoring it with 2FA without showing a secret" do
    factor = Fabricate(:user_second_factor_totp, user: current_user)
    key =
      Fabricate(
        :api_key,
        user: current_user,
        revoked_at: 1.hour.ago,
        description: "Retired integration",
      )
    api_keys_page.visit_page
    api_keys_page.click_edit(key.description)
    api_keys_page.click_unrevoke

    expect(page).to have_content(
      I18n.t("second_factor_auth.actions.restore_api_key.description", key: key.truncated_key),
    )
    PageObjects::Pages::SecondFactorAuth.new.verify_totp(ROTP::TOTP.new(factor.data).now)

    expect(page).to have_current_path("/admin/api/keys/#{key.id}")
    expect(api_keys_page).to have_no_generated_api_key
    api_keys_page.click_back
    expect(api_keys_page).to have_unrevoked_api_key_listed(key.description)
  end

  # parity: api-keys.restore.2fa-returns-to-list
  it "returns to the filtered key list after restoring a key with 2FA without showing a secret" do
    factor = Fabricate(:user_second_factor_totp, user: current_user)
    key =
      Fabricate(
        :api_key,
        user: current_user,
        created_by: bot,
        revoked_at: 1.hour.ago,
        description: "Retired integration",
      )
    filters = {
      username: current_user.username,
      created_by_id: bot.id,
      created_from: 1.day.ago.utc.iso8601,
      created_through: 1.minute.from_now.utc.iso8601,
    }
    list_path = "/admin/api/keys?#{filters.to_query}"
    visit list_path
    expect(page).to have_css(
      ".admin-api_keys__filter",
      text: I18n.t("admin_js.admin.bot_roles.key_filter"),
    )
    expect(page).to have_css(
      ".admin-api_keys__filter",
      text: I18n.t("admin_js.admin.api_keys.filtered_by_username", username: current_user.username),
    )
    api_keys_page.restore_from_list(key.description)

    expect(page).to have_content(
      I18n.t("second_factor_auth.actions.restore_api_key.description", key: key.truncated_key),
    )
    PageObjects::Pages::SecondFactorAuth.new.verify_totp(ROTP::TOTP.new(factor.data).now)

    expect(page).to have_current_path(list_path)
    expect(api_keys_page).to have_no_generated_api_key
    expect(api_keys_page).to have_unrevoked_api_key_listed(key.description)

    click_link I18n.t("admin_js.admin.api_keys.show_all")
    expect(page).to have_current_path("/admin/api/keys")
    expect(page).to have_no_css(".admin-api_keys__filter")
  end

  # parity: api-keys.list.user-filter
  it "keeps the username filter when loading more keys and lets the admin clear it" do
    first_key = Fabricate(:api_key, user: bot, description: "First bot key")
    second_key = Fabricate(:api_key, user: bot, description: "Second bot key")
    other_key = Fabricate(:api_key, user: current_user, description: "Unrelated key")

    stub_const(Admin::ApiController, :INDEX_LIMIT, 1) do
      visit "/admin/api/keys?username=#{bot.username}"

      expect(page).to have_css(
        ".admin-api_keys__filter",
        text: I18n.t("admin_js.admin.api_keys.filtered_by_username", username: bot.username),
      )
      expect(api_keys_page).to have_api_key_listed(second_key.description)
      expect(api_keys_page).to have_no_api_key_listed(first_key.description)

      click_button I18n.t("admin_js.admin.api_keys.load_more")

      expect(api_keys_page).to have_api_key_listed(first_key.description)
      expect(api_keys_page).to have_no_api_key_listed(other_key.description)
      expect(page).to have_no_button(I18n.t("admin_js.admin.api_keys.load_more"))

      click_link I18n.t("admin_js.admin.api_keys.show_all")

      expect(page).to have_current_path("/admin/api/keys")
      expect(page).to have_no_css(".admin-api_keys__filter")
      expect(api_keys_page).to have_api_key_listed(other_key.description)
    end
  end

  # parity: api-keys.new.prefill-from-url
  it "prefills and creates a key for the account from the URL" do
    visit "/admin/api/keys/new?username=#{bot.username}"
    form = PageObjects::Components::FormKit.new(".form-kit")

    expect(form.field("user_mode")).to have_value("single")
    expect(form.field("user").component).to have_css(
      ".select-kit-header[data-value='#{bot.username}']",
    )

    form.field("description").fill_in("Bot integration")
    form.submit

    expect(api_keys_page).to have_generated_api_key
    expect(ApiKey.find_by!(description: "Bot integration").user).to eq(bot)

    api_keys_page.click_continue
    expect(page).to have_current_path("/admin/api/keys?username=#{bot.username}")
    expect(api_keys_page).to have_api_key_listed("Bot integration")

    click_button I18n.t("admin_js.admin.api_keys.add")

    expect(page).to have_current_path("/admin/api/keys/new?username=#{bot.username}")
    expect(form.field("user_mode")).to have_value("single")
  end

  # parity: api-keys.new.default-expiry
  it "expires new keys after six months unless the admin picks another expiry" do
    form = PageObjects::Components::FormKit.new(".form-kit")

    visit "/admin/api/keys/new"
    expect(form.field("expiry")).to have_value("six_months")
    form.field("description").fill_in("Default expiry")
    form.submit

    expect(api_keys_page).to have_generated_api_key
    expect(ApiKey.find_by!(description: "Default expiry").expires_at).to be_within(1.day).of(
      6.months.from_now,
    )

    visit "/admin/api/keys/new"
    form.field("description").fill_in("Custom expiry")
    form.field("expiry").select("custom")
    form.field("expires_at").fill_in(1.hour.ago)
    form.submit
    expect(form.field("expires_at")).to have_errors(I18n.t("admin_js.admin.api.expiry.future"))

    expires_at = 2.days.from_now.change(sec: 0)
    form.field("expires_at").fill_in(expires_at)
    form.submit
    expect(api_keys_page).to have_generated_api_key
    expect(ApiKey.find_by!(description: "Custom expiry").expires_at).to eq_time(expires_at)

    visit "/admin/api/keys/new"
    form.field("description").fill_in("No expiry")
    form.field("expiry").select("never")
    expect(form).to have_an_alert(I18n.t("admin_js.admin.api.expiry.never_warning"))
    form.submit

    expect(api_keys_page).to have_generated_api_key
    expect(ApiKey.find_by!(description: "No expiry").expires_at).to be_nil
  end

  # parity: api-keys.list.expired
  it "marks expired keys in the list" do
    key = Fabricate(:api_key, description: "Old token")
    key.update_columns(expires_at: 1.day.ago)

    api_keys_page.visit_page

    expect(api_keys_page).to have_expired_api_key_listed("Old token")
    expect(api_keys_page).to have_no_expired_api_key_listed("Integration")
  end

  # parity: api-keys.new.unknown-user
  it "requires a user when the username from the URL does not exist" do
    visit "/admin/api/keys/new?username=missing-account"
    form = PageObjects::Components::FormKit.new(".form-kit")

    expect(form.field("user_mode")).to have_value("single")
    expect(form.field("user").component).to have_no_css(
      ".select-kit-header[data-value]:not([data-value=''])",
    )

    form.field("description").fill_in("Must be single user")
    form.submit

    expect(form.field("user")).to have_errors(I18n.t("js.form_kit.errors.required"))
    expect(ApiKey.exists?(description: "Must be single user")).to eq(false)
  end

  # parity: api-keys.show.scopes
  it "displays scopes when viewing a granular API key from the list" do
    Fabricate(
      :api_key,
      description: "Granular Key",
      api_key_scopes: [Fabricate.build(:api_key_scope, resource: "topics", action: "read")],
    )

    api_keys_page.visit_page
    api_keys_page.click_edit("Granular Key")

    expect(api_keys_page).to have_scopes_displayed
    expect(api_keys_page).to have_scope(resource: "topics", action: "read")
  end

  # parity: api-keys.settings.only-api-key-settings
  it "shows only admin API key settings on the Settings tab" do
    settings_page = PageObjects::Pages::AdminSiteSettings.new

    api_keys_page.visit_page
    find(".admin-api-keys-tabs__settings").click

    expect(page).to have_current_path("/admin/api/keys/settings")
    expect(settings_page).to have_setting("revoke_api_keys_unused_days")
    expect(settings_page).to have_setting("api_key_default_allowed_ips")
    expect(settings_page).to have_n_results(2)

    visit "/admin/api/keys/settings"

    expect(page).to have_current_path("/admin/api/keys/settings")
    expect(settings_page).to have_setting("revoke_api_keys_unused_days")
    expect(settings_page).to have_setting("api_key_default_allowed_ips")
    expect(settings_page).to have_n_results(2)
  end

  # parity: api-keys.list.sort
  # parity: api-keys.sort-in-url
  it "sorts keys by Created and Last used" do
    ApiKey.delete_all

    Fabricate(
      :api_key,
      description: "Newer created, older used",
      created_at: 1.day.ago,
      last_used_at: 5.days.ago,
    )
    Fabricate(
      :api_key,
      description: "Middle created, never used",
      created_at: 2.days.ago,
      last_used_at: nil,
    )
    Fabricate(
      :api_key,
      description: "Older created, recent used",
      created_at: 3.days.ago,
      last_used_at: 1.hour.ago,
    )
    Fabricate(
      :api_key,
      description: "Revoked key",
      created_at: 1.hour.ago,
      last_used_at: 1.minute.ago,
      revoked_at: 1.minute.ago,
    )
    Fabricate(
      :api_key,
      description: "Revoked never used",
      created_at: 4.days.ago,
      last_used_at: nil,
      revoked_at: 30.seconds.ago,
    )

    api_keys_page.visit_page

    expect(page).to have_css(
      "th[aria-sort='descending'] button",
      text: I18n.t("admin_js.admin.api.created"),
    )
    expect(page).to have_css(
      ".admin-api_keys__items .d-table__body .d-table__row:first-child .key-description",
      text: "Newer created, older used",
    )
    expect(all(".admin-api_keys__items .d-table__body .key-description").map(&:text)).to eq(
      [
        "Newer created, older used",
        "Middle created, never used",
        "Older created, recent used",
        "Revoked key",
        "Revoked never used",
      ],
    )

    find(".admin-api_keys__sort-button", text: I18n.t("admin_js.admin.api.last_used")).click

    expect(page).to have_current_path("/admin/api/keys?order=last_used_at")
    expect(page).to have_css(
      "th[aria-sort='descending'] button",
      text: I18n.t("admin_js.admin.api.last_used"),
    )
    expect(page).to have_css(
      ".admin-api_keys__items .d-table__body .d-table__row:first-child .key-description",
      text: "Older created, recent used",
    )
    expect(all(".admin-api_keys__items .d-table__body .key-description").map(&:text)).to eq(
      [
        "Older created, recent used",
        "Newer created, older used",
        "Middle created, never used",
        "Revoked key",
        "Revoked never used",
      ],
    )

    find(".admin-api_keys__sort-button", text: I18n.t("admin_js.admin.api.last_used")).click

    expect(page).to have_current_path("/admin/api/keys?asc=true&order=last_used_at")
    expect(page).to have_css(
      "th[aria-sort='ascending'] button",
      text: I18n.t("admin_js.admin.api.last_used"),
    )
    expect(page).to have_css(
      ".admin-api_keys__items .d-table__body .d-table__row:first-child .key-description",
      text: "Middle created, never used",
    )
    expect(all(".admin-api_keys__items .d-table__body .key-description").map(&:text)).to eq(
      [
        "Middle created, never used",
        "Newer created, older used",
        "Older created, recent used",
        "Revoked never used",
        "Revoked key",
      ],
    )

    find(".admin-api_keys__sort-button", text: I18n.t("admin_js.admin.api.created")).click

    expect(page).to have_current_path("/admin/api/keys")
    expect(page).to have_css(
      "th[aria-sort='descending'] button",
      text: I18n.t("admin_js.admin.api.created"),
    )
    expect(page).to have_css(
      ".admin-api_keys__items .d-table__body .d-table__row:first-child .key-description",
      text: "Newer created, older used",
    )

    find(".admin-api_keys__sort-button", text: I18n.t("admin_js.admin.api.created")).click

    expect(page).to have_current_path("/admin/api/keys?asc=true&order=created_at")
    expect(page).to have_css(
      "th[aria-sort='ascending'] button",
      text: I18n.t("admin_js.admin.api.created"),
    )
    expect(page).to have_css(
      ".admin-api_keys__items .d-table__body .d-table__row:first-child .key-description",
      text: "Older created, recent used",
    )
    expect(all(".admin-api_keys__items .d-table__body .key-description").map(&:text)).to eq(
      [
        "Older created, recent used",
        "Middle created, never used",
        "Newer created, older used",
        "Revoked never used",
        "Revoked key",
      ],
    )
  end
end
