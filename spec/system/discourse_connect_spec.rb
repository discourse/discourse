# frozen_string_literal: true

describe "Discourse Connect" do
  include DiscourseConnectHelpers

  let(:sso_secret) { SecureRandom.alphanumeric(32) }
  let!(:sso_port) { setup_test_discourse_connect_server(user:, sso_secret:) }
  let(:sso_url) { "http://localhost:#{sso_port}/sso" }

  before { configure_discourse_connect }

  def expect_redirected_to_sso
    wait_for { has_css?("#current-user") }
    expect(page).to have_css("a[data-topic-id='#{private_topic.id}']")
  end

  def reset_sso_session
    Capybara.reset_sessions!
    SingleSignOnRecord.where(user_id: user.id).delete_all
  end

  context "when using vanilla DiscourseConnect" do
    fab!(:user)
    fab!(:private_group) { Fabricate(:group, users: [user]) }
    fab!(:private_category) { Fabricate(:private_category, group: private_group) }
    fab!(:private_topic) { Fabricate(:topic, category: private_category) }
    fab!(:private_post) { Fabricate(:post, topic: private_topic) }

    fab!(:topic)
    fab!(:post) { Fabricate(:post, topic:) }

    context "when login_required is false" do
      before { SiteSetting.login_required = false }

      it "shows the homepage and redirects to SSO from the login button and /login when auth_immediately is false" do
        SiteSetting.auth_immediately = false

        visit "/"
        expect(page).to have_css("a[data-topic-id='#{topic.id}']")

        find(".login-button").click
        expect_redirected_to_sso

        reset_sso_session
        visit "/login"
        expect_redirected_to_sso
      end

      it "shows the homepage, redirects to SSO, and returns to the landing URL when auth_immediately is true" do
        SiteSetting.auth_immediately = true

        visit "/"
        expect(page).to have_css("a[data-topic-id='#{topic.id}']")

        find(".login-button").click
        expect_redirected_to_sso

        reset_sso_session
        visit "/login"
        expect_redirected_to_sso

        reset_sso_session
        visit private_topic.url
        find(".login-button").click
        wait_for { has_css?("#current-user") }
        expect(page).to have_current_path(private_topic.relative_url)
      end
    end

    context "when login_required is true" do
      before { SiteSetting.login_required = true }

      it "shows the login splash and redirects to SSO from the login button and /login when auth_immediately is false" do
        SiteSetting.auth_immediately = false

        visit "/"
        expect(page).to have_css(".login-page")

        find(".login-button").click
        expect_redirected_to_sso

        reset_sso_session
        visit "/login"
        expect_redirected_to_sso
      end

      it "redirects to SSO immediately from / and /login when auth_immediately is true" do
        SiteSetting.auth_immediately = true

        visit "/"
        expect_redirected_to_sso

        reset_sso_session
        visit "/login"
        expect_redirected_to_sso
      end
    end
  end

  private

  def configure_discourse_connect
    SiteSetting.discourse_connect_url = sso_url
    SiteSetting.discourse_connect_secret = sso_secret
    SiteSetting.enable_discourse_connect = true
  end
end
