# frozen_string_literal: true

RSpec.describe "CSV Exports" do
  fab!(:admin)
  let(:csv_export_pm_page) { PageObjects::Pages::CSVExportPM.new }
  let(:time_format) { "%Y-%m-%d %H:%M:%S UTC" }

  before do
    Jobs.run_immediately!
    admin.update!(last_seen_at: 1.day.ago)
    sign_in(admin)
  end

  fab!(:group1, :group)
  fab!(:group2, :group)
  fab!(:user) do
    Fabricate(
      :user,
      title: "dr",
      last_seen_at: Time.current,
      last_posted_at: Time.current,
      last_emailed_at: Time.current,
      approved: true,
      suspended_at: Time.current,
      suspended_till: Time.current,
      silenced_till: Time.current,
      admin: true,
      moderator: true,
      staged: true,
      group_ids: [group1.id, group2.id],
    )
  end
  fab!(:user_history) do
    Fabricate(
      :user_history,
      acting_user: admin,
      action: UserHistory.actions[:change_site_setting],
      subject: "default_trust_level",
      details: "details",
      context: "context",
    )
  end
  fab!(:screened_email_1, :screened_email)
  fab!(:screened_email_2, :screened_email)
  fab!(:screened_ip_1, :screened_ip_address)
  fab!(:screened_ip_2, :screened_ip_address)
  fab!(:screened_url) { Fabricate(:screened_url, last_match_at: Time.current) }

  def export_and_extract(admin_path, pm_title)
    csv_export_pm_page.clear_downloads
    visit admin_path
    click_button "Export"

    visit "/u/#{admin.username}/messages"
    click_link pm_title
    expect(csv_export_pm_page).to have_download_link
    csv_export_pm_page.download_and_extract
  end

  def assert_exported_email_row(exported_email, email)
    expect(exported_email).to eq(
      [
        email.email,
        ScreenedEmail.actions[email.action_type].to_s,
        email.match_count.to_s,
        email.last_match_at.strftime(time_format),
        email.created_at.strftime(time_format),
        email.ip_address.to_s,
      ],
    )
  end

  def assert_exported_ip_row(exported_ip, ip)
    expect(exported_ip).to eq(
      [
        ip.ip_address.to_s,
        ScreenedIpAddress.actions[ip.action_type].to_s,
        ip.match_count.to_s,
        ip.last_match_at.strftime(time_format),
        ip.created_at.strftime(time_format),
      ],
    )
  end

  it "exports staff action logs, user list, reports, and screened logs" do
    freeze_time # otherwise the test can fail when ran in midnight
    Fabricate(:bookmark)

    user.user_emails.create!(email: "second_email@discourse.org")
    user.user_emails.create!(email: "third_email@discourse.org")
    user.user_stat.update!(
      topics_entered: 111,
      posts_read_count: 112,
      time_read: 113,
      topic_count: 114,
      post_count: 115,
      likes_given: 116,
      likes_received: 117,
    )
    user.user_profile.update!(location: "Tbilisi", website: "https://www.discourse.org", views: 5)

    staff_actions_data =
      export_and_extract("admin/logs/staff_action_logs", "[Staff Action] Data export complete")
    expect(staff_actions_data.first).to eq(%w[staff_user action subject created_at details context])
    expect(staff_actions_data.last).to eq(
      [
        user_history.acting_user.username,
        "change_site_setting",
        user_history.subject,
        user_history.created_at.strftime(time_format),
        user_history.details,
        user_history.context,
      ],
    )

    user_list_data =
      export_and_extract("admin/users/list/active", "[User List] Data export complete")
    expect(user_list_data.first).to eq(
      %w[
        id
        name
        username
        email
        title
        created_at
        last_seen_at
        last_posted_at
        last_emailed_at
        trust_level
        approved
        suspended_at
        suspended_till
        silenced_till
        active
        admin
        moderator
        ip_address
        staged
        secondary_emails
        topics_entered
        posts_read_count
        time_read
        topic_count
        post_count
        likes_given
        likes_received
        location
        website
        views
        group_names
      ],
    )
    expect(user_list_data.find { |row| row[0] == user.id.to_s }).to eq(
      [
        user.id.to_s,
        user.name,
        user.username,
        user.email,
        user.title,
        user.created_at.strftime(time_format),
        user.last_seen_at.strftime(time_format),
        user.last_posted_at.strftime(time_format),
        user.last_emailed_at.strftime(time_format),
        user.trust_level.to_s,
        user.approved.to_s,
        user.suspended_at.strftime(time_format),
        user.suspended_till.strftime(time_format),
        user.silenced_till.strftime(time_format),
        user.active.to_s,
        user.admin.to_s,
        user.moderator.to_s,
        user.ip_address.to_s,
        user.staged.to_s,
        "second_email@discourse.org;third_email@discourse.org",
        user.user_stat.topics_entered.to_s,
        user.user_stat.posts_read_count.to_s,
        user.user_stat.time_read.to_s,
        user.user_stat.topic_count.to_s,
        user.user_stat.post_count.to_s,
        user.user_stat.likes_given.to_s,
        user.user_stat.likes_received.to_s,
        user.user_profile.location,
        user.user_profile.website,
        user.user_profile.views.to_s,
        "#{group1.name};#{group2.name}",
      ],
    )

    bookmarks_data =
      export_and_extract(
        "/admin/features/reports/reports/bookmarks",
        "[Bookmarks] Data export complete",
      )
    expect(bookmarks_data.length).to be(2)
    expect(bookmarks_data.first).to eq(%w[Day Count])
    expect(bookmarks_data.second).to eq([Time.current.strftime("%Y-%m-%d"), "1"])

    screened_emails_data =
      export_and_extract("admin/logs/screened_emails", "[Screened Email] Data export complete")
    expect(screened_emails_data.length).to be(3)
    expect(screened_emails_data.first).to eq(
      %w[email action match_count last_match_at created_at ip_address],
    )
    assert_exported_email_row(screened_emails_data.second, screened_email_2)
    assert_exported_email_row(screened_emails_data.third, screened_email_1)

    screened_ips_data =
      export_and_extract("admin/logs/screened_ip_addresses", "[Screened Ip] Data export complete")
    expect(screened_ips_data.first).to eq(
      %w[ip_address action match_count last_match_at created_at],
    )
    assert_exported_ip_row(screened_ips_data.second, screened_ip_2)
    assert_exported_ip_row(screened_ips_data.third, screened_ip_1)

    screened_urls_data =
      export_and_extract("admin/logs/screened_urls", "[Screened Url] Data export complete")
    expect(screened_urls_data.length).to be(2)
    expect(screened_urls_data.first).to eq(%w[domain action match_count last_match_at created_at])
    expect(screened_urls_data.second).to eq(
      [
        screened_url.domain,
        "do nothing",
        screened_url.match_count.to_s,
        screened_url.last_match_at.strftime(time_format),
        screened_url.created_at.strftime(time_format),
      ],
    )
  ensure
    csv_export_pm_page.clear_downloads
  end
end
