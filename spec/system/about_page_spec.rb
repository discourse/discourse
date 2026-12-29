# frozen_string_literal: true

describe "About page" do
  fab!(:image_upload)
  fab!(:admin) { Fabricate(:admin, last_seen_at: 1.hour.ago) }
  fab!(:moderator) { Fabricate(:moderator, last_seen_at: 1.hour.ago) }

  before do
    SiteSetting.title = "title for my forum"
    SiteSetting.site_description = "short description for my forum"
    SiteSetting.extended_site_description = <<~TEXT
      Somewhat lengthy description for my **forum**. [Some link](https://discourse.org). A list:
        1. One
        2. Two
      Last line.
    TEXT
    SiteSetting.extended_site_description_cooked =
      PrettyText.markdown(SiteSetting.extended_site_description)
    SiteSetting.about_banner_image = image_upload
    SiteSetting.contact_url = "http://some-contact-url.discourse.org"
  end

  let(:about_page) { PageObjects::Pages::About.new }

  it "shows the forum summary, site activities, and hides optional banner and visitors when disabled" do
    User.update_all(created_at: 1.month.ago, last_seen_at: 1.month.ago)
    UserAction.destroy_all

    old_topic = Fabricate(:topic, user: admin, created_at: 8.days.ago)
    Fabricate(:topic, user: admin, created_at: 2.days.ago)
    Fabricate(:topic, user: admin, created_at: 3.days.ago)

    Fabricate(:post, topic: old_topic, user: admin, created_at: 2.days.ago)
    Fabricate(:post, topic: old_topic, user: admin, created_at: 1.hour.ago)
    Fabricate(:post, topic: old_topic, user: admin, created_at: 3.hours.ago)
    Fabricate(:post, topic: old_topic, user: admin, created_at: 23.hours.ago)

    Fabricate(:user, created_at: 3.hours.ago, last_seen_at: 1.hour.ago)
    Fabricate(:user, created_at: 8.days.ago, last_seen_at: 1.day.ago)
    Fabricate(:user, created_at: 3.days.ago, last_seen_at: 3.days.ago)
    Fabricate(:user, created_at: 1.month.ago, last_seen_at: 6.days.ago)
    Fabricate(:user, created_at: 1.month.ago, last_seen_at: 8.days.ago)

    Fabricate(:user_action, user: admin, created_at: 1.hour.ago, action_type: UserAction::LIKE)
    Fabricate(:user_action, user: admin, created_at: 1.day.ago, action_type: UserAction::LIKE)
    Fabricate(:user_action, user: admin, created_at: 1.week.ago, action_type: UserAction::LIKE)
    Fabricate(:user_action, user: admin, created_at: 1.month.ago, action_type: UserAction::LIKE)
    Fabricate(:user_action, user: admin, created_at: 10.years.ago, action_type: UserAction::LIKE)

    Discourse.stubs(:site_creation_date).returns(1.week.ago)

    about_page.visit

    expect(about_page).to have_banner_image(image_upload)
    expect(about_page).to have_header_title(SiteSetting.title)
    expect(about_page).to have_short_description(SiteSetting.site_description)
    expect(about_page).to have_site_created_less_than_1_month_ago

    expect(about_page).to have_members_count(8, "8")
    expect(about_page).to have_admins_count(1, "1")
    expect(about_page).to have_moderators_count(1, "1")

    expect(about_page.site_activities.topics).to have_count(2, "2")
    expect(about_page.site_activities.topics).to have_7_days_period
    expect(about_page.site_activities.posts).to have_count(3, "3")
    expect(about_page.site_activities.posts).to have_1_day_period
    expect(about_page.site_activities.active_users).to have_count(4, "4")
    expect(about_page.site_activities.active_users).to have_7_days_period
    expect(about_page.site_activities.sign_ups).to have_count(2, "2")
    expect(about_page.site_activities.sign_ups).to have_7_days_period
    expect(about_page.site_activities.likes).to have_count(5, "5")
    expect(about_page.site_activities.likes).to have_all_time_period
    expect(about_page.site_activities).to have_no_activity_item("visitors")
    expect(about_page).to have_no_traffic_info_footer

    SiteSetting.about_banner_image = ""
    Discourse.stubs(:site_creation_date).returns(2.months.ago)
    about_page.visit

    expect(about_page).to have_no_banner_image
    expect(about_page).to have_site_created_in_months_ago(2)

    Discourse.stubs(:site_creation_date).returns(5.years.ago)
    about_page.visit

    expect(about_page).to have_site_created_in_years_ago(5)
  end

  it "shows visitor statistics and traffic info footer when display_eu_visitor_stats is enabled" do
    SiteSetting.display_eu_visitor_stats = true

    about_page.visit

    expect(about_page.site_activities).to have_activity_item("visitors")
    expect(about_page.site_activities.visitors).to have_text("0 visitors, about 0 from the EU")
    expect(about_page).to have_traffic_info_footer
  end

  describe "our admins and moderators sections" do
    before { User.update_all(last_seen_at: 1.month.ago) }

    fab!(:admins) { Fabricate.times(8, :admin) }
    fab!(:moderators) { Fabricate.times(9, :moderator) }

    it "orders, expands, collapses, opens user cards, and respects prioritize_username_in_ux" do
      admins[0].update!(last_seen_at: 4.minutes.ago)
      admins[1].update!(last_seen_at: 1.minute.ago)
      admins[2].update!(last_seen_at: 10.minutes.ago)
      moderators[5].update!(last_seen_at: 5.hours.ago)
      moderators[4].update!(last_seen_at: 2.hours.ago)
      moderators[1].update!(last_seen_at: 13.hours.ago)

      SiteSetting.prioritize_username_in_ux = true
      about_page.visit

      expect(about_page.admins_list).to have_expand_button
      displayed_admins = about_page.admins_list.users
      expect(displayed_admins.size).to eq(6)
      expect(displayed_admins.map { |u| u[:username] }.first(3)).to eq(
        [admins[1].username, admins[0].username, admins[2].username],
      )
      admin_records = User.where(username: displayed_admins.map { |u| u[:username] })
      expect(displayed_admins.map { |u| u[:displayed_username] }).to contain_exactly(
        *admin_records.pluck(:username),
      )
      expect(displayed_admins.map { |u| u[:displayed_name] }).to contain_exactly(
        *admin_records.pluck(:name),
      )

      expect(about_page.admins_list).to be_expandable
      about_page.admins_list.expand
      expect(about_page.admins_list).to be_collapsible
      expect(about_page.admins_list.users.size).to eq(9) # 8 fabricated for this spec group and 1 global
      about_page.admins_list.collapse
      expect(about_page.admins_list).to be_expandable
      expect(about_page.admins_list.users.size).to eq(6)

      expect(about_page.moderators_list).to have_expand_button
      displayed_mods = about_page.moderators_list.users
      expect(displayed_mods.size).to eq(6)
      expect(displayed_mods.map { |u| u[:username] }.first(3)).to eq(
        [moderators[4].username, moderators[5].username, moderators[1].username],
      )
      mod_records = User.where(username: displayed_mods.map { |u| u[:username] })
      expect(displayed_mods.map { |u| u[:displayed_username] }).to contain_exactly(
        *mod_records.pluck(:username),
      )
      expect(displayed_mods.map { |u| u[:displayed_name] }).to contain_exactly(
        *mod_records.pluck(:name),
      )

      expect(about_page.moderators_list).to be_expandable
      about_page.moderators_list.expand
      expect(about_page.moderators_list).to be_collapsible
      expect(about_page.moderators_list.users.size).to eq(10) # 9 fabricated for this spec group and 1 global
      about_page.moderators_list.collapse
      expect(about_page.moderators_list).to be_expandable
      expect(about_page.moderators_list.users.size).to eq(6)

      user_card = PageObjects::Components::UserCard.new
      first_admin = about_page.admins_list.users.first
      first_admin[:node].find("[data-user-card]", match: :first).click
      expect(user_card).to be_showing_user(first_admin[:username])
      find("body").send_keys(:escape)
      expect(about_page).to have_no_css(".user-card.user-card-#{first_admin[:username]}")
      last_mod = about_page.moderators_list.users.last
      last_mod[:node].find("[data-user-card]", match: :first).click
      expect(user_card).to be_showing_user(last_mod[:username])

      SiteSetting.prioritize_username_in_ux = false
      User.where(id: admins.first(4).map(&:id) + moderators.first(4).map(&:id)).destroy_all
      about_page.visit

      displayed_admins = about_page.admins_list.users
      expect(displayed_admins.size).to eq(5)
      expect(about_page.admins_list).to have_no_expand_button
      admin_records = User.where(username: displayed_admins.map { |u| u[:username] })
      expect(displayed_admins.map { |u| u[:displayed_username] }).to contain_exactly(
        *admin_records.pluck(:name),
      )
      expect(displayed_admins.map { |u| u[:displayed_name] }).to contain_exactly(
        *admin_records.pluck(:username),
      )

      displayed_mods = about_page.moderators_list.users
      expect(displayed_mods.size).to eq(6)
      expect(about_page.moderators_list).to have_no_expand_button
      mod_records = User.where(username: displayed_mods.map { |u| u[:username] })
      expect(displayed_mods.map { |u| u[:displayed_username] }).to contain_exactly(
        *mod_records.pluck(:name),
      )
      expect(displayed_mods.map { |u| u[:displayed_name] }).to contain_exactly(
        *mod_records.pluck(:username),
      )
    end
  end

  describe "extra groups" do
    fab!(:extra_groups) do
      groups = [
        Fabricate(:group, name: "bananas", created_at: 1.day.ago),
        Fabricate(:group, name: "apples", created_at: 3.days.ago),
        Fabricate(:group, name: "oranges", created_at: 2.days.ago),
      ]
      groups.each { |group| group.users << Fabricate(:user) }
      groups
    end

    before do
      SiteSetting.about_banner_image = ""
      sign_in(admin)
    end

    it "orders configured extra groups and hides the section when none are configured" do
      SiteSetting.about_page_extra_groups = extra_groups.map(&:id).join("|")

      SiteSetting.about_page_extra_groups_order = "alphabetically"
      about_page.visit
      expect(about_page).to have_css(".about__apples + .about__bananas + .about__oranges")

      SiteSetting.about_page_extra_groups_order = "order of creation"
      about_page.visit
      expect(about_page).to have_css(".about__bananas + .about__apples + .about__oranges")

      SiteSetting.about_page_extra_groups_order = "order of theme setting"
      about_page.visit
      expect(about_page).to have_css(".about__bananas + .about__apples + .about__oranges")

      SiteSetting.about_page_extra_groups = ""
      about_page.visit
      expect(about_page).to have_no_extra_groups
    end
  end

  describe "the edit link" do
    it "appears only for admins and links to the about config page" do
      about_page.visit
      expect(about_page).to have_no_edit_link

      sign_in(moderator)
      about_page.visit
      expect(about_page).to have_no_edit_link

      sign_in(admin)
      about_page.visit
      expect(about_page).to have_edit_link

      about_page.edit_link.click
      expect(page).to have_current_path("/admin/features/about-your-site/community")
    end
  end
end
