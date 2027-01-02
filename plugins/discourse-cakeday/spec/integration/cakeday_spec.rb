# frozen_string_literal: true

RSpec.describe "Anniversaries and Birthdays" do
  before do
    SiteSetting.cakeday_enabled = true
    SiteSetting.cakeday_birthday_enabled = true
  end

  describe "when not logged in" do
    it "returns the right response" do
      get "/cakeday/anniversaries.json"
      expect(response.status).to eq(403)
    end
  end

  describe "when the viewer cannot see a user's profile" do
    fab!(:tl0_viewer) { Fabricate(:user, trust_level: TrustLevel[0]) }
    fab!(:tl2_viewer) { Fabricate(:user, trust_level: TrustLevel[2]) }

    before { SiteSetting.hide_new_user_profiles = true }

    it "omits that user's birthday and anniversary" do
      freeze_time(Time.zone.local(2016, 9, 30)) do
        hidden_user = Fabricate(:user, date_of_birth: "1904-9-30", created_at: 1.year.ago)
        visible_user = Fabricate(:user, trust_level: TrustLevel[2], created_at: 1.year.ago)

        sign_in(tl0_viewer)

        get "/cakeday/birthdays.json", params: { filter: "today" }
        expect(response.parsed_body["birthdays"]).to be_empty

        get "/cakeday/anniversaries.json", params: { filter: "today" }
        expect(response.parsed_body["anniversaries"].pluck("id")).to contain_exactly(
          visible_user.id,
        )

        sign_in(tl2_viewer)

        get "/cakeday/birthdays.json", params: { filter: "today" }
        expect(response.parsed_body["birthdays"].pluck("id")).to contain_exactly(hidden_user.id)
      end
    end

    it "omits that user's birthdate and cakedate from posts" do
      author = Fabricate(:user, trust_level: TrustLevel[0], date_of_birth: "1904-9-30")
      post = Fabricate(:post, user: author)

      sign_in(tl0_viewer)

      get "/posts/#{post.id}.json"
      expect(response.parsed_body.keys).not_to include("user_birthdate", "user_cakedate")

      get "/t/#{post.topic_id}.json"
      expect(response.parsed_body["post_stream"]["posts"].first.keys).not_to include(
        "user_birthdate",
        "user_cakedate",
      )

      sign_in(tl2_viewer)

      get "/posts/#{post.id}.json"
      expect(response.parsed_body["user_birthdate"]).to eq("1904-09-30")
    end
  end

  describe "when the user opted out of a public profile" do
    fab!(:admin)

    it "keeps their dates out of the lists and posts, even for staff" do
      freeze_time(Time.zone.local(2016, 9, 30)) do
        hidden_user = Fabricate(:user, date_of_birth: "1904-9-30", created_at: 1.year.ago)
        hidden_user.user_option.update!(hide_profile: true)
        post = Fabricate(:post, user: hidden_user)

        sign_in(admin)

        get "/cakeday/birthdays.json", params: { filter: "today" }
        expect(response.parsed_body["birthdays"]).to be_empty

        get "/cakeday/anniversaries.json", params: { filter: "today" }
        expect(response.parsed_body["anniversaries"]).to be_empty

        get "/posts/#{post.id}.json"
        expect(response.parsed_body.keys).not_to include("user_birthdate", "user_cakedate")
      end
    end
  end

  describe "when logged in" do
    let(:time) { Time.zone.local(2016, 9, 30) }
    let(:current_user) { Fabricate(:user, trust_level: TrustLevel[2], created_at: time - 10.days) }

    before { sign_in(current_user) }

    it "returns 404 when viewing anniversaries and cakeday_enabled is false" do
      SiteSetting.cakeday_enabled = false

      get "/cakeday/anniversaries.json"
      expect(response.status).to eq(404)
    end

    it "returns 404 when viewing birthdays and cakeday_birthday_enabled is false" do
      SiteSetting.cakeday_birthday_enabled = false

      get "/cakeday/birthdays.json"
      expect(response.status).to eq(404)
    end

    describe "when viewing anniversaries" do
      it "returns the right payload" do
        freeze_time(time) do
          created_at = time - 1.year

          user1 = Fabricate(:user, created_at: created_at - 2.years)
          user2 = Fabricate(:user, created_at: created_at - 1.day)
          user3 = Fabricate(:user, created_at: created_at)
          user4 = Fabricate(:user, created_at: created_at + 1.day)
          user5 = Fabricate(:user, created_at: created_at + 2.days)
          user6 = Fabricate(:user, created_at: created_at + 1.year)

          hidden_user = Fabricate(:user, created_at: created_at - 1.year)
          hidden_user.user_option.update!(hide_profile: true)

          get "/cakeday/anniversaries.json", params: { month: time.month }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to eq [user2.id, user1.id, user3.id]

          get "/cakeday/anniversaries.json", params: { filter: "today" }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to eq [user1.id, user3.id]

          get "/cakeday/anniversaries.json", params: { filter: "tomorrow" }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to eq [user4.id]

          get "/cakeday/anniversaries.json", params: { filter: "upcoming" }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to eq [user5.id]
        end
      end

      it "accounts for the current user's timezone" do
        # Asia/Kolkata is +5.5 hours from UTC
        current_user.user_option.update!(timezone: "Asia/Kolkata")

        freeze_time(time) do
          created_at = time - 1.year

          user1 = Fabricate(:user, created_at: created_at + 5.hours)
          user2 = Fabricate(:user, created_at: created_at + 18.hours + 20.minutes)
          user3 = Fabricate(:user, created_at: created_at + 18.hours + 40.minutes)
          user4 = Fabricate(:user, created_at: created_at + 1.day + 2.hours)

          hidden_user = Fabricate(:user, created_at: created_at - 1.year)
          hidden_user.user_option.update!(hide_profile: true)

          get "/cakeday/anniversaries.json", params: { filter: "today" }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to contain_exactly(user1.id, user2.id)

          get "/cakeday/anniversaries.json", params: { filter: "tomorrow" }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to contain_exactly(user3.id, user4.id)
        end
      end

      it "accounts for the current user's timezone across months" do
        current_user.user_option.update!(timezone: "Asia/Kolkata")

        freeze_time(time) do
          created_at = time - 1.year

          user1 = Fabricate(:user, created_at: created_at.beginning_of_month - 1.hour)
          user2 = Fabricate(:user, created_at: created_at.end_of_month - 1.hour)

          get "/cakeday/anniversaries.json", params: { month: time.month }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to eq [user1.id]
        end
      end

      it "accounts for the current user's timezone around February 29th" do
        user1 = Fabricate(:user, created_at: Time.zone.local(2015, 2, 28, 23))
        user2 = Fabricate(:user, created_at: Time.zone.local(2015, 3, 1, 5))

        current_user.user_option.update!(timezone: "Asia/Kolkata")

        freeze_time(Time.zone.local(2017, 3, 15)) do
          get "/cakeday/anniversaries.json", params: { month: 3 }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to contain_exactly(user1.id, user2.id)
        end

        current_user.user_option.update!(timezone: "America/Los_Angeles")

        freeze_time(Time.zone.local(2017, 2, 28, 20)) do
          get "/cakeday/anniversaries.json", params: { filter: "today" }

          body = response.parsed_body
          expect(body["anniversaries"].map { |u| u["id"] }).to contain_exactly(user1.id, user2.id)
        end
      end

      it "handles Nuku'alofa timezone without SQL errors" do
        # Nuku'alofa contains an apostrophe and must be converted to Pacific/Tongatapu
        current_user.user_option.update!(timezone: "Nuku'alofa")
        get "/cakeday/anniversaries.json", params: { filter: "today" }
        expect(response.status).to eq(200)
      end

      it "falls back to UTC for unrecognized timezones" do
        current_user.user_option.update_column(:timezone, "Invalid/Timezone")
        get "/cakeday/anniversaries.json", params: { filter: "today" }
        expect(response.status).to eq(200)
      end
    end

    describe "when viewing birthdays" do
      let(:time) { Time.zone.local(2016, 9, 30) }

      it "returns the right payload" do
        freeze_time(time) do
          user1 = Fabricate(:user, date_of_birth: "1904-9-28")
          user2 = Fabricate(:user, date_of_birth: "1904-9-29")
          user3 = Fabricate(:user, date_of_birth: "1904-9-30")
          user4 = Fabricate(:user, date_of_birth: "1904-10-1")
          user5 = Fabricate(:user, date_of_birth: "1904-10-2")

          get "/cakeday/birthdays.json", params: { month: time.month }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user1.id, user2.id, user3.id]

          get "/cakeday/birthdays.json", params: { filter: "today" }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user3.id]

          get "/cakeday/birthdays.json", params: { filter: "tomorrow" }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user4.id]

          get "/cakeday/birthdays.json", params: { filter: "upcoming" }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user5.id]
        end
      end

      it "returns upcoming birthdays across the end of the year" do
        freeze_time(Time.zone.local(2016, 12, 28)) do
          user1 = Fabricate(:user, date_of_birth: "1904-1-2")
          user2 = Fabricate(:user, date_of_birth: "1904-12-31")
          Fabricate(:user, date_of_birth: "1904-1-7")

          get "/cakeday/birthdays.json", params: { filter: "upcoming" }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user2.id, user1.id]
        end
      end

      it "returns February 29th birthdays on March 1st when the year is not a leap year" do
        user1 = Fabricate(:user, date_of_birth: "1904-2-29")
        user2 = Fabricate(:user, date_of_birth: "1904-3-1")

        freeze_time(Time.zone.local(2017, 3, 1)) do
          get "/cakeday/birthdays.json", params: { filter: "today" }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user1.id, user2.id]
        end

        freeze_time(Time.zone.local(2016, 3, 1)) do
          get "/cakeday/birthdays.json", params: { filter: "today" }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user2.id]
        end
      end

      it "respects the prioritize_username_in_ux site setting" do
        freeze_time(time) do
          dob = "1904-9-30"
          user1 = Fabricate(:user, username: "alpha_zeta", name: "Zeta Alpha", date_of_birth: dob)
          user2 = Fabricate(:user, username: "zeta_alpha", name: "Alpha Zeta", date_of_birth: dob)
          user3 = Fabricate(:user, username: "beta_omega", name: "", date_of_birth: dob)

          SiteSetting.prioritize_username_in_ux = true

          get "/cakeday/birthdays.json", params: { filter: "today" }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user1.id, user3.id, user2.id]

          SiteSetting.prioritize_username_in_ux = false

          get "/cakeday/birthdays.json", params: { filter: "today" }

          body = response.parsed_body
          expect(body["birthdays"].map { |u| u["id"] }).to eq [user2.id, user3.id, user1.id]
        end
      end
    end
  end
end
