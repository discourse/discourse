# frozen_string_literal: true

describe "Admin Badges Page" do
  before { SiteSetting.enable_badges = true }

  fab!(:current_user, :admin)

  let(:badges_page) { PageObjects::Pages::AdminBadges.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  before { sign_in(current_user) }

  # parity: badges.edit.system-fields-locked
  # parity: badges.pbc.site-text-links
  # parity: badges.create
  # parity: badges.edit.image
  # parity: badges.edit.icon
  # parity: badges.list.filter
  # parity: badges.delete
  it "filters, displays, updates, creates, and deletes badges" do
    badges_page.visit_page

    autobiographer = Badge.find(Badge::Autobiographer)
    editor = Badge.find(Badge::Editor)

    expect(badges_page).to have_badge_in_list(autobiographer.display_name)
    expect(badges_page).to have_badge_in_list(editor.display_name)

    badges_page.filter_badges(editor.display_name)

    expect(badges_page).to have_badge_in_list(editor.display_name)
    expect(badges_page).to have_no_badge_in_list(autobiographer.display_name)

    badges_page.filter_badges("nonexistent")

    expect(badges_page).to have_no_badges_found_message

    badges_page.visit_page(Badge::Autobiographer)

    form = badges_page.form

    expect(form.field("enabled")).to be_enabled
    expect(form.field("badge_type_id")).to be_disabled
    expect(form.field("badge_type_id")).to have_value(BadgeType::Bronze.to_s)
    expect(form.field("badge_grouping_id")).to have_value(BadgeGrouping::GettingStarted.to_s)
    expect(form.field("allow_title")).to be_enabled
    expect(form.field("allow_title")).to be_unchecked
    expect(form.field("multiple_grant")).to be_disabled
    expect(form.field("multiple_grant")).to be_unchecked
    expect(form.field("listable")).to be_disabled
    expect(form.field("listable")).to be_checked
    expect(form.field("show_posts")).to be_disabled
    expect(form.field("show_posts")).to be_unchecked
    expect(form.field("icon")).to be_enabled
    expect(form.field("icon")).to have_value("user-pen")
    expect(form.container("name")).to have_content(autobiographer.name.strip)
    expect(form.container("description")).to have_content(
      Nokogiri::HTML5.fragment(autobiographer.description).text.strip,
    )
    expect(form.container("long_description")).to have_content(
      Nokogiri::HTML5.fragment(autobiographer.long_description).text.strip,
    )
    %w[name description long_description].each do |field|
      expect(form.container(field)).to have_css(
        "a[href='/admin/customize/site_texts?q=badges.autobiographer.#{field}']",
      )
    end

    badges_page.upload_image("logo.jpg").submit_form

    expect(badges_page).to have_saved_form
    expect(autobiographer.reload.image_upload_id).to be_present
    expect(autobiographer.icon).to be_blank

    badges_page.visit_page(Badge::Autobiographer).choose_icon("truck-medical").submit_form

    expect(badges_page).to have_saved_form
    expect(autobiographer.reload.image_upload_id).to be_blank
    expect(autobiographer.icon).to eq("truck-medical")

    badges_page.new_page
    badges_page.form.field("enabled").accept
    badges_page.form.field("name").fill_in("a name")
    badges_page.form.field("badge_type_id").select(BadgeType::Bronze)
    badges_page.form.field("icon").select("truck-medical")
    badges_page.form.field("description").fill_in("a description")
    badges_page.form.field("long_description").fill_in("a long_description")
    badges_page.form.field("badge_grouping_id").select(BadgeGrouping::GettingStarted)
    badges_page.form.field("allow_title").toggle
    badges_page.form.field("multiple_grant").toggle
    badges_page.form.field("listable").toggle
    badges_page.form.field("show_posts").toggle
    badges_page.submit_form

    expect(badges_page).to have_saved_form
    expect(badges_page).to have_badge("a name")

    badges_page.new_page
    badges_page.form.field("enabled").accept
    badges_page.form.field("name").fill_in("a minimal badge")
    badges_page.form.field("badge_type_id").select(BadgeType::Bronze)
    badges_page.form.field("icon").select("truck-medical")
    badges_page.submit_form

    expect(badges_page).to have_saved_form
    badges_page.form.field("name").fill_in("another name")
    badges_page.delete_badge
    dialog.click_danger

    expect(page).to have_current_path("/admin/badges")
  end

  context "with enable_badge_sql" do
    fab!(:badge) do
      Fabricate(:badge, enabled: true, icon: "trick-medial", query: "a query", trigger: 0)
    end

    before { SiteSetting.enable_badge_sql = true }

    # parity: badges.sql
    # parity: badges.sql.trigger
    it "shows the sql section on new badges and doesn't override a trigger of 0" do
      badges_page.new_page.fill_query("a query")

      expect(badges_page.form.field("auto_revoke")).to be_unchecked
      expect(badges_page.form.field("target_posts")).to be_unchecked

      badges_page.visit_page(badge.id)

      expect(badges_page.form.field("trigger").value).to eq("0")
    end
  end

  context "when enable_new_reordering_controls is enabled" do
    fab!(:custom_grouping) { BadgeGrouping.create!(name: "Custom grouping", position: 10) }

    before { SiteSetting.enable_new_reordering_controls = true }

    # parity: badges.groupings.system-locked
    it "draws edit and remove only on the groupings that accept them" do
      badges_page.visit_page(Badge::Autobiographer).edit_groupings

      expect(page).to have_css(".badge-grouping-item", minimum: 6)

      system_row = find(".badge-grouping-item", text: "Getting Started")
      custom_row = find(".badge-grouping-item", text: "Custom grouping")

      # A system grouping can be neither renamed nor removed, so it draws neither
      # control rather than drawing them disabled.
      expect(system_row).to have_no_css(".btn .d-icon-pencil")
      expect(system_row).to have_no_css(".d-reorderable-list__remove")

      expect(custom_row).to have_css(".btn .d-icon-pencil")
      expect(custom_row).to have_css(".d-reorderable-list__remove")
    end
  end
end
