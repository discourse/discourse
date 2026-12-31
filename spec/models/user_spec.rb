# frozen_string_literal: true

RSpec.describe User do
  subject(:user) { Fabricate(:user, last_seen_at: 1.day.ago) }

  describe "#available_notification_types" do
    fab!(:user)

    it "returns distinct types for this user's read and unread notifications" do
      expect(user.available_notification_types).to eq([])
      like =
        Fabricate(
          :notification,
          user: user,
          notification_type: Notification.types[:liked],
          read: true,
        )
      Fabricate(:notification, user: user, notification_type: Notification.types[:mentioned])
      Fabricate(:notification, user: user, notification_type: Notification.types[:mentioned])
      Fabricate(:notification, notification_type: Notification.types[:replied])

      expect(user.reload.available_notification_types).to contain_exactly(
        Notification.types[:liked],
        Notification.types[:mentioned],
      )

      like.destroy!
      expect(user.reload.available_notification_types).to eq([Notification.types[:mentioned]])
    end

    it "excludes notifications for deleted topics" do
      notification = Fabricate(:notification, user: user)
      notification.topic.update!(deleted_at: Time.current)

      expect(user.available_notification_types).to eq([])
    end

    it "publishes current availability after creating and deleting notifications" do
      user.update!(last_seen_at: 1.minute.ago)
      notification = nil
      messages =
        MessageBus.track_publish("/notification/#{user.id}") do
          notification =
            Fabricate(:notification, user: user, notification_type: Notification.types[:liked])
        end
      expect(messages.last.data[:available_notification_types]).to eq([Notification.types[:liked]])

      messages = MessageBus.track_publish("/notification/#{user.id}") { notification.destroy! }
      expect(messages.last.data[:available_notification_types]).to eq([])
    end
  end

  it_behaves_like "it has custom fields"

  describe "#reload" do
    it "accepts options like ActiveRecord's reload" do
      expect { user.reload(lock: true) }.not_to raise_error
    end
  end

  def user_error_message(*keys)
    I18n.t(:"activerecord.errors.models.user.attributes.#{keys.join(".")}")
  end

  it do
    expect(described_class.allocate).to have_many(:pending_posts).class_name(
      "ReviewableQueuedPost",
    ).with_foreign_key(:target_created_by_id)
  end

  describe ".in_any_groups?" do
    fab!(:group)

    it "returns true if any of the group IDs are the 'everyone' auto group with legacy group permissions" do
      SiteSetting.granular_anonymous_and_logged_in_groups_permissions = false

      expect(user.in_any_groups?([group.id, Group::AUTO_GROUPS[:everyone]])).to eq(true)
    end

    it "recognizes membership in the logged_in_users automatic group" do
      expect(user.in_any_groups?([Group::AUTO_GROUPS[:logged_in_users]])).to eq(true)
    end

    it "excludes regular users from the anonymous_users automatic group" do
      GroupUser.where(user_id: Discourse::SYSTEM_USER_ID).delete_all
      Discourse.system_user.reload
      expect(user.in_any_groups?([Group::AUTO_GROUPS[:anonymous_users]])).to eq(false)
      expect(Discourse.system_user.in_any_groups?([Group::AUTO_GROUPS[:anonymous_users]])).to eq(
        false,
      )
    end

    it "returns true for the 'anonymous_users' auto group for anonymous users" do
      expect(
        Guardian
          .new
          .instance_variable_get(:@user)
          .in_any_groups?([Group::AUTO_GROUPS[:anonymous_users]]),
      ).to eq(true)
    end

    it "returns true if the user is in the group" do
      expect(user.in_any_groups?([group.id])).to eq(false)
      expect(user.in_any_groups?(Set[group.id])).to eq(false)
      group.add(user)
      user.reload
      expect(user.in_any_groups?([group.id])).to eq(true)
      expect(user.in_any_groups?(Set[group.id])).to eq(true)
    end

    it "always returns true for system user for automated groups" do
      GroupUser.where(user_id: Discourse::SYSTEM_USER_ID).delete_all
      Discourse.system_user.reload
      expect(Discourse.system_user.in_any_groups?([group.id])).to eq(false)
      expect(Discourse.system_user.in_any_groups?([Group::AUTO_GROUPS[:trust_level_4]])).to eq(true)
      expect(Discourse.system_user.in_any_groups?([Group::AUTO_GROUPS[:admins]])).to eq(true)
    end

    it "accepts logged_in_users as the sole requested group" do
      expect(user.in_any_groups?([Group::AUTO_GROUPS[:logged_in_users]])).to eq(true)
    end

    it "excludes the system user from the anonymous_users automatic group" do
      GroupUser.where(user_id: Discourse::SYSTEM_USER_ID).delete_all
      Discourse.system_user.reload
      expect(user.in_any_groups?([Group::AUTO_GROUPS[:anonymous_users]])).to eq(false)
      expect(Discourse.system_user.in_any_groups?([Group::AUTO_GROUPS[:anonymous_users]])).to eq(
        false,
      )
    end

    context "with granular_anonymous_and_logged_in_groups_permissions enabled" do
      before { SiteSetting.granular_anonymous_and_logged_in_groups_permissions = true }

      it "stops returning true for the 'everyone' auto group" do
        expect(user.in_any_groups?([Group::AUTO_GROUPS[:everyone]])).to eq(false)
      end

      it "still returns true for the 'logged_in_users' auto group" do
        expect(user.in_any_groups?([Group::AUTO_GROUPS[:logged_in_users]])).to eq(true)
      end

      it "still returns true when the user is explicitly in a custom group" do
        group.add(user)
        user.reload
        expect(user.in_any_groups?([group.id])).to eq(true)
      end

      it "still returns true for system user against staff/TL auto groups" do
        GroupUser.where(user_id: Discourse::SYSTEM_USER_ID).delete_all
        Discourse.system_user.reload
        expect(Discourse.system_user.in_any_groups?([Group::AUTO_GROUPS[:admins]])).to eq(true)
        expect(Discourse.system_user.in_any_groups?([Group::AUTO_GROUPS[:trust_level_4]])).to eq(
          true,
        )
      end
    end
  end

  describe "Associations" do
    it "deletes sidebar_section_links when the user is destroyed" do
      Fabricate(:category_sidebar_section_link, user: user)
      Fabricate(:tag_sidebar_section_link, user: user)

      expect { user.destroy! }.to change { SidebarSectionLink.where(user: user).count }.from(2).to(
        0,
      )
    end
  end

  describe "Callbacks" do
    describe "default sidebar section links" do
      fab!(:category)

      fab!(:secured_category) do
        category = Fabricate(:category)
        category.permissions = { "staff" => :full }
        category.save!
        category
      end

      fab!(:tag)
      fab!(:hidden_tag, :tag)
      fab!(:staff_tag_group) do
        Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])
      end

      before do
        SiteSetting.navigation_menu = "sidebar"
        SiteSetting.tagging_enabled = true
        SiteSetting.default_navigation_menu_categories = "#{category.id}|#{secured_category.id}"
        SiteSetting.default_navigation_menu_tags = "#{tag.name}|#{hidden_tag.name}"
      end

      it "creates sidebar section link records for categories and tags that have been configured as defaults" do
        user = Fabricate(:user)

        expect(
          SidebarSectionLink.where(linkable_type: "Category", user_id: user.id).pluck(:linkable_id),
        ).to contain_exactly(category.id, secured_category.id)

        expect(
          SidebarSectionLink.where(linkable_type: "Tag", user_id: user.id).pluck(:linkable_id),
        ).to contain_exactly(tag.id, hidden_tag.id)
      end

      it "does not create sidebar section links for staged users" do
        user = Fabricate(:user, staged: true)

        expect(SidebarSectionLink.exists?(user: user)).to eq(false)
      end

      it "creates sidebar section links when the user is unstaged" do
        user = Fabricate(:user, staged: true)
        user.unstage!

        expect(SidebarSectionLink.exists?(user: user)).to eq(true)
      end

      it "does not create sidebar section links for non-human users" do
        id = -Time.now.to_i
        user = Fabricate(:user, id: id)

        expect(SidebarSectionLink.exists?(user: user)).to eq(false)
      end

      it "does not create tag sidebar section links when tagging is disabled" do
        SiteSetting.tagging_enabled = false

        user = Fabricate(:user)

        expect(SidebarSectionLink.exists?(linkable_type: "Category", user_id: user.id)).to eq(true)
        expect(SidebarSectionLink.exists?(linkable_type: "Tag", user_id: user.id)).to eq(false)
      end

      describe "the :default_navigation_categories modifier" do
        fab!(:alternate_category, :category)

        let!(:plugin) { Plugin::Instance.new }
        let!(:modifier) { :default_navigation_categories }

        it "lets plugins override the category ids used to seed the sidebar" do
          block =
            Proc.new do |_default_categories, opts|
              expect(opts[:user]).to be_a(User)
              [alternate_category.id.to_s]
            end

          DiscoursePluginRegistry.register_modifier(plugin, modifier, &block)

          user = Fabricate(:user)

          expect(
            SidebarSectionLink.where(linkable_type: "Category", user_id: user.id).pluck(
              :linkable_id,
            ),
          ).to contain_exactly(alternate_category.id)
        ensure
          DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &block)
        end

        it "passes the user to the modifier so plugins can branch on user attributes" do
          received_users = []
          block =
            Proc.new do |default_categories, opts|
              received_users << opts[:user]
              default_categories
            end

          DiscoursePluginRegistry.register_modifier(plugin, modifier, &block)

          user = Fabricate(:user)

          expect(received_users).to contain_exactly(user)
        ensure
          DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &block)
        end
      end
    end

    describe "#change_display_name" do
      it "enqueues a job to retroactively update display name in quotes, etc." do
        expect_enqueued_with(
          job: :change_display_name,
          args: {
            user_id: user.id,
            old_name: "Bruce Wayne",
            new_name: "Batman",
          },
        ) { user.update(name: "Batman") }
      end
    end

    describe "#display_name" do
      it "uses the name when names are enabled and names are prioritized" do
        SiteSetting.enable_names = true
        SiteSetting.prioritize_username_in_ux = false

        expect(user.display_name).to eq(user.name)
      end

      it "uses the username when names are disabled" do
        SiteSetting.enable_names = false
        SiteSetting.prioritize_username_in_ux = false

        expect(user.display_name).to eq(user.username)
      end
    end
  end

  describe "Validations" do
    it "rejects matches against the stored password without upgrading a legacy hash" do
      password = "myawesomepassword"
      algorithm = "$pbkdf2-sha256$i=5,l=32$"
      salt = user.user_password.password_salt
      hash = PasswordHasher.hash_password(password:, salt:, algorithm:)
      user.user_password.update_columns(
        password_hash: hash,
        password_algorithm: algorithm,
        password_expired_at: 1.day.ago,
      )
      expect(user.password_expired?(password)).to be(true)
      expect(user.password_expired?("different password")).to be(false)

      user.assign_attributes(username: password.capitalize, name: password.capitalize, password:)

      expect(user).not_to be_valid
      expect(user.errors.of_kind?(:username, :same_as_password)).to be(true)
      expect(user.errors.of_kind?(:name, :same_as_password)).to be(true)
      expect(user.user_password.errors.of_kind?(:password, :same_as_current)).to be(true)
      expect(user.user_password.reload).to have_attributes(
        password_algorithm: algorithm,
        password_salt: salt,
        password_hash: hash,
      )
    end

    describe "#username" do
      it { is_expected.to validate_presence_of :username }

      describe "when username already exists" do
        it "rejects a username already used by another user" do
          new_user = Fabricate.build(:user, username: user.username.upcase)

          expect(new_user).to_not be_valid

          expect(new_user.errors.full_messages.first).to include(I18n.t(:"user.username.unique"))
        end
      end

      describe "when group with a same name already exists" do
        fab!(:group)

        it "rejects a username already used by a group" do
          new_user = Fabricate.build(:user, username: group.name.upcase)

          expect(new_user).to_not be_valid

          expect(new_user.errors.full_messages.first).to include(I18n.t(:"user.username.unique"))
        end
      end

      it "is not valid if username changes to be same as password" do
        user.username = "myawesomepassword"
        expect(user).to_not be_valid
        expect(user.errors.full_messages.first).to include(
          user_error_message(:username, :same_as_password),
        )
      end

      it "is not valid if username lowercase changes to be same as password" do
        user.username = "MyAwesomePassword"
        expect(user).to_not be_valid
        expect(user.errors.full_messages.first).to include(
          user_error_message(:username, :same_as_password),
        )
      end

      describe "when a username is an integer" do
        it "is converted to a string on normalization" do
          expect(User.normalize_username(123)).to eq("123") # This is possible via the API
        end
      end
    end

    describe "name" do
      it "is not valid if it changes to be the same as the password" do
        user.name = "myawesomepassword"
        expect(user).to_not be_valid
        expect(user.errors.full_messages.first).to include(
          user_error_message(:name, :same_as_password),
        )
      end

      it "is not valid if name lowercase changes to be the same as the password" do
        user.name = "MyAwesomePassword"
        expect(user).to_not be_valid
        expect(user.errors.full_messages.first).to include(
          user_error_message(:name, :same_as_password),
        )
      end

      it "doesn't raise an error if the name is longer than the max password length" do
        user.name = "x" * (User.max_password_length + 1)
        expect(user).to be_valid
      end
    end

    describe "emails" do
      it { is_expected.to validate_presence_of :primary_email }

      let(:user) { Fabricate.build(:user) }

      describe "when record has a valid email" do
        it "accepts a valid email address" do
          user.email = "test@gmail.com"

          expect(user).to be_valid
        end
      end

      describe "when record has an invalid email" do
        it "rejects a malformed email address" do
          user.email = "test@gmailcom"

          expect(user).to_not be_valid
          expect(user.errors.messages.keys).to contain_exactly(:primary_email)
        end
      end

      describe "when record has an email that as already been taken" do
        it "rejects an email already used by another user" do
          user2 = Fabricate(:user)
          user.email = user2.email.upcase

          expect(user).to_not be_valid

          expect(user.errors.messages[:primary_email]).to include(
            I18n.t("activerecord.errors.messages.taken"),
          )
        end
      end

      describe "when user is staged" do
        it "requires a primary email for staged users" do
          user.staged = true
          user.email = nil

          expect(user).to_not be_valid
          expect(user.errors.messages).to include(:primary_email)
        end
      end

      describe "when primary_email is being reassigned to another user" do
        it "rejects assigning another user's primary email record" do
          user2 = Fabricate.build(:user, email: nil)
          user.save!
          user2.primary_email = user.primary_email

          expect(user2).to_not be_valid
          expect(user2.errors.messages).to include(:primary_email)
          expect(user2.primary_email.errors.messages).to include(:user_id)
        end
      end
    end

    describe "#user_fields" do
      fab!(:user_field) { Fabricate(:user_field, show_on_profile: true) }
      let(:user_field_value) { user.reload.user_fields[user_field.id.to_s] }

      fab!(:watched_word) { Fabricate(:watched_word, word: "bad") }

      before { user.set_user_field(user_field.id, value) }

      context "when user fields contain watched words" do
        context "when watched words are of type 'Block'" do
          let(:value) { "bad user field value" }

          context "when user field is public" do
            it "is not valid" do
              user.valid?
              expect(user.errors[:base].size).to eq(1)
              expect(user.errors.messages[:base]).to include(/you can't post the word/)
            end
          end

          context "when user field is private" do
            before { user_field.update(show_on_profile: false) }

            it { is_expected.to be_valid }
          end

          context "when SiteSetting.disable_watched_word_checking_in_user_fields is true" do
            before { SiteSetting.disable_watched_word_checking_in_user_fields = true }

            it { is_expected.to be_valid }
          end
        end

        context "when watched words are of type 'Censor'" do
          let!(:censored_word) do
            Fabricate(:watched_word, word: "censored", action: WatchedWord.actions[:censor])
          end
          let(:value) { "censored word" }

          context "when user field is public" do
            it "censors the words upon saving" do
              user.save!
              expect(user_field_value).to eq "■■■■■■■■ word"
            end

            context "when SiteSetting.disable_watched_word_checking_in_user_fields is true" do
              before { SiteSetting.disable_watched_word_checking_in_user_fields = true }

              it "does not censor the words upon saving" do
                user.save!
                expect(user_field_value).to eq "censored word"
              end
            end
          end

          context "when user field is private" do
            before { user_field.update(show_on_profile: false) }

            it "does not censor anything" do
              user.save!
              expect(user_field_value).to eq "censored word"
            end
          end
        end

        context "when watched words are of type 'Replace'" do
          let(:value) { "word to replace" }
          let!(:replace_word) do
            Fabricate(
              :watched_word,
              word: "to replace",
              replacement: "replaced",
              action: WatchedWord.actions[:replace],
            )
          end

          context "when user field is public" do
            it "replaces the words upon saving" do
              user.save!
              expect(user_field_value).to eq "word replaced"
            end

            context "when SiteSetting.disable_watched_word_checking_in_user_fields is true" do
              before { SiteSetting.disable_watched_word_checking_in_user_fields = true }

              it "does not replace anything" do
                user.save!
                expect(user_field_value).to eq "word to replace"
              end
            end
          end

          context "when user field is private" do
            before { user_field.update(show_on_profile: false) }

            it "does not replace anything" do
              user.save!
              expect(user_field_value).to eq "word to replace"
            end
          end
        end

        context "when watched words are of type 'link'" do
          let(:value) { "don't replace me" }
          let!(:replace_word) do
            Fabricate(
              :watched_word,
              word: "replace",
              replacement: "touch",
              action: WatchedWord.actions[:link],
            )
          end

          it "does not replace anything" do
            user.save!
            expect(user_field_value).to eq value
          end
        end
      end

      context "when user fields do not contain watched words" do
        let(:value) { "good user field value" }

        it { is_expected.to be_valid }
      end

      context "when user fields contain URL" do
        let(:value) { "https://discourse.org" }

        it "is not cooked" do
          user.save!
          expect(user_field_value).to eq "https://discourse.org"
        end
      end

      context "with a multiselect user field" do
        fab!(:user_field) do
          Fabricate(:user_field, field_type: "multiselect", show_on_profile: true) do
            user_field_options do
              [
                Fabricate(:user_field_option, value: "Axe"),
                Fabricate(:user_field_option, value: "Sword"),
              ]
            end
          end
        end

        let(:user_field_value) { user.reload.user_fields[user_field.id.to_s] }

        context "with a blocked word" do
          let(:value) { %w[Axe bad Sword] }

          it "does not block the word since it is not user generated-content" do
            user.save!
            expect(user_field_value).to eq %w[Axe bad Sword]
          end
        end

        context "with a censored word" do
          let(:value) { %w[Axe bad Sword] }

          before { watched_word.action = WatchedWord.actions[:censor] }

          it "does not censor the word since it is not user generated-content" do
            user.save!
            expect(user_field_value).to eq %w[Axe bad Sword]
          end
        end
      end

      context "with a confirm user field" do
        fab!(:user_field) { Fabricate(:user_field, field_type: "confirm", show_on_profile: true) }

        let(:user_field_value) { user.reload.user_fields[user_field.id.to_s] }

        context "with a blocked word" do
          let(:value) { true }

          it "does not block the word since it is not user generated-content" do
            user.save!
            expect(user_field_value).to eq true
          end
        end

        context "with a censored word" do
          let(:value) { true }

          before { watched_word.action = WatchedWord.actions[:censor] }

          it "does not censor the word since it is not user generated-content" do
            user.save!
            expect(user_field_value).to eq true
          end
        end
      end

      context "when resetting user fields" do
        let!(:censored_word) do
          Fabricate(:watched_word, word: "censored", action: WatchedWord.actions[:censor])
        end
        let(:value) { nil }

        it "saves a nil user field value" do
          user.save!
          expect(user_field_value).to eq nil
        end
      end
    end
  end

  describe "#user_fields" do
    fab!(:number_field) { Fabricate(:user_field, field_type: "number") }

    it "returns numbers for number fields" do
      values =
        %w[42 -2.5 1e3 abc].map do |stored_value|
          user.set_user_field(number_field.id, stored_value)
          user.save_custom_fields
          user.reload.user_fields[number_field.id.to_s]
        end

      expect(values).to eql([42, -2.5, 1000, nil])
    end
  end

  describe "#count_by_signup_date" do
    before(:each) do
      freeze_time_safe
      Fabricate(:user)
      Fabricate(:user, created_at: 1.day.ago)
      Fabricate(:user, created_at: 1.day.ago)
      Fabricate(:user, created_at: 2.days.ago)
      Fabricate(:user, created_at: 4.days.ago)
    end

    let(:signups_by_day) do
      { 1.day.ago.to_date => 2, 2.days.ago.to_date => 1, Time.now.utc.to_date => 1 }
    end

    it "collect closed interval signups" do
      expect(User.count_by_signup_date(2.days.ago, Time.now)).to include(signups_by_day)
      expect(User.count_by_signup_date(2.days.ago, Time.now)).not_to include(
        4.days.ago.to_date => 1,
      )
    end
  end

  describe ".enqueue_welcome_message" do
    fab!(:user)

    it "enqueues the system message" do
      SiteSetting.send_welcome_message = true

      expect_enqueued_with(
        job: :send_system_message,
        args: {
          user_id: user.id,
          message_type: "welcome_user",
        },
      ) { user.enqueue_welcome_message("welcome_user") }
    end

    it "doesn't enqueue the system message when the site settings disable it" do
      SiteSetting.send_welcome_message = false

      expect_not_enqueued_with(
        job: :send_system_message,
        args: {
          user_id: user.id,
          message_type: "welcome_user",
        },
      ) { user.enqueue_welcome_message("welcome_user") }
    end
  end

  describe "enqueue_staff_welcome_message" do
    fab!(:first_admin, :admin)
    fab!(:user)

    it "enqueues message for admin" do
      expect { user.grant_admin! }.to change { Jobs::SendSystemMessage.jobs.count }.by 1
    end

    it "enqueues message for moderator" do
      expect { user.grant_moderation! }.to change { Jobs::SendSystemMessage.jobs.count }.by 1
    end

    it "skips the message if already an admin" do
      user.update(admin: true)
      expect { user.grant_admin! }.not_to change { Jobs::SendSystemMessage.jobs.count }
    end
  end

  describe ".set_default_tags_preferences" do
    let(:tag) { Fabricate(:tag) }

    it "sets default tag preferences for new users" do
      SiteSetting.default_tags_watching = tag.name
      user = Fabricate(:user)
      expect(
        TagUser.exists?(
          tag_id: tag.id,
          user_id: user.id,
          notification_level: TagUser.notification_levels[:watching],
        ),
      ).to be_truthy
    end
  end

  describe "reviewable" do
    let(:user) { Fabricate(:user, active: false) }

    fab!(:admin)

    before { Jobs.run_immediately! }

    it "creates a reviewable for the user if must_approve_users is true and activate is called" do
      SiteSetting.must_approve_users = true
      user

      # Inactive users don't have reviewables
      reviewable = ReviewableUser.find_by(target: user)
      expect(reviewable).to be_blank

      user.activate
      reviewable = ReviewableUser.find_by(target: user)
      expect(reviewable).to be_present
      expect(reviewable.score > 0).to eq(true)
      expect(reviewable.reviewable_scores).to be_present
    end

    it "creates a reviewable for the user if must_approve_users is true and their token is confirmed" do
      SiteSetting.must_approve_users = true
      user

      # Inactive users don't have reviewables
      reviewable = ReviewableUser.find_by(target: user)
      expect(reviewable).to be_blank

      EmailToken.confirm(Fabricate(:email_token, user: user).token)
      expect(user.reload.active).to eq(true)
      reviewable = ReviewableUser.find_by(target: user)
      expect(reviewable).to be_present
    end

    it "doesn't create a reviewable if must_approve_users is false" do
      user
      expect(ReviewableUser.find_by(target: user)).to be_blank
    end

    it "rejects the reviewable when the user is deactivated" do
      SiteSetting.must_approve_users = true
      user

      user.activate
      reviewable = ReviewableUser.find_by(target: user)
      expect(reviewable.pending?).to eq(true)

      user.deactivate(admin)
      expect(reviewable.reload.rejected?).to eq(true)
    end
  end

  describe "anonymous shadow users" do
    fab!(:admin)
    fab!(:master_user) { Fabricate(:user, trust_level: TrustLevel[3]) }

    before do
      SiteSetting.allow_anonymous_mode = true
      SiteSetting.anonymous_posting_allowed_groups = Group::AUTO_GROUPS[:trust_level_1].to_s
    end

    it "deactivates and logs out anonymous shadow users when deactivated", :aggregate_failures do
      shadow_user = AnonymousShadowCreator.get(master_user)
      UserAuthToken.generate!(user_id: shadow_user.id)

      messages =
        MessageBus.track_publish("/logout/#{shadow_user.id}") { master_user.deactivate(admin) }

      expect(shadow_user.reload[:active]).to eq(false)
      expect(shadow_user.user_auth_tokens).to be_empty
      expect(shadow_user.anonymous_user_master.reload.active).to eq(false)
      expect(messages.size).to eq(1)
      expect(messages[0].user_ids).to eq([shadow_user.id])
      expect(messages[0].data).to eq(shadow_user.id)
    end

    it "suspends and logs out anonymous shadow users when suspended", :aggregate_failures do
      freeze_time
      shadow_user = AnonymousShadowCreator.get(master_user)
      UserAuthToken.generate!(user_id: shadow_user.id)

      messages =
        MessageBus.track_publish("/logout/#{shadow_user.id}") do
          master_user.update!(suspended_at: Time.zone.now, suspended_till: 1.day.from_now)
        end

      expect(shadow_user.reload[:suspended_till]).to be_within_one_second_of(1.day.from_now)
      expect(shadow_user[:suspended_at]).to be_within_one_second_of(Time.zone.now)
      expect(shadow_user.user_auth_tokens).to be_empty
      expect(shadow_user.anonymous_user_master.reload.active).to eq(false)
      expect(messages.size).to eq(1)
      expect(messages[0].user_ids).to eq([shadow_user.id])
      expect(messages[0].data).to eq(shadow_user.id)
    end

    def historical_shadow
      shadow = Fabricate(:user)
      AnonymousUser.create!(user: shadow, master_user: master_user, active: false)
      shadow
    end

    it "identifies historical and orphaned shadows independently of anonymous posting eligibility" do
      shadow = Fabricate(:user, trust_level: TrustLevel[0])
      expect(shadow.anonymous_user_master).to be_nil
      AnonymousUser.create!(user_id: shadow.id, master_user_id: master_user.id, active: false)
      SiteSetting.anonymous_posting_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      SiteSetting.allow_anonymous_mode = false

      expect(master_user.anonymous_shadow?).to eq(false)
      expect(shadow.anonymous_shadow?).to eq(true)

      master_user.destroy!

      expect(shadow.reload.anonymous_shadow?).to eq(true)
    end

    it "revokes family sessions and only unrevoked shadow keys using current membership" do
      freeze_time(Time.zone.now.change(usec: 0))
      shadow = AnonymousShadowCreator.get(master_user)
      master_user.anonymous_user_shadows.load
      previous_shadow = historical_shadow
      outsider = Fabricate(:user)
      users = [master_user, shadow, previous_shadow, outsider]
      tokens = users.map { |owner| UserAuthToken.generate!(user_id: owner.id) }
      subscriptions = users.map { |owner| Fabricate(:push_subscription, user: owner) }
      master_key, shadow_key, previous_shadow_key, outsider_key =
        users.map { |owner| Fabricate(:user_api_key, user: owner) }
      revoked_key = Fabricate(:user_api_key, user: previous_shadow, revoked_at: 1.day.ago)

      master_user.revoke_family_sessions!

      expect(UserAuthToken.where(id: tokens.map(&:id)).pluck(:user_id)).to contain_exactly(
        outsider.id,
      )
      expect(
        PushSubscription.where(id: subscriptions.map(&:id)).pluck(:user_id),
      ).to contain_exactly(outsider.id)
      expect(master_key.reload.revoked_at).to be_nil
      expect(outsider_key.reload.revoked_at).to be_nil
      expect(shadow_key.reload.revoked_at).to eq_time(Time.zone.now)
      expect(previous_shadow_key.reload.revoked_at).to eq_time(Time.zone.now)
      expect(revoked_key.reload.revoked_at).to eq_time(1.day.ago)
    end

    it "revokes the family when a historical shadow explicitly revokes credentials" do
      shadow = AnonymousShadowCreator.get(master_user)
      previous_shadow = historical_shadow
      master_key = Fabricate(:user_api_key, user: master_user)
      sibling_key = Fabricate(:user_api_key, user: shadow)
      users = [master_user, shadow, previous_shadow]
      tokens = users.map { |owner| UserAuthToken.generate!(user_id: owner.id) }

      previous_shadow.revoke_family_sessions!

      expect(UserAuthToken.where(id: tokens.map(&:id))).to be_empty
      expect(sibling_key.reload.revoked_at).to be_present
      expect(master_key.reload.revoked_at).to be_nil
    end

    it "revokes only the historical shadow's credentials when its password changes" do
      sibling = AnonymousShadowCreator.get(master_user)
      shadow = historical_shadow
      users = [master_user, sibling, shadow]
      tokens = users.map { |owner| UserAuthToken.generate!(user_id: owner.id) }
      subscriptions = users.map { |owner| Fabricate(:push_subscription, user: owner) }
      keys = users.map { |owner| Fabricate(:user_api_key, user: owner) }

      shadow.update!(password: SecureRandom.hex)

      remaining = [master_user.id, sibling.id]
      expect(UserAuthToken.where(id: tokens.map(&:id)).pluck(:user_id)).to match_array(remaining)
      expect(PushSubscription.where(id: subscriptions.map(&:id)).pluck(:user_id)).to match_array(
        remaining,
      )
      expect(UserApiKey.where(id: keys.map(&:id), revoked_at: nil).pluck(:user_id)).to match_array(
        remaining,
      )
    end

    it "revokes both current and historical shadow credentials when the master is destroyed" do
      shadows = [AnonymousShadowCreator.get(master_user), historical_shadow]
      tokens = shadows.map { |shadow| UserAuthToken.generate!(user_id: shadow.id) }
      keys = shadows.map { |shadow| Fabricate(:user_api_key, user: shadow) }

      master_user.destroy!

      expect(UserAuthToken.where(id: tokens.map(&:id))).to be_empty
      expect(keys.map { |key| key.reload.revoked_at }).to all(be_present)
    end

    it "removes a single shadow without revoking master or sibling credentials" do
      shadow = AnonymousShadowCreator.get(master_user)
      sibling = historical_shadow
      users = [master_user, sibling, shadow]
      tokens = users.map { |owner| UserAuthToken.generate!(user_id: owner.id) }
      master_key, sibling_key, shadow_key =
        users.map { |owner| Fabricate(:user_api_key, user: owner) }

      shadow.destroy!

      expect(UserAuthToken.where(id: tokens.map(&:id)).pluck(:user_id)).to contain_exactly(
        master_user.id,
        sibling.id,
      )
      expect(master_key.reload.revoked_at).to be_nil
      expect(sibling_key.reload.revoked_at).to be_nil
      expect(UserApiKey.exists?(shadow_key.id)).to eq(false)
    end

    it "cleans up only the calling shadow's credentials when its master is missing" do
      shadow = AnonymousShadowCreator.get(master_user)
      sibling = historical_shadow
      master_user.destroy!
      shadow_token = UserAuthToken.generate!(user_id: shadow.id)
      sibling_token = UserAuthToken.generate!(user_id: sibling.id)
      shadow_key = Fabricate(:user_api_key, user: shadow)
      sibling_key = Fabricate(:user_api_key, user: sibling)

      shadow.revoke_family_sessions!

      expect(UserAuthToken.exists?(shadow_token.id)).to eq(false)
      expect(UserAuthToken.exists?(sibling_token.id)).to eq(true)
      expect(shadow_key.reload.revoked_at).to be_present
      expect(sibling_key.reload.revoked_at).to be_nil
    end
  end

  describe "delete posts in batches" do
    fab!(:post1, :post)
    fab!(:user) { post1.user }
    fab!(:post2) { Fabricate(:post, topic: post1.topic, user: user) }
    fab!(:post3) { Fabricate(:post, user: user) }
    fab!(:posts) { [post1, post2, post3] }
    fab!(:post_ids) { [post1.id, post2.id, post3.id] }
    let(:guardian) { Guardian.new(Fabricate(:admin)) }

    fab!(:reviewable_queued_post) { Fabricate(:reviewable_queued_post, target_created_by: user) }

    it "deletes only one batch of posts" do
      post2
      deleted_posts = user.delete_posts_in_batches(guardian, 1)
      expect(Post.where(id: post_ids).count).to eq(2)
      expect(deleted_posts.length).to eq(1)
      expect(deleted_posts[0]).to eq(post2)
    end

    it "correctly deletes posts and topics" do
      posts
      user.delete_posts_in_batches(guardian, 20)

      expect(Post.where(id: post_ids)).to be_empty
      expect(Reviewable.where(created_by: user).count).to eq(0)

      posts.each { |p| expect(Topic.find_by(id: p.topic_id)).to be_nil if p.is_first_post? }
    end

    it "deletes reviewables that have notes" do
      reviewable = Fabricate(:reviewable_queued_post, created_by: user)
      Fabricate(:reviewable_note, reviewable: reviewable)

      posts
      user.delete_posts_in_batches(guardian, 20)

      expect(Post.where(id: post_ids)).to be_empty
      expect(Reviewable.where(created_by: user).count).to eq(0)
      expect(ReviewableNote.where(reviewable_id: reviewable.id).count).to eq(0)
    end

    it "keeps reviewables for posts the user flagged first" do
      other_flagger = Fabricate(:user)
      reviewable =
        Fabricate(
          :reviewable_flagged_post,
          created_by: user,
          reviewable_scores: [
            Fabricate.build(:reviewable_score, user: user, status: :pending),
            Fabricate.build(:reviewable_score, user: other_flagger, status: :pending),
          ],
        )

      posts
      user.delete_posts_in_batches(guardian, 20)

      expect(reviewable.reload).to be_pending
      expect(reviewable.reviewable_scores.pending.pluck(:user_id)).to contain_exactly(
        user.id,
        other_flagger.id,
      )
    end

    it "releases snapshot uploads when deleting the user's profile reports in a batch" do
      profile = Fabricate(:user).user_profile
      header = Fabricate(:upload)
      profile.update!(profile_background_upload: header)
      report = Fabricate(:reviewable_flagged_profile, created_by: user, target: profile)
      reference = report.upload_references.find_by!(upload: header)

      user.delete_posts_in_batches(guardian, 1)

      expect(Reviewable.exists?(report.id)).to be(false)
      expect(UploadReference.exists?(reference.id)).to be(false)
    end

    it "does not allow non moderators to delete all posts" do
      invalid_guardian = Guardian.new(Fabricate(:user))

      expect do
        user.delete_posts_in_batches(invalid_guardian)
      end.to raise_error Discourse::InvalidAccess

      posts.each do |p|
        p.reload
        expect(p).to be_present
        expect(p.topic).to be_present
      end
    end
  end

  describe "new" do
    subject(:user) { Fabricate.build(:user) }

    it { is_expected.to be_valid }
    it { is_expected.not_to be_admin }
    it { is_expected.not_to be_approved }

    it "is properly initialized" do
      expect(user.approved_at).to be_blank
      expect(user.approved_by_id).to be_blank
    end

    it "triggers an extensibility event" do
      event = DiscourseEvent.track_events { user.save! }.first

      expect(event[:event_name]).to eq(:user_created)
      expect(event[:params].first).to eq(user)
    end

    context "with after_save" do
      before { user.save! }

      it "has correct settings" do
        expect(user.email_tokens).to be_present
        expect(user.user_stat).to be_present
        expect(user.user_profile).to be_present
        expect(user.user_option.email_messages_level).to eq(UserOption.email_level_types[:always])
        expect(user.user_option.email_level).to eq(UserOption.email_level_types[:only_when_away])
      end

      context "with avatar" do
        let(:user) { build(:user, uploaded_avatar_id: 99, username: "Sam") }

        it "mark all the user's quoted posts as 'needing a rebake' when the avatar changes" do
          topic = Fabricate(:topic, user: user)
          quoted_post = create_post(user: user, topic: topic, post_number: 1, raw: "quoted post")
          post = create_post(raw: <<~RAW)
            Lorem ipsum

            [quote="#{user.username}, post:1, topic:#{quoted_post.topic.id}"]
            quoted post
            [/quote]
          RAW

          expect(post.baked_version).not_to be_nil

          user.update!(name: "Sam")
          expect(post.reload.baked_version).not_to be_nil

          expect_enqueued_with(job: :rebake_quoted_posts_for_user, args: { user_id: user.id }) do
            user.update!(uploaded_avatar_id: 100)
          end
        end
      end
    end

    it "downcases email addresses" do
      user = Fabricate.build(:user, email: "Fancy.Caps.4.U@gmail.com")
      user.valid?
      expect(user.email).to eq("fancy.caps.4.u@gmail.com")
    end

    it "strips whitespace from email addresses" do
      user = Fabricate.build(:user, email: " example@gmail.com ")
      user.valid?
      expect(user.email).to eq("example@gmail.com")
    end
  end

  describe "ip address validation" do
    it "validates ip_address for new users" do
      u = Fabricate.build(:user)
      AllowedIpAddressValidator
        .any_instance
        .expects(:validate_each)
        .with(u, :ip_address, u.ip_address)
      u.valid?
    end

    it "does not validate ip_address when updating an existing user" do
      u = Fabricate(:user)
      u.ip_address = "87.123.23.11"
      AllowedIpAddressValidator.any_instance.expects(:validate_each).never
      u.valid?
    end
  end

  describe "trust levels" do
    # NOTE be sure to use build to avoid db calls
    let(:user) { Fabricate.build(:user, trust_level: TrustLevel[0]) }

    it "sets to the default trust level setting" do
      SiteSetting.default_trust_level = TrustLevel[4]
      expect(User.new.trust_level).to eq(TrustLevel[4])
    end

    describe "has_trust_level?" do
      it "raises an error with an invalid level" do
        expect { user.has_trust_level?(:wat) }.to raise_error(InvalidTrustLevel)
      end

      it "is true for your basic level" do
        expect(user.has_trust_level?(TrustLevel[0])).to eq(true)
      end

      it "is false for a higher level" do
        expect(user.has_trust_level?(TrustLevel[2])).to eq(false)
      end

      it "is true if you exceed the level" do
        user.trust_level = TrustLevel[4]
        expect(user.has_trust_level?(TrustLevel[1])).to eq(true)
      end

      it "is true for an admin even with a low trust level" do
        user.trust_level = TrustLevel[0]
        user.admin = true
        expect(user.has_trust_level?(TrustLevel[1])).to eq(true)
      end
    end

    describe "moderator" do
      it "isn't a moderator by default" do
        expect(user.moderator?).to eq(false)
      end

      it "is a moderator if the user level is moderator" do
        user.moderator = true
        expect(user.has_trust_level?(TrustLevel[4])).to eq(true)
      end

      it "is staff if the user is an admin" do
        user.admin = true
        expect(user.staff?).to eq(true)
      end
    end
  end

  describe "staff and regular users" do
    subject(:user) { Fabricate.build(:user) }

    describe "#staff?" do
      it { is_expected.not_to be_staff }

      context "for a moderator user" do
        before { user.moderator = true }

        it { is_expected.to be_staff }
      end

      context "for an admin user" do
        before { user.admin = true }

        it { is_expected.to be_staff }
      end
    end

    describe "#regular?" do
      it { is_expected.to be_regular }

      context "for a moderator user" do
        before { user.moderator = true }

        it { is_expected.not_to be_regular }
      end

      context "for an admin user" do
        before { user.admin = true }

        it { is_expected.not_to be_regular }
      end
    end
  end

  describe "email_hash" do
    fab!(:user)
    fab!(:user2, :user)

    it "hashes the email address" do
      expect(user.email_hash).to match(/^[0-9a-f]{32}$/)
    end

    it "lowercases the email before hashing" do
      user.email = "example@example.com"
      user2.email = "ExAmPlE@eXaMpLe.com"

      expect(user.email_hash).to eq(user2.email_hash)
    end

    it "trims whitespace before hashing" do
      user.email = "example@example.com"
      user2.email = " example@example.com "

      expect(user.email_hash).to eq(user2.email_hash)
    end
  end

  describe "associated_accounts" do
    fab!(:user)

    it "finds social associations" do
      expect(user.associated_accounts).to eq([])

      UserAssociatedAccount.create(
        user_id: user.id,
        provider_name: "twitter",
        provider_uid: "1",
        info: {
          nickname: "sam",
        },
      )
      UserAssociatedAccount.create(
        user_id: user.id,
        provider_name: "facebook",
        provider_uid: "1234",
        info: {
          email: "test@example.com",
        },
      )
      UserAssociatedAccount.create(
        user_id: user.id,
        provider_name: "discord",
        provider_uid: "examplel123123",
        info: {
          nickname: "sam",
        },
      )
      UserAssociatedAccount.create(
        user_id: user.id,
        provider_name: "google_oauth2",
        provider_uid: "1",
        info: {
          email: "sam@sam.com",
        },
      )
      UserAssociatedAccount.create(
        user_id: user.id,
        provider_name: "github",
        provider_uid: "1",
        info: {
          nickname: "sam",
        },
      )

      user.reload
      expect(user.associated_accounts.map { |a| a[:name] }).to contain_exactly(
        "twitter",
        "facebook",
        "google_oauth2",
        "github",
        "discord",
      )
    end
  end

  describe ".is_singular_admin?" do
    it "returns true if user is singular admin" do
      admin = Fabricate(:admin)
      expect(admin.is_singular_admin?).to eq(true)
    end

    it "returns false if user is not the only admin" do
      admin = Fabricate(:admin)
      Fabricate(:admin)

      expect(admin.is_singular_admin?).to eq(false)
    end
  end

  describe "name heuristics" do
    it "is able to guess a decent name from an email" do
      expect(User.suggest_name("sam.saffron@gmail.com")).to eq("Sam Saffron")
    end

    it "is able to guess a decent name from username" do
      expect(User.suggest_name("@sam.saffron")).to eq("Sam Saffron")
    end

    it "is able to guess a decent name from name" do
      expect(User.suggest_name("sam saffron")).to eq("Sam Saffron")
    end
  end

  describe "username format" do
    fab!(:user)

    def assert_bad(username)
      user.username = username
      expect(user.valid?).to eq(false)
    end

    def assert_good(username)
      user.username = username
      expect(user.valid?).to eq(true)
    end

    it "requires at least SiteSetting.min_username_length characters" do
      SiteSetting.min_username_length = 5
      assert_bad("abcd")
      assert_good("abcde")
    end

    context "when Unicode usernames are disabled" do
      before { SiteSetting.unicode_usernames = false }

      it "allows first.last" do
        assert_good("first.last")
      end

      it "allows first" do
        assert_good("first")
      end

      it "allows first-last" do
        assert_good("first-last")
      end

      it "allows _name" do
        assert_good("_name")
      end

      it "allows first_last" do
        assert_good("first_last")
      end

      it "allows mc.hammer_nose" do
        assert_good("mc.hammer_nose")
      end

      it "allows UPPERCASE" do
        assert_good("UPPERCASE")
      end

      it "allows sgif" do
        assert_good("sgif")
      end

      it "disallows traildot." do
        assert_bad("traildot.")
      end

      it "disallows has space" do
        assert_bad("has space")
      end

      it "disallows double__underscore" do
        assert_bad("double__underscore")
      end

      it "disallows with%symbol" do
        assert_bad("with%symbol")
      end

      it "disallows Exclamation!" do
        assert_bad("Exclamation!")
      end

      it "disallows @twitter" do
        assert_bad("@twitter")
      end

      it "disallows my@email.com" do
        assert_bad("my@email.com")
      end

      it "disallows .tester" do
        assert_bad(".tester")
      end

      it "disallows sa$sy" do
        assert_bad("sa$sy")
      end

      it "disallows sam.json" do
        assert_bad("sam.json")
      end

      it "disallows sam.xml" do
        assert_bad("sam.xml")
      end

      it "disallows sam.html" do
        assert_bad("sam.html")
      end

      it "disallows sam.htm" do
        assert_bad("sam.htm")
      end

      it "disallows sam.js" do
        assert_bad("sam.js")
      end

      it "disallows sam.woff" do
        assert_bad("sam.woff")
      end

      it "disallows sam.Png" do
        assert_bad("sam.Png")
      end

      it "disallows sam.gif" do
        assert_bad("sam.gif")
      end
    end

    context "when Unicode usernames are enabled" do
      before { SiteSetting.unicode_usernames = true }

      it "allows Джофрэй" do
        assert_good("Джофрэй")
      end

      it "allows Джо.фрэй" do
        assert_good("Джо.фрэй")
      end

      it "allows Джофр-эй" do
        assert_good("Джофр-эй")
      end

      it "allows Д.жофрэй" do
        assert_good("Д.жофрэй")
      end

      it "allows 乔夫雷" do
        assert_good("乔夫雷")
      end

      it "allows 乔夫_雷" do
        assert_good("乔夫_雷")
      end

      it "allows _乔夫雷" do
        assert_good("_乔夫雷")
      end

      it "disallows .Джофрэй" do
        assert_bad(".Джофрэй")
      end

      it "disallows Джофрэй." do
        assert_bad("Джофрэй.")
      end

      it "disallows Джо фрэй" do
        assert_bad("Джо фрэй")
      end

      it "disallows Джоф__рэй" do
        assert_bad("Джоф__рэй")
      end

      it "disallows 乔夫雷.js" do
        assert_bad("乔夫雷.js")
      end

      it "disallows 乔夫雷." do
        assert_bad("乔夫雷.")
      end

      it "disallows 乔夫%雷" do
        assert_bad("乔夫%雷")
      end
    end
  end

  describe "username uniqueness" do
    fab!(:user)

    let!(:codinghorror) { Fabricate.build(:coding_horror) }

    it "rejects saving a reused username" do
      codinghorror.username = user.username
      expect(codinghorror.save).to eq(false)
    end

    it "rejects reused usernames regardless of case" do
      codinghorror.username = user.username.upcase
      expect(codinghorror.save).to eq(false)
    end
  end

  describe ".username_available?" do
    it "returns true for a username that is available" do
      expect(User.username_available?("BruceWayne")).to eq(true)
    end

    it "returns false when a username is taken" do
      expect(User.username_available?(Fabricate(:user).username)).to eq(false)
    end

    it "returns false when a username is reserved" do
      SiteSetting.reserved_usernames = "test|donkey"
      expect(User.username_available?("tESt")).to eq(false)
    end

    it "returns true when reserved username is explicitly allowed" do
      SiteSetting.reserved_usernames = "test|donkey"

      expect(User.username_available?("tESt", nil, allow_reserved_username: true)).to eq(true)
    end

    it "returns true when username is associated to a staged user of the same email" do
      staged = Fabricate(:user, staged: true, email: "foo@bar.com")
      expect(User.username_available?(staged.username, staged.primary_email.email)).to eq(true)

      user = Fabricate(:user, email: "bar@foo.com")
      expect(User.username_available?(user.username, user.primary_email.email)).to eq(false)
    end

    it "returns false when a username equals an existing group name" do
      Fabricate(:group, name: "foo")
      expect(User.username_available?("Foo")).to eq(false)
    end

    context "with Unicode usernames enabled" do
      before { SiteSetting.unicode_usernames = true }

      it "returns false when the username is taken, but the Unicode normalization form is different" do
        Fabricate(:user, username: "L\u00F6we") # NFC
        requested_username = "Lo\u0308we" # NFD
        expect(User.username_available?(requested_username)).to eq(false)
      end

      it "returns false when the username is taken and the case differs" do
        Fabricate(:user, username: "LÖWE")
        expect(User.username_available?("löwe")).to eq(false)
      end
    end
  end

  describe ".reserved_username?" do
    it "returns true when a username is reserved" do
      SiteSetting.reserved_usernames = "test|donkey"

      expect(User.reserved_username?("donkey")).to eq(true)
      expect(User.reserved_username?("DonKey")).to eq(true)
      expect(User.reserved_username?("test")).to eq(true)
    end

    it "rejects usernames matching a reserved expression" do
      SiteSetting.reserved_usernames = "test)|*admin*|foo*|*bar|abc.def|löwe|ka\u0308fer"

      expect(User.reserved_username?("test")).to eq(false)
      expect(User.reserved_username?("abc9def")).to eq(false)

      expect(User.reserved_username?("admin")).to eq(true)
      expect(User.reserved_username?("foo")).to eq(true)
      expect(User.reserved_username?("bar")).to eq(true)

      expect(User.reserved_username?("admi")).to eq(false)
      expect(User.reserved_username?("bar.foo")).to eq(false)
      expect(User.reserved_username?("foo.bar")).to eq(true)
      expect(User.reserved_username?("baz.bar")).to eq(true)

      expect(User.reserved_username?("LÖwe")).to eq(true)
      expect(User.reserved_username?("Lo\u0308we")).to eq(true) # NFD
      expect(User.reserved_username?("löwe")).to eq(true) # NFC
      expect(User.reserved_username?("käfer")).to eq(true) # NFC
    end

    it "does not error out when there are no reserved usernames" do
      SiteSetting.stubs(:reserved_usernames).returns(nil)

      expect { User.username_available?("Foo") }.not_to raise_error
    end
  end

  describe "email_validator" do
    it "accepts valid email addresses" do
      user = Fabricate.build(:user, email: "good@gmail.com")
      expect(user).to be_valid
    end

    it "rejects addresses from a blocked domain" do
      SiteSetting.blocked_email_domains = "mailinator.com"
      expect(Fabricate.build(:user, email: "notgood@mailinator.com")).not_to be_valid
      expect(Fabricate.build(:user, email: "mailinator@gmail.com")).to be_valid
    end

    it "rejects addresses from multiple blocked domains" do
      SiteSetting.blocked_email_domains = "mailinator.com|trashmail.net"
      expect(Fabricate.build(:user, email: "notgood@mailinator.com")).not_to be_valid
      expect(Fabricate.build(:user, email: "notgood@trashmail.net")).not_to be_valid
      expect(Fabricate.build(:user, email: "mailinator.com@gmail.com")).to be_valid
    end

    it "accepts partial matches of blocked domains" do
      SiteSetting.blocked_email_domains = "mail.com"
      expect(Fabricate.build(:user, email: "mailinator@gmail.com")).to be_valid
    end

    it "matches blocked email domains regardless of case" do
      SiteSetting.blocked_email_domains = "trashmail.net"
      expect(Fabricate.build(:user, email: "notgood@TRASHMAIL.NET")).not_to be_valid
    end

    it "rejects subdomains of blocked email domains" do
      SiteSetting.blocked_email_domains = "domain.com"
      expect(Fabricate.build(:user, email: "notgood@sub.domain.com")).not_to be_valid
    end

    it "skips the blocklist if skip_email_validation is set" do
      SiteSetting.blocked_email_domains = "domain.com"
      user = Fabricate.build(:user, email: "notgood@sub.domain.com")
      user.skip_email_validation = true
      expect(user).to be_valid
    end

    it "blocklist should not reject developer emails" do
      Rails.configuration.stubs(:developer_emails).returns("developer@discourse.org")
      SiteSetting.blocked_email_domains = "discourse.org"
      expect(Fabricate.build(:user, email: "developer@discourse.org")).to be_valid
    end

    it "treats periods literally in email domain restrictions" do
      SiteSetting.blocked_email_domains = "trashmail.net"
      expect(Fabricate.build(:user, email: "good@trashmailinet.com")).to be_valid
    end

    it "does not apply domain restrictions to unchanged existing emails" do
      u = Fabricate(:user, email: "in_before_blocklisted@fakemail.com")
      SiteSetting.blocked_email_domains = "fakemail.com"
      expect(u).to be_valid
    end

    it "applies domain restrictions when the email changes" do
      SiteSetting.blocked_email_domains = "mailinator.com"
      u = Fabricate(:user, email: "good@gmail.com")
      u.email = "nope@mailinator.com"
      expect(u).not_to be_valid
    end

    it "allowlist should reject some emails based on the allowed_email_domains site setting" do
      SiteSetting.allowed_email_domains = "vaynermedia.com"
      user = Fabricate.build(:user, email: "notgood@mailinator.com")
      expect(user).not_to be_valid
      expect(user.errors.messages[:primary_email]).to include(I18n.t("user.email.not_allowed"))
      expect(Fabricate.build(:user, email: "sbauch@vaynermedia.com")).to be_valid
    end

    it "rejects emails outside multiple allowed domains" do
      SiteSetting.allowed_email_domains = "vaynermedia.com|gmail.com"
      expect(Fabricate.build(:user, email: "notgood@mailinator.com")).not_to be_valid
      expect(Fabricate.build(:user, email: "notgood@trashmail.net")).not_to be_valid
      expect(Fabricate.build(:user, email: "mailinator.com@gmail.com")).to be_valid
      expect(Fabricate.build(:user, email: "mailinator.com@vaynermedia.com")).to be_valid
    end

    it "accepts allowed email domains regardless of case" do
      SiteSetting.allowed_email_domains = "vaynermedia.com"
      expect(Fabricate.build(:user, email: "good@VAYNERMEDIA.COM")).to be_valid
    end

    it "allowlist should accept developer emails" do
      Rails.configuration.stubs(:developer_emails).returns("developer@discourse.org")
      SiteSetting.allowed_email_domains = "awesome.org"
      expect(Fabricate.build(:user, email: "developer@discourse.org")).to be_valid
    end

    it "email allowlist should not be used to validate existing records" do
      u = Fabricate(:user, email: "in_before_allowlisted@fakemail.com")
      SiteSetting.blocked_email_domains = "vaynermedia.com"
      expect(u).to be_valid
    end

    it "email allowlist should be used when email is being changed" do
      SiteSetting.allowed_email_domains = "vaynermedia.com"
      u = Fabricate(:user, email: "good@vaynermedia.com")
      u.email = "nope@mailinator.com"
      expect(u).not_to be_valid
    end

    it "doesn't validate email address for staged users" do
      SiteSetting.allowed_email_domains = "foo.com"
      SiteSetting.blocked_email_domains = "bar.com"

      user = Fabricate.build(:user, staged: true, email: "foo@bar.com")

      expect(user.save).to eq(true)
    end
  end

  describe "passwords" do
    let(:user) { Fabricate.build(:user, active: false) }

    it "does not lock a credential identity or sweep credentials on creation" do
      queries = track_sql_queries { user.save! }

      expect(queries.grep(/FROM "anonymous_users"|FROM "users".*FOR UPDATE/i)).to be_empty
      expect(
        queries.grep(/(?:FROM|UPDATE) "(?:user_auth_tokens|user_api_keys|push_subscriptions)"/i),
      ).to be_empty
      expect(user.email_tokens.where(expired: false)).to exist
    end

    it "keeps the account inactive despite a valid password" do
      user.password = "ilovepasta"
      user.save!

      expect(user.active).to eq(false)
      expect(user.confirm_password?("ilovepasta")).to eq(true)

      email_token = Fabricate(:email_token, user:, email: "pasta@delicious.com")

      UserAuthToken.generate!(user_id: user.id)

      user.password = "passwordT0"
      user.save!

      # must expire old token on password change
      expect(user.user_auth_tokens.count).to eq(0)

      email_token.reload
      expect(email_token.expired).to eq(true)
    end
  end

  describe "previous_visit_at" do
    fab!(:user)
    let!(:first_visit_date) { Time.zone.now }
    let!(:second_visit_date) { 2.hours.from_now }
    let!(:third_visit_date) { 5.hours.from_now }

    before do
      SiteSetting.active_user_rate_limit_secs = 0
      SiteSetting.previous_visit_timeout_hours = 1
    end

    after { reset_last_seen_cache!(user) }

    it "records the previous visit when a later visit starts" do
      expect(user.previous_visit_at).to eq(nil)

      # first visit
      user.update_last_seen!(first_visit_date)
      expect(user.previous_visit_at).to eq(nil)

      # updated same time
      user.update_last_seen!(first_visit_date)
      user.reload
      expect(user.previous_visit_at).to eq(nil)

      # second visit
      user.update_last_seen!(second_visit_date)
      user.reload
      expect(user.previous_visit_at).to eq_time(first_visit_date)

      # third visit
      user.update_last_seen!(third_visit_date)
      user.reload
      expect(user.previous_visit_at).to eq_time(second_visit_date)
    end
  end

  describe "update_last_seen!" do
    fab!(:user)
    let!(:first_visit_date) { Time.zone.now }
    let!(:second_visit_date) { 2.hours.from_now }

    after { reset_last_seen_cache!(user) }

    it "updates the last seen value" do
      expect(user.last_seen_at).to eq nil
      user.update_last_seen!(first_visit_date)
      expect(user.reload.last_seen_at).to eq_time(first_visit_date)
    end

    it "sets the first seen value when missing" do
      user.update_last_seen!(first_visit_date)
      expect(user.reload.first_seen_at).to eq_time(first_visit_date)
    end

    it "preserves the existing first seen value" do
      user.update_last_seen!(first_visit_date)
      user.update_last_seen!(second_visit_date)
      expect(user.reload.first_seen_at).to eq_time(first_visit_date)
    end

    it "triggers user_seen with the previous seen timestamp" do
      user.update_last_seen!(first_visit_date)

      events =
        DiscourseEvent.track_events(:user_seen) do
          user.update_last_seen!(second_visit_date, force: true)
        end

      expect(events.first[:params]).to eq([user, first_visit_date])
    end
  end

  describe "update_timezone_if_missing" do
    subject(:user) { Fabricate(:user, last_seen_at: 1.day.ago, timezone: nil) }

    let(:timezone) { nil }

    it "does nothing if timezone is nil" do
      user.update_timezone_if_missing(timezone)
      expect(user.reload.user_option.timezone).to eq(nil)
    end

    context "if timezone is provided" do
      context "if the timezone is valid" do
        let(:timezone) { "Australia/Melbourne" }

        context "if no timezone exists on user option" do
          it "sets the timezone for the user" do
            user.update_timezone_if_missing(timezone)
            expect(user.reload.user_option.timezone).to eq(timezone)
          end
        end
      end

      context "if the timezone is not valid" do
        let(:timezone) { "Jupiter" }

        context "if no timezone exists on user option" do
          it "does not set the timezone for the user" do
            user.update_timezone_if_missing(timezone)
            expect(user.reload.user_option.timezone).to eq(nil)
          end
        end
      end

      context "if a timezone already exists on user option" do
        before { user.user_option.update_attribute(:timezone, "America/Denver") }

        it "does not update the timezone" do
          user.update_timezone_if_missing(timezone)
          expect(user.reload.user_option.timezone).to eq("America/Denver")
        end
      end
    end

    it "refreshes a loaded user_option when updated and keeps it loaded when unchanged" do
      loaded_option = user.user_option
      expect(loaded_option.timezone).to eq(nil)

      user.update_timezone_if_missing("Australia/Melbourne")
      expect(user.user_option.timezone).to eq("Australia/Melbourne")

      current_option = user.user_option
      user.update_timezone_if_missing("America/Denver")
      expect(user.association(:user_option).loaded?).to eq(true)
      expect(user.user_option).to equal(current_option)
      expect(user.user_option.timezone).to eq("Australia/Melbourne")
    end
  end

  describe "last_seen_at" do
    fab!(:user)

    it "has a blank last seen value on creation" do
      expect(user.last_seen_at).to eq(nil)
    end

    it "starts with zero days visited" do
      expect(user.user_stat.days_visited).to eq(0)
    end

    describe "with no previous values" do
      after do
        reset_last_seen_cache!(user)
        unfreeze_time
        reset_last_seen_cache!(user)
      end

      it "updates last_seen_at" do
        date = freeze_time
        user.update_last_seen!

        expect(user.last_seen_at).to eq_time(date)
      end

      it "has zero days visited" do
        user.update_last_seen!
        user.reload

        expect(user.user_stat.days_visited).to eq(1)
      end

      it "logs a user visit with the date" do
        date = freeze_time
        user.update_last_seen!

        expect(user.user_visits.first.visited_at).to eq_time(date.to_date)
      end

      context "when called twice" do
        it "doesn't increase days_visited twice" do
          freeze_time
          user.update_last_seen!
          user.update_last_seen!
          user.reload

          expect(user.user_stat.days_visited).to eq(1)
        end
      end

      describe "after 3 days" do
        it "logs a second visit when updated on a later date" do
          user.update_last_seen!
          freeze_time(3.days.from_now)
          user.update_last_seen!

          expect(user.user_visits.count).to eq(2)
        end
      end
    end
  end

  describe "#create_visit_record!" do
    fab!(:user)
    let(:date) { Date.current }

    it "creates a UserVisit and increments days_visited" do
      expect { user.create_visit_record!(date) }.to change {
        user.user_visits.where(visited_at: date).count
      }.by(1).and change { user.user_stat.reload.days_visited }.by(1)
    end

    it "does not increment days_visited when the insert raises" do
      user.create_visit_record!(date)

      expect {
        expect { user.create_visit_record!(date) }.to raise_error(ActiveRecord::RecordNotUnique)
      }.not_to change { user.user_stat.reload.days_visited }
    end
  end

  describe "#update_visit_record!" do
    fab!(:user)
    let(:date) { Date.current }

    it "creates a visit when none exists for the date" do
      expect { user.update_visit_record!(date) }.to change {
        user.user_visits.where(visited_at: date).count
      }.by(1)
    end

    it "is a no-op when a visit already exists for the date" do
      user.update_visit_record!(date)

      expect { user.update_visit_record!(date) }.not_to change {
        user.user_visits.where(visited_at: date).count
      }
    end

    it "marks an existing desktop visit as mobile" do
      user.update_visit_record!(date)
      user.update_visit_record!(date, mobile: true)

      expect(user.visit_record_for(date).mobile).to eq(true)
    end

    it "does not mark an existing mobile visit as desktop" do
      user.update_visit_record!(date, mobile: true)
      user.update_visit_record!(date)

      expect(user.visit_record_for(date).mobile).to eq(true)
    end
  end

  describe "email_confirmed?" do
    fab!(:user)

    context "when email has not been confirmed yet" do
      it "returns false before email confirmation" do
        expect(user.email_confirmed?).to eq(false)
      end
    end

    context "when email has been confirmed" do
      it "returns true after email confirmation" do
        token = Fabricate(:email_token, user: user)
        EmailToken.confirm(token.token)
        expect(user.email_confirmed?).to eq(true)
      end
    end

    context "when user has no email tokens for some reason" do
      it "returns true when no email tokens remain" do
        user.email_tokens.each { |t| t.destroy }
        user.reload
        expect(user.email_confirmed?).to eq(true)
      end
    end
  end

  describe "flag_linked_posts_as_spam" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:admin)
    fab!(:post) do
      PostCreator.new(
        user,
        title: "this topic contains spam",
        raw: "this post has a link: http://discourse.org",
      ).create
    end
    fab!(:another_post) do
      PostCreator.new(
        user,
        title: "this topic also contains spam",
        raw: "this post has a link: http://discourse.org/asdfa",
      ).create
    end
    fab!(:post_without_link) do
      PostCreator.new(
        user,
        title: "this topic shouldn't be spam",
        raw: "this post has no links in it.",
      ).create
    end

    it "has flagged all the user's posts as spam" do
      user.flag_linked_posts_as_spam

      post.reload
      expect(post.spam_count).to eq(1)

      another_post.reload
      expect(another_post.spam_count).to eq(1)

      post_without_link.reload
      expect(post_without_link.spam_count).to eq(0)

      # It doesn't raise an exception if called again
      user.flag_linked_posts_as_spam
    end

    it "does not flags post as spam if the previous flag for that post was disagreed" do
      results = user.flag_linked_posts_as_spam

      expect(post.reload.spam_count).to eq(1)

      results.each { |result| result.reviewable.perform(admin, :disagree) }

      user.flag_linked_posts_as_spam

      expect(post.reload.spam_count).to eq(0)
    end
  end

  describe "#readable_name" do
    context "when name is missing" do
      it "returns just the username" do
        expect(Fabricate(:user, username: "foo", name: nil).readable_name).to eq("foo")
      end
    end

    context "when name and username are identical" do
      it "returns just the username" do
        expect(Fabricate(:user, username: "foo", name: "foo").readable_name).to eq("foo")
      end
    end

    context "when name and username are not identical" do
      it "returns the name and username" do
        expect(Fabricate(:user, username: "foo", name: "Bar Baz").readable_name).to eq(
          "Bar Baz (foo)",
        )
      end
    end
  end

  describe ".ids_by_username_or_email" do
    fab!(:user)
    fab!(:other_user, :user)

    it "returns user ids keyed by the given usernames and email addresses" do
      ids = User.ids_by_username_or_email([user.username, other_user.email])

      expect(ids).to eq(user.username => user.id, other_user.email => other_user.id)
    end

    it "ignores the case of usernames and email addresses" do
      username = user.username.upcase
      email = other_user.email.upcase

      ids = User.ids_by_username_or_email([username, email])

      expect(ids).to eq(username => user.id, email => other_user.id)
    end

    it "leaves out values that match no user" do
      ids = User.ids_by_username_or_email([user.username, "missing", "missing@example.com", ""])

      expect(ids).to eq(user.username => user.id)
    end

    it "matches only usernames when `allow_emails` is false" do
      ids = User.ids_by_username_or_email([user.username, other_user.email], allow_emails: false)

      expect(ids).to eq(user.username => user.id)
    end
  end

  describe ".find_by_username_or_email" do
    it "finds users" do
      bob = Fabricate(:user, username: "bob", email: "bob@example.com")
      found_user = User.find_by_username_or_email("Bob")
      expect(found_user).to eq bob

      found_user = User.find_by_username_or_email("bob@Example.com")
      expect(found_user).to eq bob

      found_user = User.find_by_username_or_email("Bob@Example.com")
      expect(found_user).to eq bob

      found_user = User.find_by_username_or_email("bob1")
      expect(found_user).to be_nil

      found_user = User.find_by_email("bob@Example.com")
      expect(found_user).to eq bob

      found_user = User.find_by_email("BOB@Example.com")
      expect(found_user).to eq bob

      found_user = User.find_by_email("bob")
      expect(found_user).to be_nil

      found_user = User.find_by_username("bOb")
      expect(found_user).to eq bob
    end

    it "finds users with Unicode username" do
      SiteSetting.unicode_usernames = true
      user = Fabricate(:user, username: "löwe")

      expect(User.find_by_username("LÖWE")).to eq(user) # NFC
      expect(User.find_by_username("LO\u0308WE")).to eq(user) # NFD
      expect(User.find_by_username("lo\u0308we")).to eq(user) # NFD
    end
  end

  describe "#post_count" do
    it "uses the stats row created after the association was loaded as missing" do
      user.user_stat.delete
      expect(user.reload.user_stat).to be_nil
      stats = UserStat.create!(user_id: user.id, new_since: Time.current, post_count: 5)

      expect(user.post_count).to eq(5)
      expect(user.user_stat).to eq(stats)
    end
  end

  describe "#new_user_posting_on_first_day?" do
    it "is true for a user who has never posted" do
      expect(Fabricate(:user, created_at: Time.zone.now).new_user_posting_on_first_day?).to eq(true)
    end

    it "is false if the user is moderator or admin" do
      expect(
        Fabricate(:user, created_at: Time.zone.now, moderator: true).new_user_posting_on_first_day?,
      ).to eq(false)
      expect(
        Fabricate(:user, created_at: Time.zone.now, admin: true).new_user_posting_on_first_day?,
      ).to eq(false)
    end

    it "is false for a user that is TL2 or above" do
      expect(
        Fabricate(
          :user,
          created_at: Time.zone.now,
          trust_level: TrustLevel[2],
        ).new_user_posting_on_first_day?,
      ).to eq(false)
      expect(
        Fabricate(
          :user,
          created_at: Time.zone.now,
          trust_level: TrustLevel[3],
        ).new_user_posting_on_first_day?,
      ).to eq(false)
      expect(
        Fabricate(
          :user,
          created_at: Time.zone.now,
          trust_level: TrustLevel[0],
        ).new_user_posting_on_first_day?,
      ).to eq(true)
    end

    it "is true for a TL1 user created less than 24 hours ago" do
      expect(
        Fabricate(
          :user,
          created_at: Time.zone.now,
          trust_level: TrustLevel[1],
        ).new_user_posting_on_first_day?,
      ).to eq(true)
    end

    it "exempts an interactive bot from first-day posting limits without changing its new-user status" do
      bot = Fabricate(:bot, interactive_bot: true, trust_level: TrustLevel[1])

      expect(bot.new_user_posting_on_first_day?).to eq(false)
      expect(bot.new_user?).to eq(true)
    end

    it "is false if account was created more than 24 hours ago" do
      u = Fabricate(:user, created_at: 25.hours.ago)
      expect(u.new_user_posting_on_first_day?).to eq(false)
    end
  end

  describe "#first_day_topics_limit" do
    it "returns the TL1 limit for TL1 users" do
      SiteSetting.max_topics_in_first_day = 3
      SiteSetting.tl1_max_topics_in_first_day = 6

      expect(Fabricate(:user, trust_level: TrustLevel[1]).first_day_topics_limit).to eq(6)
    end
  end

  describe "#first_day_replies_limit" do
    it "returns the TL1 limit for TL1 users" do
      SiteSetting.max_replies_in_first_day = 10
      SiteSetting.tl1_max_replies_in_first_day = 30

      expect(Fabricate(:user, trust_level: TrustLevel[1]).first_day_replies_limit).to eq(30)
    end
  end

  describe "posted too much in topic" do
    let!(:user) { Fabricate(:user, trust_level: TrustLevel[0]) }
    let!(:topic) { Fabricate(:post).topic }

    before do
      # To make testing easier, say 1 reply is too much
      SiteSetting.newuser_max_replies_per_topic = 1
      UserActionManager.enable
    end

    context "for a user who didn't create the topic" do
      let!(:post) { Fabricate(:post, topic: topic, user: user) }

      it "does not return true for staff" do
        user.stubs(:staff?).returns(true)
        expect(user.posted_too_much_in_topic?(topic.id)).to eq(false)
      end

      it "returns true when the user has posted too much" do
        expect(user.posted_too_much_in_topic?(topic.id)).to eq(true)
      end

      context "with a reply" do
        before do
          Jobs.run_immediately!
          PostCreator.new(
            Fabricate(:user),
            raw: "whatever this is a raw post",
            topic_id: topic.id,
            reply_to_post_number: post.post_number,
          ).create
        end

        it "resets the `posted_too_much` threshold" do
          expect(user.posted_too_much_in_topic?(topic.id)).to eq(false)
        end
      end
    end

    it "returns false for a user who created the topic" do
      topic_user = topic.user
      topic_user.trust_level = TrustLevel[0]
      expect(topic.user.posted_too_much_in_topic?(topic.id)).to eq(false)
    end
  end

  describe "#find_email" do
    fab!(:user) { Fabricate(:user, email: "bob@example.com") }

    context "when email is exists in the email logs" do
      before { user.stubs(:last_sent_email_address).returns("bob@lastemail.com") }

      it "returns email from the logs" do
        expect(user.find_email).to eq("bob@lastemail.com")
      end
    end

    context "when email does not exist in the email logs" do
      before { user.stubs(:last_sent_email_address).returns(nil) }

      it "fetches the user's email" do
        expect(user.find_email).to eq(user.email)
      end
    end
  end

  describe "#gravatar_template" do
    it "returns a gravatar based template" do
      expect(User.gravatar_template("em@il.com")).to eq(
        "//www.gravatar.com/avatar/6dc2fde946483a1d8a84b89345a1b638.png?s={size}&r=pg&d=identicon",
      )
    end
  end

  describe "#custom_gravatar" do
    before { SiteSetting.gravatar_base_url = "seccdn.libravatar.org" }

    it "returns a gravatar url as set in the settings" do
      expect(User.gravatar_template("em@il.com")).to eq(
        "//seccdn.libravatar.org/avatar/6dc2fde946483a1d8a84b89345a1b638.png?s={size}&r=pg&d=identicon",
      )
    end
  end

  describe "#letter_avatar_color" do
    before { SiteSetting.restrict_letter_avatar_colors = "2F70AC|ED207B|AAAAAA|77FF33" }

    it "returns custom color if restrict_letter_avatar_colors site setting is set" do
      expect(User.letter_avatar_color("username_one")).to eq("2F70AC")
      expect(User.letter_avatar_color("username_two")).to eq("ED207B")
      expect(User.letter_avatar_color("username_three")).to eq("AAAAAA")
      expect(User.letter_avatar_color("username_four")).to eq("77FF33")
    end
  end

  describe ".username_hash and default .letter_avatar_color" do
    it "computes 32-bit signed wraparound hashes identically across ASCII and Unicode usernames" do
      %w[a alice super_long_moderator_username_2026 日本語ユーザー].each do |name|
        reference =
          name
            .each_char
            .reduce(0) { |res, ch| [((res << 5) - res) + ch.ord].pack("L").unpack("l").first }
            .abs
        expect(User.username_hash(name)).to eq(reference)
      end
    end

    it "formats default LetterAvatar::COLORS hex strings accurately" do
      SiteSetting.restrict_letter_avatar_colors = ""
      %w[system alice codinghorror 日本語].each do |name|
        idx = Digest::MD5.hexdigest(name)[0...15].to_i(16) % LetterAvatar::COLORS.length
        expected = LetterAvatar::COLORS[idx].map { |c| c.to_s(16).rjust(2, "0") }.join
        expect(User.letter_avatar_color(name)).to eq(expected).and be_frozen
      end
    end
  end

  describe ".small_avatar_url" do
    let(:user) { build(:user, username: "Sam") }

    it "returns a 45-pixel-wide avatar" do
      SiteSetting.external_system_avatars_url = ""
      expect(user.small_avatar_url).to eq(
        "//test.localhost/letter_avatar/sam/45/#{LetterAvatar.version}.png",
      )

      SiteSetting.external_system_avatars_url =
        "/letter_avatar_proxy/v4/letter/{first_letter}/{color}/{size}.png"
      expect(user.small_avatar_url).to eq(
        "//test.localhost/letter_avatar_proxy/v4/letter/s/5f9b8f/45.png",
      )
    end
  end

  describe ".avatar_template_url" do
    let(:user) { build(:user, uploaded_avatar_id: 99, username: "Sam") }

    it "returns a schemaless avatar template with correct id" do
      expect(user.avatar_template_url).to eq(
        "//test.localhost/user_avatar/test.localhost/sam/{size}/99_#{OptimizedImage::VERSION}.png",
      )
    end

    it "returns a schemaless cdn-based avatar template" do
      Rails.configuration.action_controller.stubs(:asset_host).returns("http://my.cdn.com")
      expect(user.avatar_template_url).to eq(
        "//my.cdn.com/user_avatar/test.localhost/sam/{size}/99_#{OptimizedImage::VERSION}.png",
      )
    end
  end

  describe ":user_updated" do
    fab!(:avatar, :upload)

    it "reports the avatar when one is picked" do
      user = Fabricate(:user)

      event =
        DiscourseEvent
          .track_events(:user_updated) { user.update!(uploaded_avatar_id: avatar.id) }
          .first

      expect(event[:params]).to eq([user, %w[uploaded_avatar_id]])
    end
  end

  describe "#remove_avatar!" do
    fab!(:avatar, :upload)
    fab!(:gravatar, :upload)
    fab!(:actor, :admin)

    it "drops the stored uploads so the image cannot be re-selected" do
      user = Fabricate(:user, uploaded_avatar_id: avatar.id)
      account = Fabricate(:user_associated_account, user: user, avatar_upload: avatar)
      user.user_avatar.update!(
        custom_upload_id: avatar.id,
        gravatar_upload_id: gravatar.id,
        selected_user_associated_account_id: account.id,
      )

      user.remove_avatar!(actor)

      expect(user.reload.uploaded_avatar_id).to be_nil
      expect(user.user_avatar.reload.custom_upload_id).to be_nil
      expect(user.user_avatar.gravatar_upload_id).to be_nil
      expect(user.user_avatar.selected_user_associated_account_id).to be_nil
      expect(account.reload.avatar_upload_id).to be_nil
      expect(UploadReference.where(target: account)).not_to exist
      expect(
        UserHistory.exists?(action: UserHistory.actions[:removed_avatar], target_user_id: user.id),
      ).to eq(true)
    end

    it "does nothing when there is no avatar to remove" do
      user = Fabricate(:user)

      expect { user.remove_avatar!(actor) }.not_to change {
        UserHistory.where(action: UserHistory.actions[:removed_avatar]).count
      }
    end

    it "works for a user that never had a user_avatar row" do
      user = Fabricate(:user, uploaded_avatar_id: avatar.id)
      user.user_avatar&.destroy
      user.reload

      expect { user.remove_avatar!(actor) }.not_to raise_error
      expect(user.reload.uploaded_avatar_id).to be_nil
    end
  end

  describe "#avatar_template" do
    it "uses the small logo if the user is the system user" do
      logo_small_url = Discourse.store.cdn_url(SiteSetting.logo_small.url)

      expect(Discourse.system_user.avatar_template).to eq(logo_small_url)
    end

    it "uses the system user avatar if the logo is blank" do
      SiteSetting.logo_small = ""
      system_user = Discourse.system_user
      expected = User.avatar_template(system_user.username, system_user.uploaded_avatar_id)

      expect(Discourse.system_user.avatar_template).to eq(expected)
    end

    it "uses the regular avatar for other users" do
      user = Fabricate(:user)
      expected = User.avatar_template(user.username, user.uploaded_avatar_id)

      expect(user.avatar_template).to eq(expected)
    end
  end

  describe "update_posts_read!" do
    context "with a UserVisit record" do
      fab!(:user)
      let!(:now) { Time.zone.now }

      before { user.update_last_seen!(now) }
      after { reset_last_seen_cache!(user) }

      it "with existing UserVisit record, increments the posts_read value" do
        expect {
          user_visit = user.update_posts_read!(2)
          expect(user_visit.posts_read).to eq(2)
        }.to_not change { UserVisit.count }
      end

      it "with no existing UserVisit record, creates a new UserVisit record and increments the posts_read count" do
        expect {
          user_visit = user.update_posts_read!(3, at: 5.days.ago)
          expect(user_visit.posts_read).to eq(3)
        }.to change { UserVisit.count }.by(1)
      end
    end
  end

  describe "primary_group_id" do
    fab!(:user)

    it "has no primary_group_id by default" do
      expect(user.primary_group_id).to eq(nil)
    end

    context "when the user has a group" do
      fab!(:group)

      before do
        group.usernames = user.username
        group.save
        user.primary_group_id = group.id
        user.save
        user.reload
      end

      it "allows using the group as the primary group" do
        expect(user.primary_group_id).to eq(group.id)

        # If we remove the user from the group
        group.usernames = ""
        group.save

        # It should unset it from the primary_group_id
        user.reload
        expect(user.primary_group_id).to eq(nil)
      end
    end
  end

  describe "automatic avatar creation" do
    it "sets a system avatar for new users" do
      SiteSetting.external_system_avatars_url = ""

      u = User.create!(username: "bob", email: "bob@bob.com")
      u.reload
      expect(u.uploaded_avatar_id).to eq(nil)
      expect(u.avatar_template).to eq("/letter_avatar/bob/{size}/#{LetterAvatar.version}.png")
    end
  end

  describe "custom fields" do
    it "allows modification of custom fields" do
      user = Fabricate(:user)

      expect(user.custom_fields["a"]).to eq(nil)

      user.custom_fields["bob"] = "marley"
      user.custom_fields["jack"] = "black"
      user.save

      user = User.find(user.id)

      expect(user.custom_fields["bob"]).to eq("marley")
      expect(user.custom_fields["jack"]).to eq("black")

      user.custom_fields.delete("bob")
      user.custom_fields["jack"] = "jill"

      user.save
      user = User.find(user.id)

      expect(user.custom_fields).to eq("jack" => "jill")
    end
  end

  describe "refresh_avatar" do
    it "enqueues automatic Gravatar downloads only when the user has an email" do
      SiteSetting.automatically_download_gravatars = true

      user = Fabricate(:user)

      expect_enqueued_with(job: :update_gravatar, args: { user_id: user.id }) do
        user.refresh_avatar
      end

      user.primary_email.destroy!
      user.reload

      expect { user.refresh_avatar }.not_to change { Jobs::UpdateGravatar.jobs.count }
    end

    it "enqueues rebake job instead of blocking when avatar is updated" do
      user = Fabricate(:user)
      upload = Fabricate(:upload)

      allow(Post).to receive(:rebake_all_quoted_posts)

      expect_enqueued_with(job: :rebake_quoted_posts_for_user, args: { user_id: user.id }) do
        user.update!(uploaded_avatar_id: upload.id)
      end

      expect(Post).not_to have_received(:rebake_all_quoted_posts)
    end

    it "does not enqueue rebake job when avatar is not changed" do
      user = Fabricate(:user)

      expect_not_enqueued_with(job: :rebake_quoted_posts_for_user) do
        user.update!(name: "New Name")
      end
    end
  end

  describe "real users" do
    it "finds the system user when allowed" do
      ids =
        User
          .real(allowed_bot_user_ids: [Discourse.system_user.id])
          .where(id: Discourse.system_user.id)
          .pluck(:id)
      expect(ids).to eq([Discourse.system_user.id])
    end
  end

  describe "#purge_unactivated" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:admin, :user)
    fab!(:unactivated) { Fabricate(:user, active: false) }
    fab!(:unactivated_old) { Fabricate(:user, active: false, created_at: 1.month.ago) }
    fab!(:unactivated_old_with_system_pm) do
      Fabricate(:user, active: false, created_at: 2.months.ago)
    end
    fab!(:unactivated_old_with_human_pm) do
      Fabricate(:user, active: false, created_at: 2.months.ago)
    end
    fab!(:unactivated_old_with_post) do
      Fabricate(:user, active: false, created_at: 1.month.ago, refresh_auto_groups: true)
    end
    fab!(:unactivated_by_admin) do
      Fabricate(:user, active: false, created_at: 1.month.ago, refresh_auto_groups: true)
    end
    fab!(:unactivated_by_system) do
      Fabricate(:user, active: false, created_at: 1.month.ago, refresh_auto_groups: true)
    end

    before do
      PostCreator.new(
        Discourse.system_user,
        title: "Welcome to our Discourse",
        raw: "This is a welcome message",
        archetype: Archetype.private_message,
        target_usernames: [unactivated_old_with_system_pm.username],
      ).create

      PostCreator.new(
        user,
        title: "Welcome to our Discourse",
        raw: "This is a welcome message",
        archetype: Archetype.private_message,
        target_usernames: [unactivated_old_with_human_pm.username],
      ).create

      PostCreator.new(
        unactivated_old_with_post,
        title: "Test topic from a user",
        raw: "This is a sample message",
      ).create

      UserHistory.create!(
        action: UserHistory.actions[:deactivate_user],
        acting_user: admin,
        target_user: unactivated_by_admin,
      )
      UserHistory.create!(
        action: UserHistory.actions[:deactivate_user],
        acting_user: Discourse.system_user,
        target_user: unactivated_by_system,
      )
    end

    it "removes only old unactivated users that were not manually deactivated" do
      User.purge_unactivated
      expect(User.real.all).to match_array(
        [
          user,
          unactivated,
          unactivated_old_with_human_pm,
          unactivated_old_with_post,
          unactivated_by_admin,
          unactivated_by_system,
          admin,
        ],
      )
    end

    it "does nothing if purge_unactivated_users_grace_period_days is 0" do
      SiteSetting.purge_unactivated_users_grace_period_days = 0
      User.purge_unactivated
      expect(User.real.all).to match_array(
        [
          user,
          unactivated,
          unactivated_old,
          unactivated_old_with_system_pm,
          unactivated_old_with_human_pm,
          unactivated_old_with_post,
          unactivated_by_admin,
          unactivated_by_system,
          admin,
        ],
      )
    end
  end

  describe "#confirm_password?" do
    it "upgrades a stored legacy hash only after a correct password" do
      password = "poutine"
      credential = user.user_password
      algorithm = "$pbkdf2-sha256$i=5,l=32$"
      hash = PasswordHasher.hash_password(password:, salt: credential.password_salt, algorithm:)
      credential.update_columns(password_hash: hash, password_algorithm: algorithm)

      expect(user.confirm_password?("notthepassword")).to be(false)
      expect(credential.reload).to have_attributes(
        password_algorithm: algorithm,
        password_hash: hash,
      )

      expect(user.confirm_password?(password)).to be(true)
      expect(credential.reload.password_algorithm).to eq(UserPassword::TARGET_PASSWORD_ALGORITHM)
      expect(user.reload.confirm_password?(password)).to be(true)
    end
  end

  describe "automatic group membership" do
    fab!(:group) do
      Fabricate(
        :group,
        automatic_membership_email_domains: "bar.com|wat.com",
        grant_trust_level: 1,
        title: "bars and wats",
        primary_group: true,
      )
    end

    it "doesn't automatically add staged users" do
      staged_user = Fabricate(:user, active: true, staged: true, email: "wat@wat.com")
      EmailToken.confirm(Fabricate(:email_token, user: staged_user).token)
      group.reload
      expect(group.users.include?(staged_user)).to eq(false)
    end

    it "is automatically added to a group when the email matches" do
      user = Fabricate(:user, active: true, email: "foo@bar.com")
      EmailToken.confirm(Fabricate(:email_token, user: user).token)
      group.reload
      expect(group.users.include?(user)).to eq(true)

      group_history = GroupHistory.last

      expect(group_history.action).to eq(GroupHistory.actions[:add_user_to_group])
      expect(group_history.acting_user).to eq(Discourse.system_user)
      expect(group_history.target_user).to eq(user)
    end

    it "is automatically added to a group when the email matches the SSO record" do
      user = Fabricate(:user, active: true, email: "sso@bar.com")
      user.create_single_sign_on_record(
        external_id: 123,
        external_email: "sso@bar.com",
        last_payload: "",
      )
      user.set_automatic_groups
      group.reload
      expect(group.users.include?(user)).to eq(true)
    end

    it "get attributes from the group" do
      Jobs.run_immediately!

      user =
        Fabricate.build(
          :user,
          active: true,
          trust_level: 0,
          email: "foo@bar.com",
          password: "strongpassword4Uguys",
        )

      user.password_required!
      user.save!
      EmailToken.confirm(Fabricate(:email_token, user: user).token)
      user.reload

      expect(user.title).to eq("bars and wats")
      expect(user.trust_level).to eq(1)
      expect(user.manual_locked_trust_level).to be_nil
      expect(user.group_granted_trust_level).to eq(1)
    end
  end

  describe "staff info" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:moderator)

    describe "#number_of_flags_given" do
      it "doesn't count disagreed flags" do
        post_agreed = Fabricate(:post)
        PostActionCreator
          .inappropriate(user, post_agreed)
          .reviewable
          .perform(moderator, :agree_and_keep)

        post_deferred = Fabricate(:post)
        PostActionCreator
          .inappropriate(user, post_deferred)
          .reviewable
          .perform(moderator, :ignore_and_do_nothing)

        post_disagreed = Fabricate(:post)
        PostActionCreator
          .inappropriate(user, post_disagreed)
          .reviewable
          .perform(moderator, :disagree)

        expect(user.number_of_flags_given).to eq(2)
      end
    end

    describe "number_of_deleted_posts" do
      it "counts all the posts" do
        # at least 1 "unchanged" post
        Fabricate(:post, user: user)

        post_deleted_by_moderator = Fabricate(:post, user: user)
        PostDestroyer.new(moderator, post_deleted_by_moderator).destroy

        post_deleted_by_user = Fabricate(:post, user: user, post_number: 2)
        PostDestroyer.new(user, post_deleted_by_user).destroy

        # fake stub deletion
        post_deleted_by_user.update_columns(updated_at: 2.days.ago)
        PostDestroyer.destroy_stubs

        expect(user.number_of_deleted_posts).to eq(2)
      end
    end

    describe "#number_of_rejected_posts" do
      it "counts rejected posts" do
        Fabricate(
          :reviewable_queued_post,
          target_created_by: user,
          status: Reviewable.statuses[:rejected],
        )

        expect(user.number_of_rejected_posts).to eq(1)
      end

      it "ignore non-rejected posts" do
        Fabricate(
          :reviewable_queued_post,
          target_created_by: user,
          status: Reviewable.statuses[:approved],
        )

        expect(user.number_of_rejected_posts).to eq(0)
      end

      it "returns 0 when user has no rejected posts" do
        expect(user.number_of_rejected_posts).to eq(0)
      end
    end

    describe "#number_of_flags" do
      it "counts all reviewables for the user" do
        Fabricate(:reviewable_flagged_post, target_created_by: user)
        Fabricate(:reviewable_queued_post, target_created_by: user)

        expect(user.number_of_flags).to eq(2)
      end

      it "ignores reviewables from another user" do
        Fabricate(:reviewable_flagged_post, target_created_by: Fabricate(:user))

        expect(user.number_of_flags).to eq(0)
      end
    end

    describe "#number_of_silencings" do
      it "counts the number of silencings" do
        3.times do
          Fabricate(:user_history, action: UserHistory.actions[:silence_user], target_user: user)
        end
        expect(user.number_of_silencings).to eq(3)

        # ignores other users' history
        Fabricate(:user_history, action: UserHistory.actions[:silence_user])
        expect(user.reload.number_of_silencings).to eq(3)
      end

      it "returns 0 when user has no silencings" do
        expect(user.number_of_silencings).to eq(0)
      end
    end

    describe "#number_of_suspensions" do
      it "returns 0 when user has no suspensions" do
        expect(user.number_of_suspensions).to eq(0)
      end
    end
  end

  describe "new_user?" do
    it "correctly detects new user" do
      user = User.new(created_at: Time.now, trust_level: TrustLevel[0])

      expect(user.new_user?).to eq(true)

      user.trust_level = TrustLevel[1]

      expect(user.new_user?).to eq(true)

      user.trust_level = TrustLevel[2]

      expect(user.new_user?).to eq(false)

      user.trust_level = TrustLevel[0]
      user.moderator = true

      expect(user.new_user?).to eq(false)
    end
  end

  context "when user preferences are overridden" do
    fab!(:category0, :category)
    fab!(:category1, :category)
    fab!(:category2, :category)
    fab!(:category3, :category)
    fab!(:category4, :category)

    before do
      SiteSetting.default_email_digest_frequency = 1440 # daily
      SiteSetting.default_email_level = UserOption.email_level_types[:never]
      SiteSetting.default_email_messages_level = UserOption.email_level_types[:never]
      SiteSetting.disable_mailing_list_mode = false
      SiteSetting.default_email_mailing_list_mode = true

      SiteSetting.default_other_new_topic_duration_minutes = -1 # not viewed
      SiteSetting.default_other_auto_track_topics_after_msecs = 0 # immediately
      SiteSetting.default_other_notification_level_when_replying = 3 # immediately
      SiteSetting.default_other_external_links_in_new_tab = true
      SiteSetting.default_other_enable_quoting = false
      SiteSetting.default_other_enable_smart_lists = false
      SiteSetting.default_other_dynamic_favicon = true
      SiteSetting.default_other_skip_new_user_tips = true
      SiteSetting.default_other_enable_markdown_monospace_font = false

      SiteSetting.default_hide_profile = true
      SiteSetting.default_hide_presence = true
      SiteSetting.default_topics_automatic_unpin = false

      SiteSetting.default_categories_watching = category0.id.to_s
      SiteSetting.default_categories_tracking = category1.id.to_s
      SiteSetting.default_categories_muted = category2.id.to_s
      SiteSetting.default_categories_watching_first_post = category3.id.to_s
      SiteSetting.default_categories_normal = category4.id.to_s
    end

    it "has overridden preferences" do
      user = Fabricate(:user)
      options = user.user_option
      expect(options.mailing_list_mode).to eq(true)
      expect(options.digest_after_minutes).to eq(1440)
      expect(options.email_level).to eq(UserOption.email_level_types[:never])
      expect(options.email_messages_level).to eq(UserOption.email_level_types[:never])
      expect(options.external_links_in_new_tab).to eq(true)
      expect(options.enable_quoting).to eq(false)
      expect(options.enable_smart_lists).to eq(false)
      expect(options.enable_markdown_monospace_font).to eq(false)
      expect(options.dynamic_favicon).to eq(true)
      expect(options.skip_new_user_tips).to eq(true)
      expect(options.hide_profile).to eq(true)
      expect(options.hide_presence).to eq(true)
      expect(options.automatically_unpin_topics).to eq(false)
      expect(options.new_topic_duration_minutes).to eq(-1)
      expect(options.auto_track_topics_after_msecs).to eq(0)
      expect(options.notification_level_when_replying).to eq(3)

      expect(CategoryUser.lookup(user, :watching).pluck(:category_id)).to eq([category0.id])
      expect(CategoryUser.lookup(user, :tracking).pluck(:category_id)).to eq([category1.id])
      expect(CategoryUser.lookup(user, :muted).pluck(:category_id)).to eq([category2.id])
      expect(CategoryUser.lookup(user, :watching_first_post).pluck(:category_id)).to eq(
        [category3.id],
      )
      expect(CategoryUser.lookup(user, :regular).pluck(:category_id)).to eq([category4.id])
    end

    it "does not error on duplicate categories for set_default_categories_preferences" do
      SiteSetting.default_categories_normal = category4.id.to_s + "|" + category4.id.to_s
      user = nil
      expect { user = Fabricate(:user, trust_level: 1) }.not_to raise_error
      expect(CategoryUser.lookup(user, :normal).pluck(:category_id)).to include(category4.id)
    end

    it "does not set category preferences for staged users" do
      user = Fabricate(:user, staged: true)
      expect(CategoryUser.lookup(user, :watching).pluck(:category_id)).to eq([])
      expect(CategoryUser.lookup(user, :tracking).pluck(:category_id)).to eq([])
      expect(CategoryUser.lookup(user, :muted).pluck(:category_id)).to eq([])
      expect(CategoryUser.lookup(user, :watching_first_post).pluck(:category_id)).to eq([])
      expect(CategoryUser.lookup(user, :regular).pluck(:category_id)).to eq([])
    end
  end

  context UserOption do
    it "Creates a UserOption row when a user record is created and destroys once done" do
      user = Fabricate(:user)
      expect(user.user_option.email_level).to eq(UserOption.email_level_types[:only_when_away])

      user_id = user.id
      user.destroy!
      expect(UserOption.find_by(user_id: user_id)).to eq(nil)
    end
  end

  describe "#logged_out" do
    fab!(:user)

    it "publishes the user ID on the logout channel" do
      message = MessageBus.track_publish("/logout/#{user.id}") { user.logged_out }.first

      expect(message.data).to eq(user.id)
    end
  end

  describe "#read_first_notification?" do
    fab!(:user) { Fabricate(:user, trust_level: TrustLevel[0]) }
    fab!(:notification, :private_message_notification)

    describe "when first notification has not been seen" do
      it "returns false before the first notification is seen" do
        expect(user.read_first_notification?).to eq(false)
      end
    end

    describe "when first notification has been seen" do
      it "returns true after the first notification is seen" do
        user.update!(seen_notification_id: notification.id)
        expect(user.reload.read_first_notification?).to eq(true)
      end
    end

    describe "when user is trust level 1" do
      it "returns false for a trust level 1 user" do
        user.update!(trust_level: TrustLevel[1])

        expect(user.read_first_notification?).to eq(false)
      end
    end

    describe "when user skipped new user tips" do
      it "returns true when new user tips are skipped" do
        user.user_option.update!(skip_new_user_tips: true)

        expect(user.read_first_notification?).to eq(true)
      end
    end
  end

  describe "#featured_user_badges" do
    fab!(:user)
    let!(:user_badge_tl1) do
      UserBadge.create(
        badge_id: Badge::BasicUser,
        user: user,
        granted_by: Discourse.system_user,
        granted_at: Time.now,
      )
    end
    let!(:user_badge_tl2) do
      UserBadge.create(
        badge_id: Badge::Member,
        user: user,
        granted_by: Discourse.system_user,
        granted_at: Time.now,
      )
    end
    let!(:user_badge_like) do
      UserBadge.create(
        badge_id: Badge::FirstLike,
        user: user,
        granted_by: Discourse.system_user,
        granted_at: Time.now,
      )
    end

    it "displays badges in the expected order" do
      expect(user.featured_user_badges.map(&:badge_id)).to eq(
        [Badge::Member, Badge::FirstLike, Badge::BasicUser],
      )
    end
  end

  describe ".clear_global_notice_if_needed" do
    fab!(:user)
    fab!(:admin)
    let!(:inactive_user) { Fabricate(:user, active: false) }

    before do
      SiteSetting.has_login_hint = true
      SiteSetting.global_notice = "some notice"
    end

    it "doesn't clear the login hint when a regular user is saved" do
      user.save
      expect(SiteSetting.has_login_hint).to eq(true)
      expect(SiteSetting.global_notice).to eq("some notice")
    end

    it "doesn't clear the notice when a system user is saved" do
      Discourse.system_user.save
      expect(SiteSetting.has_login_hint).to eq(true)
      expect(SiteSetting.global_notice).to eq("some notice")
    end

    it "clears the notice when an active admin is saved" do
      admin.save
      expect(SiteSetting.has_login_hint).to eq(false)
      expect(SiteSetting.global_notice).to eq("")
    end

    it "does not clear the notice when an inactive admin is saved" do
      inactive_user.admin = true
      inactive_user.save
      expect(SiteSetting.has_login_hint).to eq(true)
      expect(SiteSetting.global_notice).to eq("some notice")
    end
  end

  describe ".human_users" do
    it "returns only users with a positive primary key" do
      Fabricate(:bot)
      user = Fabricate(:user)

      expect(User.human_users).to eq([user])
    end
  end

  describe ".not_staged" do
    let!(:user0) { Fabricate(:user, staged: true) }
    let!(:user1) { Fabricate(:user) }

    it "doesn't return staged users" do
      expect(User.not_staged).to_not include(user0)
      expect(User.not_staged).to include(user1)
    end
  end

  describe "#publish_notifications_state" do
    it "publishes the state stored in the database, not the one held in memory" do
      Fabricate(:notification, user:)
      in_memory = User.find(user.id)
      user.update!(seen_notification_id: Notification.maximum(:id))

      message =
        MessageBus
          .track_publish("/notification/#{user.id}") { in_memory.publish_notifications_state }
          .first

      expect(message.data).to include(
        seen_notification_id: user.seen_notification_id,
        unread_notifications: 0,
      )
    end

    it "counts and publishes under a per-user lock" do
      DistributedMutex
        .expects(:synchronize)
        .with("notifications_state_#{user.id}", validity: User::NOTIFICATIONS_STATE_LOCK_SECONDS)
        .yields

      messages =
        MessageBus.track_publish("/notification/#{user.id}") { user.publish_notifications_state }

      expect(messages.size).to eq(1)
    end

    it "still publishes when the lock cannot be taken" do
      DistributedMutex.stubs(:synchronize).raises(Discourse::ReadOnly)

      messages =
        MessageBus.track_publish("/notification/#{user.id}") { user.publish_notifications_state }

      expect(messages.size).to eq(1)
    end

    it "has the correct counts" do
      _notification = Fabricate(:notification, user: user)
      _notification2 = Fabricate(:notification, user: user, read: true)
      _notification3 =
        Fabricate(
          :notification,
          user: user,
          notification_type: Notification.types[:private_message],
        )
      _notification4 =
        Fabricate(
          :notification,
          user: user,
          notification_type: Notification.types[:bookmark_reminder],
        )

      message =
        MessageBus
          .track_publish("/notification/#{user.id}") { user.publish_notifications_state }
          .first

      expect(message.data[:unread_notifications]).to eq(1)
      expect(message.data[:unread_high_priority_notifications]).to eq(2)
    end

    it "does not publish to the /notification channel for users who have not been seen in > 30 days" do
      _notification = Fabricate(:notification, user: user)
      _notification2 = Fabricate(:notification, user: user, read: true)
      user.update(last_seen_at: 31.days.ago)

      message =
        MessageBus
          .track_publish("/notification/#{user.id}") { user.publish_notifications_state }
          .first

      expect(message).to eq(nil)
    end

    context "with sidebar based navigation menu" do
      before { SiteSetting.navigation_menu = "sidebar" }

      it "adds all_unread_notifications and grouped_unread_notifications to the payload" do
        user.update!(admin: true)
        Fabricate(:notification, user: user, notification_type: 1)
        Fabricate(
          :notification,
          notification_type: 15,
          high_priority: true,
          read: false,
          user: user,
        )
        Fabricate(
          :notification,
          user: user,
          notification_type: Notification.types[:private_message],
          read: false,
        )

        messages =
          MessageBus.track_publish("/notification/#{user.id}") { user.publish_notifications_state }

        expect(messages.size).to eq(1)

        message = messages.first

        expect(message.data[:all_unread_notifications_count]).to eq(3)
        expect(message.data[:grouped_unread_notifications]).to eq(
          { 1 => 1, 15 => 1, Notification.types[:private_message] => 1 },
        )
        expect(message.data[:new_personal_messages_notifications_count]).to eq(1)
      end
    end
  end

  describe "#silenced_till" do
    context "when the user is an anonymous shadow" do
      let(:main) { Fabricate(:user, silenced_till: 1.day.from_now) }
      let(:anon) { Fabricate(:anonymous) }

      before do
        SiteSetting.allow_anonymous_mode = true
        anon.anonymous_user_master.update(master_user_id: main.id)
      end

      it "delegates the value from the main user record" do
        expect(anon.silenced_till).to be_within(1.second).of(main.silenced_till)
      end

      it "returns nil when the master user has been destroyed" do
        main.destroy!
        anon.reload
        expect(anon.silenced_till).to be_nil
      end

      it "returns nil when the master user has been deleted without hooks" do
        User.where(id: main.id).delete_all
        anon.reload
        expect(anon.silenced_till).to be_nil
      end
    end
  end

  describe "silenced?" do
    it "is not silenced by default" do
      expect(Fabricate(:user)).not_to be_silenced
    end

    it "is not silenced with a date in the past" do
      expect(Fabricate(:user, silenced_till: 1.month.ago)).not_to be_silenced
    end

    it "is is silenced with a date in the future" do
      expect(Fabricate(:user, silenced_till: 1.month.from_now)).to be_silenced
    end

    context "with finders" do
      let!(:user0) { Fabricate(:user, silenced_till: 1.month.ago) }
      let!(:user1) { Fabricate(:user, silenced_till: 1.month.from_now) }

      it "doesn't return old silenced records" do
        expect(User.silenced).to_not include(user0)
        expect(User.silenced).to include(user1)
        expect(User.not_silenced).to include(user0)
        expect(User.not_silenced).to_not include(user1)
      end
    end
  end

  describe "#unread_notifications" do
    fab!(:user)
    before { User.max_unread_notifications = 3 }

    after { User.max_unread_notifications = nil }

    it "limits to MAX_UNREAD_NOTIFICATIONS" do
      4.times do
        Notification.create!(user_id: user.id, notification_type: 1, read: false, data: "{}")
      end

      expect(user.unread_notifications).to eq(3)
    end

    it "does not include high priority notifications" do
      Notification.create!(user_id: user.id, notification_type: 1, read: false, data: "{}")
      Notification.create!(
        user_id: user.id,
        notification_type: Notification.types[:private_message],
        read: false,
        data: "{}",
      )
      Notification.create!(
        user_id: user.id,
        notification_type: Notification.types[:bookmark_reminder],
        read: false,
        data: "{}",
      )

      expect(user.unread_notifications).to eq(1)
    end
  end

  describe "#unread_high_priority_notifications" do
    fab!(:user)

    it "only returns an unread count of PM and bookmark reminder notifications" do
      Notification.create!(user_id: user.id, notification_type: 1, read: false, data: "{}")
      Notification.create!(
        user_id: user.id,
        notification_type: Notification.types[:private_message],
        read: false,
        data: "{}",
      )
      Notification.create!(
        user_id: user.id,
        notification_type: Notification.types[:bookmark_reminder],
        topic: Fabricate(:topic),
        read: false,
        data: "{}",
      )

      expect(user.unread_high_priority_notifications).to eq(2)
    end
  end

  describe "#unstage!" do
    let!(:user) do
      Fabricate(
        :staged,
        email: "staged@account.com",
        active: true,
        username: "staged1",
        name: "Stage Name",
      )
    end

    it "preserves staged data when registration policy excludes the email" do
      notification = Fabricate(:notification, user: user)
      SiteSetting.blocked_email_domains = "account.com"

      events =
        DiscourseEvent.track_events do
          expect { user.unstage! }.to raise_error(ActiveRecord::RecordInvalid)
        end

      expect(user.reload.staged).to eq(true)
      expect(user.custom_fields[User::FROM_STAGED]).to be_nil
      expect(user.notifications).to include(notification)
      expect(events.map { |event| event[:event_name] }).not_to include(:user_unstaged)
    end

    it "allows promotion when the domain is allowed" do
      SiteSetting.allowed_email_domains = "account.com"

      user.unstage!

      expect(user.reload.staged).to eq(false)
    end

    it "correctly unstages a user" do
      user.unstage!
      expect(user.staged).to eq(false)
    end

    it "removes all previous notifications during unstaging" do
      Fabricate(:notification, user: user)
      Fabricate(:private_message_notification, user: user)
      expect(user.notifications.unread.count).to eq(2)

      user.unstage!
      user.reload
      expect(user.notifications.unread.count).to eq(0)
      expect(user.staged).to eq(false)
    end

    it "treats an inactive account as unverified despite earlier visits and confirmations" do
      user.update!(active: false, last_seen_at: 1.year.ago)
      Fabricate(:email_token, user:, confirmed: true)

      user.unstage!

      expect(user.reload).to be_unverified_registration
    end

    it "keeps the email of an active account confirmed" do
      Fabricate(:email_token, user:, confirmed: true)

      user.unstage!

      expect(user.reload).to be_email_confirmed
    end

    it "triggers an event" do
      event = DiscourseEvent.track(:user_unstaged) { user.unstage! }
      expect(event).to be_present
      expect(event[:params].first).to eq(user)
    end
  end

  describe "#update!" do
    fab!(:registrant, :inactive_user)

    it "removes unverified credentials when activating the account" do
      Fabricate(:user_associated_account, user: registrant, provider_name: "github")

      registrant.update!(active: true)

      expect(registrant).not_to have_password
      expect(registrant.user_associated_accounts).to be_empty
    end

    it "keeps a password set while activating the account" do
      registrant.update!(active: true, password: "a-brand-new-password")

      expect(registrant.reload.confirm_password?("a-brand-new-password")).to eq(true)
    end
  end

  describe "#activate" do
    let!(:inactive) { Fabricate(:user, active: false) }

    it "confirms email token and activates user" do
      inactive.activate
      inactive.reload
      expect(inactive.email_confirmed?).to eq(true)
      expect(inactive.active).to eq(true)
    end

    it "works without needing to reload the model" do
      inactive.activate
      expect(inactive.email_confirmed?).to eq(true)
      expect(inactive.active).to eq(true)
    end

    it "activates user even if email token is already confirmed" do
      token = inactive.email_tokens.find_by(email: inactive.email)
      token.update_column(:confirmed, true)
      inactive.activate
      expect(inactive.active).to eq(true)
    end
  end

  describe "#auto_approved?" do
    fab!(:user) { Fabricate(:user, approved: true, approved_by: Discourse.system_user) }

    it "is true when the system user or nobody is recorded as the approver" do
      expect(user).to be_auto_approved

      user.update!(approved_by: nil)
      expect(user).to be_auto_approved
    end

    it "is false when a staff member approved the user" do
      user.update!(approved_by: Fabricate(:admin))
      expect(user).not_to be_auto_approved
    end
  end

  describe "#revoke_approval!" do
    fab!(:admin)
    fab!(:user) { Fabricate(:user, approved: true, approved_by: admin, approved_at: 1.day.ago) }

    it "clears the approval and its audit fields" do
      user.revoke_approval!
      user.reload

      expect(user).not_to be_approved
      expect(user.approved_by).to be_nil
      expect(user.approved_at).to be_nil
    end
  end

  def filter_by(method)
    username = "someuniqueusername"
    user.update!(username: username)

    username2 = "awesomeusername"
    user2 = Fabricate(:user, username: username2)

    expect(User.public_send(method, username)).to eq([user])

    expect(User.public_send(method, "UNiQuE")).to eq([user])

    expect(User.public_send(method, [username, username2])).to contain_exactly(user, user2)

    expect(User.public_send(method, %w[UNiQuE sOME])).to contain_exactly(user, user2)
  end

  describe "#filter_by_username" do
    it "filters by username" do
      filter_by(:filter_by_username)
    end

    it "matches comma separated terms literally instead of as a regular expression" do
      other_user = Fabricate(:user, username: "filter_term_b")
      user.update!(username: "filter_term_a")

      expect(User.filter_by_username(%w[filter_term_.])).to be_empty
      expect(User.filter_by_username(%w[( filter_term_b])).to eq([other_user])
      expect(User.filter_by_username(%w[filter_term_a filter_term_b])).to contain_exactly(
        user,
        other_user,
      )
    end

    it "ignores blank terms" do
      user.update!(username: "filter_term_a")

      expect(User.filter_by_username(["", "filter_term_a", nil])).to eq([user])
    end

    it "rejects more than 50 terms" do
      expect { User.filter_by_username(Array.new(51) { |i| "filter_term_#{i}" }) }.to raise_error(
        Discourse::InvalidParameters,
      )
    end
  end

  describe "#filter_by_username_or_email" do
    it "filters by email" do
      email = "veryspecialtest@discourse.org"
      user.update!(email: email)

      expect(User.filter_by_username_or_email(email)).to eq([user])

      expect(User.filter_by_username_or_email("veryspeCiaLtest")).to eq([user])
    end

    it "filters by username" do
      filter_by(:filter_by_username_or_email)
    end

    it "matches comma separated terms literally instead of as a regular expression" do
      other_user = Fabricate(:user, username: "filter_term_b")
      user.update!(username: "filter_term_a")

      expect(User.filter_by_username_or_email(%w[filter_term_.])).to be_empty
      expect(User.filter_by_username_or_email(%w[( filter_term_b])).to eq([other_user])
      expect(User.filter_by_username_or_email(%w[filter_term_a filter_term_b])).to contain_exactly(
        user,
        other_user,
      )
    end

    it "matches email terms exactly" do
      user.update!(email: "filter@example.com")
      Fabricate(:user, email: "not_filter@example.com")

      expect(User.filter_by_username_or_email(%w[filter@example.com])).to eq([user])
    end

    it "rejects more than 50 terms" do
      expect {
        User.filter_by_username_or_email(Array.new(51) { |i| "filter_term_#{i}" })
      }.to raise_error(Discourse::InvalidParameters)
    end
  end

  describe "#secondary_emails" do
    fab!(:user)

    it "only contains secondary emails" do
      expect(user.user_emails.secondary).to eq([])

      secondary_email = Fabricate(:secondary_email, user: user)

      expect(user.user_emails.secondary).to contain_exactly(secondary_email)
    end
  end

  describe "#email=" do
    let(:new_email) { "newprimary@example.com" }

    it "sets the primary email" do
      user.update!(email: new_email)
      expect(User.find(user.id).email).to eq(new_email)
    end

    it "only saves when save called" do
      old_email = user.email
      user.email = new_email
      expect(User.find(user.id).email).to eq(old_email)
      user.save!
      expect(User.find(user.id).email).to eq(new_email)
    end

    it "automatically removes matching secondary emails" do
      secondary_email_record = Fabricate(:secondary_email, user: user)
      user.reload
      expect(user.secondary_emails.count).to eq(1)
      user.email = secondary_email_record.email
      user.save!

      expect(User.find(user.id).email).to eq(secondary_email_record.email)
      expect(user.secondary_emails.count).to eq(0)
    end

    it "returns error if email is nil" do
      user.email = nil
      expect { user.save! }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe "set_random_avatar" do
    it "sets a random avatar when selectable avatars is enabled" do
      avatar1 = Fabricate(:upload)
      avatar2 = Fabricate(:upload)
      SiteSetting.selectable_avatars = [avatar1, avatar2]
      SiteSetting.selectable_avatars_mode = "no_one"

      user = Fabricate(:user)

      expect([avatar1.id, avatar2.id]).to include(user.uploaded_avatar_id)
      expect(user.user_avatar.custom_upload_id).to be_nil
      expect(UploadReference.where(target: user, upload_id: user.uploaded_avatar_id)).to exist
    end

    it "does not set a random avatar when selectable avatar assignment on signup is disabled" do
      SiteSetting.selectable_avatars = [Fabricate(:upload), Fabricate(:upload)]
      SiteSetting.selectable_avatars_mode = "everyone"
      SiteSetting.selectable_avatars_random_on_signup = false

      user = Fabricate(:user)

      expect(user.uploaded_avatar_id).to be_nil
    end
  end

  describe "ensure_consistency!" do
    it "cleans up dangling avatars" do
      upload = Fabricate(:upload)
      user = Fabricate(:user, uploaded_avatar_id: upload.id)

      upload.destroy!
      user.reload
      expect(user.uploaded_avatar_id).to eq(nil)

      user.update_columns(uploaded_avatar_id: upload.id)

      User.ensure_consistency!

      user.reload
      expect(user.uploaded_avatar_id).to eq(nil)
    end
  end

  describe "#match_primary_group_changes" do
    let(:group_a) { Fabricate(:group, title: "A", users: [user]) }
    let(:group_b) { Fabricate(:group, title: "B", users: [user]) }

    it "updates user's title only when it is blank or matches the previous primary group" do
      expect { user.update(primary_group: group_a) }.to change { user.reload.title }.from(nil).to(
        "A",
      )
      expect { user.update(primary_group: group_b) }.to change { user.reload.title }.from("A").to(
        "B",
      )

      user.update(title: "Different")
      expect { user.update(primary_group: group_a) }.to_not change { user.reload.title }
    end

    it "updates the flair group to match primary group changes" do
      expect { user.update(primary_group: group_a) }.to change { user.reload.flair_group }.from(
        nil,
      ).to(group_a)
      expect { user.update(primary_group: group_b) }.to change { user.reload.flair_group }.from(
        group_a,
      ).to(group_b)

      user.update(flair_group: group_a)
      expect { user.update(primary_group: group_a) }.to_not change { user.reload.flair_group }
    end
  end

  describe "#title=" do
    fab!(:badge) { Badge.find_by(name: "Welcome") }

    it "sets granted_title_badge_id correctly" do
      BadgeGranter.grant(badge, user)

      user.update!(title: badge.name)
      expect(user.user_profile.reload.granted_title_badge_id).to be_nil

      user.update!(title: "Custom")
      expect(user.user_profile.reload.granted_title_badge_id).to be_nil

      badge.update!(allow_title: true)
      user.badges.reload
      user.update!(title: badge.name)
      expect(user.user_profile.reload.granted_title_badge_id).to eq(badge.id)

      user.update!(title: nil)
      expect(user.user_profile.granted_title_badge_id).to be_nil
    end

    context "when a custom badge name has been set and it matches the title" do
      let(:customized_badge_name) { "Merit Badge" }

      before do
        TranslationOverride.upsert!(I18n.locale, Badge.i18n_key(badge.name), customized_badge_name)
      end

      it "sets granted_title_badge_id correctly" do
        BadgeGranter.grant(badge, user)

        badge.update!(allow_title: true)
        user.update!(title: customized_badge_name)
        expect(user.user_profile.reload.granted_title_badge_id).to eq(badge.id)
      end
    end
  end

  describe "#next_best_title" do
    fab!(:group_a) { Fabricate(:group, title: "Group A") }
    fab!(:group_b) { Fabricate(:group, title: "Group B") }
    fab!(:group_c) { Fabricate(:group, title: "Group C") }
    fab!(:badge) { Fabricate(:badge, name: "Badge", allow_title: true) }

    it "only includes groups with title" do
      group_a.add(user)
      expect(user.next_best_title).to eq("Group A")

      group_a.update!(title: nil)
      expect(user.next_best_title).to eq(nil)
    end

    it "only includes badges that allow to be set as title" do
      BadgeGranter.grant(badge, user)
      expect(user.next_best_title).to eq("Badge")

      badge.update!(allow_title: false)
      expect(user.next_best_title).to eq(nil)
    end

    it "picks the next best title in the order: user's primary group, primary group, groups, and badges" do
      group_a.add(user)
      group_b.add(user)
      group_c.add(user)
      BadgeGranter.grant(badge, user)

      group_a.update!(primary_group: true)
      group_b.update!(primary_group: true)
      user.update!(primary_group_id: group_a.id)
      expect(user.next_best_title).to eq("Group A")

      user.update!(primary_group_id: group_b.id)
      expect(user.next_best_title).to eq("Group B")

      group_b.remove(user)
      expect(user.next_best_title).to eq("Group A")

      group_a.remove(user)
      expect(user.next_best_title).to eq("Group C")

      group_c.remove(user)
      expect(user.next_best_title).to eq("Badge")

      BadgeGranter.revoke(UserBadge.find_by(user_id: user.id, badge_id: badge.id))
      expect(user.next_best_title).to eq(nil)
    end
  end

  describe ".username_site_setting_names" do
    fab!(:helpdesk) { Fabricate(:user, username: "Helpdesk") }

    it "returns the username settings that hold the username, ignoring case" do
      SiteSetting.site_contact_username = helpdesk.username
      SiteSetting.embed_by_username = helpdesk.username
      SiteSetting.title = helpdesk.username

      expect(User.username_site_setting_names("helpdesk")).to contain_exactly(
        :site_contact_username,
        :embed_by_username,
      )
    end

    it "skips shadowed settings" do
      SiteSetting.site_contact_username = helpdesk.username
      SiteSetting.shadowed_settings << :site_contact_username

      expect(User.username_site_setting_names(helpdesk.username)).to be_empty
    ensure
      SiteSetting.shadowed_settings.delete(:site_contact_username)
    end
  end

  describe "username site settings" do
    fab!(:contact_user, :moderator)

    before do
      SiteSetting.site_contact_username = contact_user.username
      SiteSetting.embed_by_username = contact_user.username
    end

    it "follows a rename so a new account cannot claim the old username's settings" do
      old_username = contact_user.username

      UsernameChanger.change(contact_user, "support_team")
      Fabricate(:user, username: old_username)

      expect([SiteSetting.site_contact_username, SiteSetting.embed_by_username]).to eq(
        %w[support_team support_team],
      )
      expect(Discourse.site_contact_user).to eq(contact_user)
    end

    it "clears the settings when the user is deleted" do
      UserDestroyer.new(Discourse.system_user).destroy(contact_user)

      expect([SiteSetting.site_contact_username, SiteSetting.embed_by_username]).to eq(["", ""])
    end
  end

  describe "check_site_contact_username" do
    before { SiteSetting.site_contact_username = contact_user.username }

    context "when admin" do
      let(:contact_user) { Fabricate(:admin) }

      it "clears site_contact_username site setting when admin privilege is revoked" do
        contact_user.revoke_admin!
        expect(SiteSetting.site_contact_username).to eq(
          SiteSetting.defaults[:site_contact_username],
        )
      end
    end

    context "when moderator" do
      let(:contact_user) { Fabricate(:moderator) }

      it "clears site_contact_username site setting when moderator privilege is revoked" do
        contact_user.revoke_moderation!
        expect(SiteSetting.site_contact_username).to eq(
          SiteSetting.defaults[:site_contact_username],
        )
      end
    end

    context "when admin and moderator" do
      let(:contact_user) { Fabricate(:moderator, admin: true) }

      it "does not change site_contact_username site setting when admin privilege is revoked" do
        contact_user.revoke_admin!
        expect(SiteSetting.site_contact_username).to eq(contact_user.username)
      end

      it "does not change site_contact_username site setting when moderator privilege is revoked" do
        contact_user.revoke_moderation!
        expect(SiteSetting.site_contact_username).to eq(contact_user.username)
      end

      it "clears site_contact_username site setting when staff privileges are revoked" do
        contact_user.revoke_admin!
        contact_user.revoke_moderation!
        expect(SiteSetting.site_contact_username).to eq(
          SiteSetting.defaults[:site_contact_username],
        )
      end
    end
  end

  describe "#destroy!" do
    it "destroys an unsaved user without attempting an ownership handoff" do
      user = Fabricate.build(:user)

      user.destroy!

      expect(user).to be_destroyed
    end

    it "transfers owned ACLs after removing the user record" do
      user = Fabricate(:user)
      admin = Fabricate(:admin)
      owner_acl = Fabricate(:access_control_list_with_users, permission: "owner", users: [user])

      queries = track_sql_queries { user.destroy! }

      expect(user).to be_destroyed
      expect(owner_acl.reload.allowed_user_ids).to eq([admin.id])
      deletion_index = queries.index { |query| query.match?(/DELETE FROM "users"/) }
      transfer_index = queries.index { |query| query.match?(/UPDATE "access_control_lists"/) }
      expect(deletion_index).to be < transfer_index
    end

    it "rolls back ownership and its audit entry when a later destruction callback fails" do
      user = Fabricate(:user)
      Fabricate(:admin)
      owner_acl = Fabricate(:access_control_list_with_users, permission: "owner", users: [user])
      user.stubs(:clear_acls).raises(ActiveRecord::RecordNotDestroyed)
      audit_count =
        UserHistory.where(action: UserHistory.actions[:assume_access_control_ownership]).count

      expect { user.destroy! }.to raise_error(ActiveRecord::RecordNotDestroyed)

      expect(User.exists?(user.id)).to eq(true)
      expect(owner_acl.reload.allowed_user_ids).to eq([user.id])
      expect(
        UserHistory.where(action: UserHistory.actions[:assume_access_control_ownership]).count,
      ).to eq(audit_count)
    end

    it "preserves the user and ownership if the assumption cannot be audited" do
      user = Fabricate(:user)
      Fabricate(:admin)
      owner_acl = Fabricate(:access_control_list_with_users, permission: "owner", users: [user])
      StaffActionLogger
        .any_instance
        .stubs(:log_assume_access_control_ownership)
        .raises(ActiveRecord::RecordInvalid)

      expect { user.destroy! }.to raise_error(ActiveRecord::RecordInvalid)

      expect(User.exists?(user.id)).to eq(true)
      expect(owner_acl.reload.allowed_user_ids).to eq([user.id])
    end

    it "clears up associated data on destroy!" do
      user = Fabricate(:user)
      post = Fabricate(:post)

      PostActionCreator.like(user, post)
      PostActionDestroyer.destroy(user, post, :like)

      UserAction.create!(user_id: user.id, action_type: UserAction::LIKE)
      UserAction.create!(user_id: -1, action_type: UserAction::LIKE, target_user_id: user.id)
      UserAction.create!(user_id: -1, action_type: UserAction::LIKE, acting_user_id: user.id)
      Developer.create!(user_id: user.id)

      user.reload

      user.destroy!

      expect(UserAction.where(user_id: user.id).length).to eq(0)
      expect(UserAction.where(target_user_id: user.id).length).to eq(0)
      expect(UserAction.where(acting_user_id: user.id).length).to eq(0)
      expect(PostAction.with_deleted.where(user_id: user.id).length).to eq(0)
      expect(Developer.where(user_id: user.id).length).to eq(0)
    end
  end

  describe "#human?" do
    it "returns true for a regular user" do
      expect(Fabricate(:user)).to be_human
    end

    it "returns false for the system user" do
      expect(Discourse.system_user).not_to be_human
    end
  end

  describe "Unicode username" do
    before { SiteSetting.unicode_usernames = true }

    let(:user) { Fabricate(:user, username: "Lo\u0308we") } # NFD

    it "normalizes usernames" do
      expect(user.username).to eq("L\u00F6we") # NFC
      expect(user.username_lower).to eq("l\u00F6we") # NFC
    end

    describe ".username_exists?" do
      it "normalizes username before executing query" do
        expect(User.username_exists?(user.username)).to eq(true)
        expect(User.username_exists?("Lo\u0308we")).to eq(true) # NFD
        expect(User.username_exists?("L\u00F6we")).to eq(true) # NFC
        expect(User.username_exists?("LO\u0308WE")).to eq(true) # NFD
        expect(User.username_exists?("l\u00D6wE")).to eq(true) # NFC
        expect(User.username_exists?("foo")).to eq(false)
      end
    end

    describe ".system_avatar_template" do
      context "with external system avatars enabled" do
        before do
          SiteSetting.external_system_avatars_url =
            "/letter_avatar_proxy/v4/letter/{first_letter}/{color}/{size}.png"
        end

        it "uses the normalized username" do
          expect(User.system_avatar_template("Lo\u0308we")).to match(
            %r|/letter_avatar_proxy/v\d/letter/l/71e660/{size}.png|,
          )
          expect(User.system_avatar_template("L\u00F6wE")).to match(
            %r|/letter_avatar_proxy/v\d/letter/l/71e660/{size}.png|,
          )
        end

        it "uses the first grapheme cluster and URL encodes it" do
          expect(User.system_avatar_template("बहुत")).to match(
            %r|/letter_avatar_proxy/v\d/letter/%E0%A4%AC/ea5d25/{size}.png|,
          )
        end

        it "substitutes {username} with the URL encoded username" do
          SiteSetting.external_system_avatars_url = "https://{hostname}/{username}.png"
          expect(User.system_avatar_template("बहुत")).to eq(
            "https://#{Discourse.current_hostname}/%E0%A4%AC%E0%A4%B9%E0%A5%81%E0%A4%A4.png",
          )
        end

        it "does not resolve hostname when template omits {hostname}" do
          allow(Discourse).to receive(:current_hostname).and_call_original

          expect(User.system_avatar_template("falco")).to match(
            %r|/letter_avatar_proxy/v\d/letter/f/[0-9a-f]{6}/\{size\}\.png|,
          )
          expect(Discourse).not_to have_received(:current_hostname)
        end

        it "handles single-character and multi-codepoint grapheme clusters" do
          expect(User.system_avatar_template("a")).to match(
            %r|/letter_avatar_proxy/v\d/letter/a/[0-9a-f]{6}/\{size\}\.png|,
          )
          zwj_cluster = "👨‍👩‍👧‍👦abc"
          expect(User.system_avatar_template(zwj_cluster)).to include(
            "/letter/#{UrlHelper.encode_component(zwj_cluster.grapheme_clusters.first)}/",
          )
        end
      end
    end
  end

  describe "Second-factor authenticators" do
    describe "#totps" do
      it "only includes enabled totp 2FA" do
        enabled_totp_2fa =
          Fabricate(:user_second_factor_totp, user: user, name: "Enabled TOTP", enabled: true)
        _disabled_totp_2fa =
          Fabricate(:user_second_factor_totp, user: user, name: "Disabled TOTP", enabled: false)

        expect(user.totps.map(&:id)).to eq([enabled_totp_2fa.id])
      end
    end

    describe "#security_keys" do
      it "only includes enabled security_key 2FA" do
        enabled_security_key_2fa =
          Fabricate(
            :user_security_key_with_random_credential,
            user: user,
            name: "Enabled YubiKey",
            enabled: true,
          )
        _disabled_security_key_2fa =
          Fabricate(
            :user_security_key_with_random_credential,
            user: user,
            name: "Disabled YubiKey",
            enabled: false,
          )

        expect(user.security_keys.map(&:id)).to eq([enabled_security_key_2fa.id])
      end
    end
  end

  describe "Secure identifier for a user which is a string other than the ID used to identify the user in some cases e.g. security keys" do
    describe "#create_or_fetch_secure_identifier" do
      context "if the user already has a secure identifier" do
        let(:sec_ident) { SecureRandom.hex(20) }

        before { user.update(secure_identifier: sec_ident) }

        it "returns the identifier" do
          expect(user.create_or_fetch_secure_identifier).to eq(sec_ident)
        end
      end

      context "if the user already does not have a secure identifier" do
        it "creates one" do
          expect(user.secure_identifier).to eq(nil)
          user.create_or_fetch_secure_identifier
          expect(user.reload.secure_identifier).not_to eq(nil)
        end
      end
    end
  end

  describe "Granting admin or moderator status" do
    context "when granting admin status" do
      context "when there is a reviewable" do
        fab!(:user, :reviewable_user)

        context "when the user isn’t approved yet" do
          it "approves the associated reviewable" do
            expect { user.target.grant_admin! }.to change { user.reload.dup }.to be_approved
          end
        end

        context "when the user is already approved" do
          before { user.perform(Discourse.system_user, :approve_user) }

          it "does nothing" do
            expect { user.target.grant_admin! }.not_to change { user.reload.approved? }
          end
        end
      end

      context "when there is no reviewable" do
        let(:user) { Fabricate(:user, approved: false) }

        it "approves the user" do
          expect { user.grant_admin! }.to change { user.reload.approved }.to true
        end
      end
    end

    context "when granting moderator status" do
      context "when there is a reviewable" do
        let(:user) { Fabricate(:reviewable_user) }

        it "approves the associated reviewable" do
          expect { user.target.grant_moderation! }.to change { user.reload.dup }.to be_approved
        end
      end
    end
  end

  describe "#recent_time_read" do
    fab!(:user)
    fab!(:user2, :user)

    before_all do
      UserVisit.create(
        user_id: user.id,
        visited_at: 1.minute.ago,
        posts_read: 1,
        mobile: false,
        time_read: 10,
      )
      UserVisit.create(
        user_id: user.id,
        visited_at: 2.days.ago,
        posts_read: 1,
        mobile: false,
        time_read: 20,
      )
      UserVisit.create(
        user_id: user.id,
        visited_at: 1.week.ago,
        posts_read: 1,
        mobile: false,
        time_read: 30,
      )
      UserVisit.create(
        user_id: user.id,
        visited_at: 1.year.ago,
        posts_read: 1,
        mobile: false,
        time_read: 40,
      ) # Old, should be ignored
      UserVisit.create(
        user_id: user2.id,
        visited_at: 1.minute.ago,
        posts_read: 1,
        mobile: false,
        time_read: 50,
      )
    end

    it "calculates correctly" do
      expect(user.recent_time_read).to eq(60)
      expect(user2.recent_time_read).to eq(50)
    end

    it "preloads correctly" do
      User.preload_recent_time_read([user, user2])

      expect(user.instance_variable_get(:@recent_time_read)).to eq(60)
      expect(user2.instance_variable_get(:@recent_time_read)).to eq(50)

      expect(user.recent_time_read).to eq(60)
      expect(user2.recent_time_read).to eq(50)
    end
  end

  def reset_last_seen_cache!(user)
    Discourse.redis.del("user:#{user.id}:#{Time.zone.now.to_date}")
  end

  describe ".encoded_username" do
    it "doesn't encoded ASCII usernames" do
      user = Fabricate(:user, username: "John")
      expect(user.encoded_username).to eq("John")
      expect(user.encoded_username(lower: true)).to eq("john")
    end

    it "encodes Unicode characters" do
      SiteSetting.unicode_usernames = true
      user = Fabricate(:user, username: "Löwe")
      expect(user.encoded_username).to eq("L%C3%B6we")
      expect(user.encoded_username(lower: true)).to eq("l%C3%B6we")
    end
  end

  describe "#update_ip_address!" do
    let!(:plugin) { Plugin::Instance.new }
    let!(:modifier) { :user_can_update_ip_address }
    let!(:deny_block) { Proc.new { false } }
    let!(:allow_block) { Proc.new { true } }

    it "updates ip_address correctly" do
      expect do user.update_ip_address!("127.0.0.1") end.to change {
        user.reload.ip_address.to_s
      }.to("127.0.0.1")

      expect do user.update_ip_address!("127.0.0.1") end.to_not change { user.reload.ip_address }
    end

    it "allows plugins to control updating ip_address" do
      DiscoursePluginRegistry.register_modifier(plugin, modifier, &deny_block)
      expect do user.update_ip_address!("127.0.0.1") end.to_not change { user.reload.ip_address }

      DiscoursePluginRegistry.register_modifier(plugin, modifier, &allow_block)
      expect do user.update_ip_address!("127.0.0.1") end.to change {
        user.reload.ip_address.to_s
      }.to("127.0.0.1")
    ensure
      DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &deny_block)
      DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &allow_block)
    end

    describe "keeping old ip address" do
      before { SiteSetting.keep_old_ip_address_count = 2 }

      it "tracks old user record correctly" do
        expect do user.update_ip_address!("127.0.0.1") end.to change {
          UserIpAddressHistory.where(user_id: user.id).count
        }.by(1)

        freeze_time 10.minutes.from_now

        expect do user.update_ip_address!("0.0.0.0") end.to change {
          UserIpAddressHistory.where(user_id: user.id).count
        }.by(1)

        freeze_time 11.minutes.from_now

        expect do user.update_ip_address!("127.0.0.1") end.to_not change {
          UserIpAddressHistory.where(user_id: user.id).count
        }

        expect(
          UserIpAddressHistory.find_by(user_id: user.id, ip_address: "127.0.0.1").updated_at,
        ).to eq_time(Time.zone.now)

        freeze_time 12.minutes.from_now

        expect do user.update_ip_address!("0.0.0.1") end.not_to change {
          UserIpAddressHistory.where(user_id: user.id).count
        }

        expect(UserIpAddressHistory.where(user_id: user.id).pluck(:ip_address).map(&:to_s)).to eq(
          %w[127.0.0.1 0.0.0.1],
        )
      end
    end
  end

  describe "#do_not_disturb?" do
    it "is true when a dnd timing is present for the current time" do
      Fabricate(
        :do_not_disturb_timing,
        user: user,
        starts_at: Time.zone.now,
        ends_at: 1.day.from_now,
      )
      expect(user.do_not_disturb?).to eq(true)
    end

    it "is false when no dnd timing is present for the current time" do
      Fabricate(:do_not_disturb_timing, user:, starts_at: 2.days.ago, ends_at: 1.minute.ago)
      expect(user.do_not_disturb?).to eq(false)
    end
  end

  describe "#invited_by" do
    it "returns even if invites was trashed" do
      invite = Fabricate(:invite, invited_by: Fabricate(:user))
      Fabricate(:invited_user, invite: invite, user: user, redeemed_at: Time.now)
      invite.trash!

      expect(user.invited_by).to eq(invite.invited_by)
    end

    it "does not return invites that are not redeemed yet" do
      invite = Fabricate(:invite, invited_by: Fabricate(:user))
      Fabricate(:invited_user, invite: invite, user: user, redeemed_at: nil)
      invite.trash!

      expect(user.invited_by).to eq(nil)
    end

    it "excludes invites redeemed after user creation" do
      invite = Fabricate(:invite, invited_by: Fabricate(:user))
      Fabricate(:invited_user, invite: invite, user:, redeemed_at: user.created_at + 6.seconds)

      expect(user.invited_by).to eq(nil)
    end
  end

  describe "#username_equals_to?" do
    it "returns true for equal usernames" do
      user = Fabricate(:user, username: "john")
      result = user.username_equals_to?("john")

      expect(result).to be(true)
    end

    it "returns false for different usernames" do
      user = Fabricate(:user, username: "john")
      result = user.username_equals_to?("bill")

      expect(result).to be(false)
    end

    it "considers usernames that are different only in case as equal" do
      user = Fabricate(:user, username: "john")
      result = user.username_equals_to?("JoHN")

      expect(result).to be(true)
    end

    it "considers usernames that are equal after unicode normalization as equal" do
      SiteSetting.unicode_usernames = true

      raw = "Lo\u0308we" # Löwe, u0308 stands for ¨, so o\u0308 adds up to ö
      normalized = "l\u00F6we" # Löwe normilized, \u00F6 stands for ö
      user = Fabricate(:user, username: normalized)
      result = user.username_equals_to?(raw)

      expect(result).to be(true)
    end
  end

  describe ".whisperers" do
    subject(:whisperers) { User.whisperers.where(id: candidates) }

    fab!(:group)
    fab!(:admin)
    fab!(:moderator)
    fab!(:member, :user)
    fab!(:regular_user, :user)

    let(:candidates) { [admin, moderator, member, regular_user] }

    before { group.add(member) }

    context "when a group can whisper" do
      before { SiteSetting.whispers_allowed_groups = group.id.to_s }

      it "returns administrators and members of the whisper groups" do
        expect(whisperers).to contain_exactly(admin, member)
      end

      it "returns the users who are whisperers" do
        expect(whisperers).to match_array(candidates.select(&:whisperer?))
      end
    end

    context "when no group can whisper" do
      before { SiteSetting.whispers_allowed_groups = "" }

      it "returns no user" do
        expect(whisperers).to be_empty
      end

      it "returns the users who are whisperers" do
        expect(whisperers).to match_array(candidates.select(&:whisperer?))
      end
    end
  end

  describe "#whisperer?" do
    fab!(:group)

    it "returns true for an admin user" do
      SiteSetting.whispers_allowed_groups = "#{group.id}"

      admin = Fabricate.create(:admin)
      expect(admin.whisperer?).to eq(true)
    end

    it "returns false for an admin user when whispers are not enabled" do
      admin = Fabricate.create(:admin)
      expect(admin.whisperer?).to eq(false)
    end

    context "when primary_group_id is set without matching group membership" do
      fab!(:user)

      before do
        SiteSetting.whispers_allowed_groups = group.id.to_s
        user.update_column(:primary_group_id, group.id)
      end

      it "does not grant whisper access" do
        expect(user).not_to be_a_whisperer
      end
    end

    it "returns true for user belonging to whisperers groups" do
      whisperer = Fabricate(:user)
      user = Fabricate(:user)
      SiteSetting.whispers_allowed_groups = "#{group.id}"

      expect(whisperer.whisperer?).to eq(false)
      expect(user.whisperer?).to eq(false)

      group.add(whisperer)

      expect(whisperer.reload.whisperer?).to eq(true)
      expect(user.whisperer?).to eq(false)
    end

    it "returns false if no whispers groups exist" do
      expect(user.whisperer?).to eq(false)
    end

    it "looks up whisper group membership once" do
      SiteSetting.whispers_allowed_groups = "#{group.id}"
      user.whisperer?

      expect(track_sql_queries { user.whisperer? }).to be_empty
    end
  end

  describe "#grouped_unread_notifications" do
    it "returns a map of types to their unread count" do
      Fabricate(:notification, user: user, notification_type: 1, high_priority: true, read: true)
      Fabricate(:notification, user: user, notification_type: 1, high_priority: true, read: false)
      Fabricate(:notification, user: user, notification_type: 1, high_priority: false, read: true)
      Fabricate(:notification, user: user, notification_type: 1, high_priority: false, read: false)

      Fabricate(
        :notification,
        user: user,
        notification_type: 2,
        high_priority: true,
        read: false,
        topic: nil,
      )

      Fabricate(
        :notification,
        user: user,
        notification_type: 3,
        high_priority: true,
        read: false,
      ).tap { |n| n.topic.trash!(Fabricate(:admin)) }

      Fabricate(:notification, user: user, notification_type: 3, high_priority: false, read: true)

      # notification for another user. it shouldn't be included
      Fabricate(:notification, notification_type: 4, high_priority: true, read: false)

      expect(user.grouped_unread_notifications).to eq({ 1 => 2, 2 => 1 })
    end
  end

  describe "#all_unread_notifications_count" do
    it "returns count of unseen and unread high priority and normal priority notifications" do
      Fabricate(:notification, user: user, high_priority: true, read: false)
      n2 = Fabricate(:notification, user: user, high_priority: false, read: false)
      expect(user.all_unread_notifications_count).to eq(2)

      n2.update!(read: true)
      user.reload

      expect(user.all_unread_notifications_count).to eq(1)

      user.update!(seen_notification_id: n2.id)
      user.reload

      expect(user.all_unread_notifications_count).to eq(0)

      n3 = Fabricate(:notification, user: user)
      user.reload

      expect(user.all_unread_notifications_count).to eq(1)

      n3.topic.trash!(Fabricate(:admin))
      user.reload

      expect(user.all_unread_notifications_count).to eq(0)
    end
  end

  describe "#bump_last_seen_reviewable!" do
    it "doesn't error if there are no reviewables" do
      Reviewable.destroy_all
      user.bump_last_seen_reviewable!
      expect(user.last_seen_reviewable_id).to eq(nil)
    end

    it "picks the reviewable of the largest id" do
      user.update!(admin: true)
      Fabricate(:reviewable, created_at: 3.minutes.ago, updated_at: 3.minutes.ago, score: 100)
      reviewable2 =
        Fabricate(:reviewable, created_at: 30.minutes.ago, updated_at: 30.minutes.ago, score: 10)
      user.bump_last_seen_reviewable!
      expect(user.last_seen_reviewable_id).to eq(reviewable2.id)
    end

    it "stays at the maximum reviewable if there are no new reviewables" do
      user.update!(admin: true)
      reviewable = Fabricate(:reviewable)
      user.bump_last_seen_reviewable!
      expect(user.last_seen_reviewable_id).to eq(reviewable.id)
      user.bump_last_seen_reviewable!
      expect(user.last_seen_reviewable_id).to eq(reviewable.id)
    end

    it "respects reviewables security" do
      admin = Fabricate(:admin)
      moderator = Fabricate(:moderator)
      group = Fabricate(:group)
      user.update!(groups: [group])
      SiteSetting.enable_category_group_moderation = true

      category = Fabricate(:category)
      Fabricate(:category_moderation_group, category:, group:)
      group_reviewable = Fabricate(:reviewable, reviewable_by_moderator: false, category:)
      mod_reviewable = Fabricate(:reviewable, reviewable_by_moderator: true)
      admin_reviewable = Fabricate(:reviewable, reviewable_by_moderator: false)

      [admin, moderator, user].each(&:bump_last_seen_reviewable!)

      expect(admin.last_seen_reviewable_id).to eq(admin_reviewable.id)
      expect(moderator.last_seen_reviewable_id).to eq(mod_reviewable.id)
      expect(user.last_seen_reviewable_id).to eq(group_reviewable.id)
    end

    it "publishes a message to the user's /reviewable_counts message bus channel" do
      user.update!(admin: true)
      Fabricate(:reviewable)
      messages = MessageBus.track_publish { user.bump_last_seen_reviewable! }
      expect(messages.size).to eq(1)
      expect(messages.first).to have_attributes(
        channel: "/reviewable_counts/#{user.id}",
        user_ids: [user.id],
        data: {
          unseen_reviewable_count: 0,
          reviewable_count: 1,
        },
      )
    end
  end

  describe "#bump_last_seen_notification!" do
    it "never moves the marker backward when another request already moved it further" do
      notification = Fabricate(:notification, user:)
      in_memory = User.find(user.id)
      user.update!(seen_notification_id: notification.id + 1)

      in_memory.bump_last_seen_notification!

      expect(user.reload.seen_notification_id).to eq(notification.id + 1)
    end

    it "doesn't error if there are no notifications" do
      Notification.destroy_all
      expect(user.bump_last_seen_notification!).to eq(false)
      expect(user.reload.seen_notification_id).to eq(0)
    end

    it "updates seen_notification_id to the last notification that the user can see" do
      last_notification = Fabricate(:notification, user: user)
      deleted_notification = Fabricate(:notification, user: user)
      deleted_notification.topic.trash!
      _someone_else_notification = Fabricate(:notification, user: Fabricate(:user))

      expect(user.bump_last_seen_notification!).to eq(true)
      expect(user.reload.seen_notification_id).to eq(last_notification.id)
    end
  end

  describe "#secured_sidebar_category_ids" do
    fab!(:user)
    fab!(:category)
    fab!(:group)
    fab!(:secured_category) { Fabricate(:private_category, group: group) }

    fab!(:category_sidebar_section_link) do
      Fabricate(:category_sidebar_section_link, user: user, linkable: category)
    end

    fab!(:secured_category_sidebar_section_link) do
      Fabricate(:category_sidebar_section_link, user: user, linkable: secured_category)
    end

    it "returns sidebar category IDs visible to the user" do
      expect(user.secured_sidebar_category_ids).to contain_exactly(category.id)

      user.update!(admin: true)

      expect(user.secured_sidebar_category_ids).to contain_exactly(category.id, secured_category.id)
    end
  end

  describe "#visible_sidebar_tags" do
    fab!(:user)
    fab!(:tag)
    fab!(:hidden_tag) { Fabricate(:tag, name: "secret") }
    fab!(:staff_tag_group) do
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: ["secret"])
    end
    fab!(:tag_sidebar_section_link) do
      Fabricate(:tag_sidebar_section_link, user: user, linkable: tag)
    end
    fab!(:tag_sidebar_section_link_2) do
      Fabricate(:tag_sidebar_section_link, user: user, linkable: hidden_tag)
    end
    fab!(:synonym) { Fabricate(:tag, target_tag: tag) }
    fab!(:tag_sidebar_section_link_3) do
      Fabricate(:tag_sidebar_section_link, user: user, linkable: synonym)
    end

    it "returns sidebar tag links the user is allowed to browse" do
      expect(user.visible_sidebar_tags).to contain_exactly(tag)

      user.update!(admin: true)

      expect(user.visible_sidebar_tags).to contain_exactly(tag, hidden_tag)
    end
  end

  describe "#secure_category_ids" do
    fab!(:admin)
    fab!(:group)
    fab!(:private_category) { Fabricate(:private_category, group: group) }

    shared_examples "including logged in categories in secured scopes" do |granular_permissions_enabled:|
      it "includes logged in categories for users and excludes anonymous access" do
        SiteSetting.granular_anonymous_and_logged_in_groups_permissions =
          granular_permissions_enabled
        category = Fabricate(:category, permissions: { logged_in_users: :readonly })

        expect(user.secure_category_ids).to eq([category.id])
        expect(user.guardian.can_see_category?(category)).to eq(true)
        expect(Category.secured(user.guardian).exists?(id: category.id)).to eq(true)
        expect(Category.secured(Guardian.new).exists?(id: category.id)).to eq(false)
      end
    end

    context "when granular permissions are disabled" do
      include_examples "including logged in categories in secured scopes",
                       granular_permissions_enabled: false
    end

    context "when granular permissions are enabled" do
      include_examples "including logged in categories in secured scopes",
                       granular_permissions_enabled: true
    end

    it "allows admin to see all secure categories" do
      expect(admin.secure_category_ids).to include(private_category.id)
    end

    context "when SiteSetting.suppress_secured_categories_from_admin is true" do
      it "hides secure categories from admins" do
        SiteSetting.suppress_secured_categories_from_admin = true
        expect(admin.secure_category_ids).not_to include(private_category.id)
      end
    end
  end

  describe "#new_personal_messages_notifications_count" do
    it "returns count of new and unread private_message notifications of the user" do
      another_user = Fabricate(:user)

      Fabricate(:notification, user: user, read: false)

      last_seen_id =
        Fabricate(
          :notification,
          user: user,
          read: false,
          notification_type: Notification.types[:private_message],
        ).id

      expect(user.new_personal_messages_notifications_count).to eq(1)

      Fabricate(
        :notification,
        user: user,
        read: false,
        notification_type: Notification.types[:private_message],
      )

      Fabricate(
        :notification,
        user: another_user,
        read: false,
        notification_type: Notification.types[:private_message],
      )

      Fabricate(
        :notification,
        user: user,
        read: true,
        notification_type: Notification.types[:private_message],
      )

      Fabricate(
        :notification,
        user: user,
        read: false,
        notification_type: Notification.types[:replied],
      )

      user.update!(seen_notification_id: last_seen_id)
      expect(user.reload.new_personal_messages_notifications_count).to eq(1)
    end
  end

  describe "#populated_required_fields?" do
    let!(:required_field) do
      Fabricate(:user_field, name: "hairstyle", requirement: "for_all_users")
    end
    let!(:signup_field) { Fabricate(:user_field, name: "haircolor", requirement: "on_signup") }
    let!(:optional_field) { Fabricate(:user_field, name: "haircolor", requirement: "optional") }

    context "when all required fields are populated" do
      before { user.set_user_field(required_field.id, "bald") }

      it { expect(user.populated_required_custom_fields?).to eq(true) }
    end

    context "when some required fields are missing values" do
      it { expect(user.populated_required_custom_fields?).to eq(false) }
    end
  end

  describe "#needs_required_fields_check?" do
    let!(:version) { UserRequiredFieldsVersion.create! }

    context "when version number is up to date" do
      before { user.update(required_fields_version: version.id) }

      it { expect(user.needs_required_fields_check?).to eq(false) }
    end

    context "when version number is out of date" do
      before { user.update(required_fields_version: version.id - 1) }

      it { expect(user.needs_required_fields_check?).to eq(true) }
    end
  end

  describe "#bump_required_fields_version" do
    let!(:version) { UserRequiredFieldsVersion.create! }

    it do
      expect { user.bump_required_fields_version }.to change { user.required_fields_version }.to(
        version.id,
      )
    end
  end

  describe "#similar_users" do
    fab!(:user2) { Fabricate(:user, ip_address: "1.2.3.4") }
    fab!(:user3) { Fabricate(:user, ip_address: "1.2.3.4") }
    fab!(:admin) { Fabricate(:admin, ip_address: "1.2.3.4") }
    fab!(:moderator) { Fabricate(:moderator, ip_address: "1.2.3.4") }

    before { user.update(ip_address: "1.2.3.4") }

    it "gets users that are not admin, moderator, or current user with the same IP" do
      expect(user.similar_users).to contain_exactly(user2, user3)
    end

    it "does not get other users with a null IP if this user has a null IP" do
      user.update!(ip_address: nil)
      user2.update!(ip_address: nil)
      expect(user.similar_users).to eq([])
    end
  end

  describe "#silence_reason" do
    before { user.update!(silenced_till: 1.day.from_now) }

    it "returns only the first line when details contain a message body" do
      Fabricate(
        :user_history,
        action: UserHistory.actions[:silence_user],
        target_user: user,
        details: "short reason\n\nprivate email body",
      )

      expect(user.silence_reason).to eq("short reason")
    end

    it "returns sanitized silence reason" do
      Fabricate(
        :user_history,
        action: UserHistory.actions[:silence_user],
        target_user: user,
        details: "foo <script>alert('XSS Test')</script> bar",
      )

      expect(user.silence_reason).to eq("foo  bar")
    end

    it "allows links" do
      Fabricate(
        :user_history,
        action: UserHistory.actions[:silence_user],
        target_user: user,
        details: 'foo <a href="https://example.com">link</a> bar',
      )

      expect(user.silence_reason).to eq(
        "foo <a href=\"https://example.com\" rel=\"noopener nofollow ugc\">link</a> bar",
      )
    end
  end

  describe "#full_silence_reason" do
    before { user.update!(silenced_till: 1.day.from_now) }

    it "returns the full silence reason including message body" do
      Fabricate(
        :user_history,
        action: UserHistory.actions[:silence_user],
        target_user: user,
        details: "short reason\n\nprivate email body",
      )

      expect(user.full_silence_reason).to eq("short reason<br><br>private email body")
    end

    it "returns sanitized content" do
      Fabricate(
        :user_history,
        action: UserHistory.actions[:silence_user],
        target_user: user,
        details: "foo <script>alert('XSS Test')</script> bar",
      )

      expect(user.full_silence_reason).to eq("foo  bar")
    end

    it "returns nil when user is not silenced" do
      user.update!(silenced_till: nil)
      expect(user.full_silence_reason).to be_nil
    end
  end

  describe "#suspend_reason" do
    before { user.update!(suspended_till: 1.day.from_now) }

    it "returns sanitized suspend reason" do
      Fabricate(
        :user_history,
        action: UserHistory.actions[:suspend_user],
        target_user: user,
        details: "foo <script>alert('XSS Test')</script> bar",
      )

      expect(user.suspend_reason).to eq("foo  bar")
    end

    it "allows links" do
      Fabricate(
        :user_history,
        action: UserHistory.actions[:suspend_user],
        target_user: user,
        details: 'foo <a href="https://example.com">link</a> bar',
      )

      expect(user.suspend_reason).to eq(
        "foo <a href=\"https://example.com\" rel=\"noopener nofollow ugc\">link</a> bar",
      )
    end
  end

  describe "#effective_locale" do
    before { SiteSetting.allowed_user_locales = "all" }

    it "returns the user's locale when it is valid" do
      user.update!(locale: "fr")
      expect(user.effective_locale).to eq("fr")
    end

    it "returns the default locale when user locale is invalid" do
      user.update_columns(locale: "invalid")
      expect(user.effective_locale).to eq(SiteSetting.default_locale)
    end

    it "returns the default locale when user locale is blank" do
      user.update!(locale: nil)
      expect(user.effective_locale).to eq(SiteSetting.default_locale)
    end

    it "uses the default for an excluded saved language and restores it when allowed again" do
      user.update!(locale: "fr")
      SiteSetting.allowed_user_locales = ""
      expect(user.effective_locale).to eq(SiteSetting.default_locale)

      SiteSetting.allowed_user_locales = "ja"
      expect(user.effective_locale).to eq(SiteSetting.default_locale)

      SiteSetting.default_locale = "de"
      expect(user.effective_locale).to eq("de")

      SiteSetting.allowed_user_locales = "fr|ja"
      expect(user.effective_locale).to eq("fr")
      expect(user.reload.locale).to eq("fr")
    end

    it "returns the default locale when language selection is disabled" do
      user.update!(locale: "fr")
      SiteSetting.allowed_user_locales = ""
      expect(user.effective_locale).to eq(SiteSetting.default_locale)
    end
  end

  describe "#ignored_user_ids" do
    it "returns an empty array without querying for an unsaved user" do
      unsaved_user = Fabricate.build(:user)

      queries = track_sql_queries { expect(unsaved_user.ignored_user_ids).to eq([]) }

      expect(queries).to be_empty
    end

    it "returns ignored user IDs, memoizes the result, and clears on reload" do
      target = Fabricate(:user)
      other = Fabricate(:user)
      Fabricate(:ignored_user, user:, ignored_user: target)

      queries = track_sql_queries { expect(user.ignored_user_ids).to eq([target.id]) }
      expect(queries.length).to eq(1)

      Fabricate(:ignored_user, user:, ignored_user: other)
      expect(user.ignored_user_ids).to eq([target.id])

      expect(user.reload.ignored_user_ids).to contain_exactly(target.id, other.id)
    end

    it "uses the loaded ignored users without querying" do
      target = Fabricate(:user)
      Fabricate(:ignored_user, user:, ignored_user: target)
      loaded_user = User.includes(:ignored_users).find(user.id)

      queries = track_sql_queries { expect(loaded_user.ignored_user_ids).to eq([target.id]) }

      expect(queries).to be_empty
    end
  end

  describe "#muted_user_ids" do
    it "returns an empty array without querying for an unsaved user" do
      unsaved_user = Fabricate.build(:user)

      queries = track_sql_queries { expect(unsaved_user.muted_user_ids).to eq([]) }

      expect(queries).to be_empty
    end

    it "returns muted user IDs, memoizes the result, and clears on reload" do
      target = Fabricate(:user)
      other = Fabricate(:user)
      Fabricate(:muted_user, user:, muted_user: target)

      queries = track_sql_queries { expect(user.muted_user_ids).to eq([target.id]) }
      expect(queries.length).to eq(1)

      Fabricate(:muted_user, user:, muted_user: other)
      expect(user.muted_user_ids).to eq([target.id])

      expect(user.reload.muted_user_ids).to contain_exactly(target.id, other.id)
    end

    it "uses the loaded muted users without querying" do
      target = Fabricate(:user)
      Fabricate(:muted_user, user:, muted_user: target)
      loaded_user = User.includes(:muted_users).find(user.id)

      queries = track_sql_queries { expect(loaded_user.muted_user_ids).to eq([target.id]) }

      expect(queries).to be_empty
    end
  end

  describe ".upcoming_change_stats" do
    fab!(:target_user, :user)
    fab!(:guardian_user, :user)
    fab!(:admin_user, :admin)
    fab!(:group1) { Fabricate(:group, name: "test_group_1") }
    fab!(:group2) { Fabricate(:group, name: "test_group_2") }
    fab!(:hidden_group) do
      Fabricate(:group, name: "hidden_group", visibility_level: Group.visibility_levels[:owners])
    end

    let(:guardian) { Guardian.new(guardian_user) }
    let(:admin_guardian) { Guardian.new(admin_user) }

    before do
      mock_upcoming_change_metadata(
        {
          enable_upload_debug_mode: {
            impact: "feature,all_members",
            status: :beta,
            impact_type: "feature",
            impact_role: "all_members",
          },
        },
      )
    end

    context "when the change is enabled for all users" do
      before { SiteSetting.enable_upload_debug_mode = true }

      it "returns enabled as true and reason as enabled_for_everyone" do
        stats = target_user.upcoming_change_stats(guardian)
        change_stat = stats.find { |s| s[:name] == :enable_upload_debug_mode }

        expect(change_stat[:enabled]).to be(true)
        expect(change_stat[:reason]).to eq(
          UpcomingChanges.user_enabled_reasons[:enabled_for_everyone],
        )
        expect(change_stat[:specific_groups]).to eq([])
      end
    end

    context "when the change is enabled for no users" do
      before { SiteSetting.enable_upload_debug_mode = false }

      it "returns enabled as false and reason as enabled_for_no_one" do
        stats = target_user.upcoming_change_stats(guardian)
        change_stat = stats.find { |s| s[:name] == :enable_upload_debug_mode }

        expect(change_stat[:enabled]).to be(false)
        expect(change_stat[:reason]).to eq(
          UpcomingChanges.user_enabled_reasons[:enabled_for_no_one],
        )
        expect(change_stat[:specific_groups]).to eq([])
      end
    end

    context "when the change is enabled for specific groups" do
      before do
        SiteSetting.enable_upload_debug_mode = true
        Fabricate(
          :site_setting_group,
          name: "enable_upload_debug_mode",
          group_ids: "#{group1.id}|#{group2.id}",
        )
      end

      context "when the target user belongs to one of those groups" do
        before { group1.add(target_user) }

        it "returns enabled as true and reason as in_specific_groups" do
          stats = target_user.upcoming_change_stats(admin_guardian)
          change_stat = stats.find { |s| s[:name] == :enable_upload_debug_mode }

          expect(change_stat[:enabled]).to be(true)
          expect(change_stat[:reason]).to eq(
            UpcomingChanges.user_enabled_reasons[:in_specific_groups],
          )
          expect(change_stat[:specific_groups]).to contain_exactly("test_group_1")
        end
      end

      context "when the target user belongs to multiple groups" do
        before do
          group1.add(target_user)
          group2.add(target_user)
        end

        it "returns enabled as true with all groups in specific_groups" do
          stats = target_user.upcoming_change_stats(admin_guardian)
          change_stat = stats.find { |s| s[:name] == :enable_upload_debug_mode }

          expect(change_stat[:enabled]).to be(true)
          expect(change_stat[:reason]).to eq(
            UpcomingChanges.user_enabled_reasons[:in_specific_groups],
          )
          expect(change_stat[:specific_groups]).to contain_exactly("test_group_1", "test_group_2")
        end
      end

      context "when the target user does NOT belong to any of those groups" do
        it "returns enabled as false and reason as not_in_specific_groups" do
          stats = target_user.upcoming_change_stats(admin_guardian)
          change_stat = stats.find { |s| s[:name] == :enable_upload_debug_mode }

          expect(change_stat[:enabled]).to be(false)
          expect(change_stat[:reason]).to eq(
            UpcomingChanges.user_enabled_reasons[:not_in_specific_groups],
          )
          expect(change_stat[:specific_groups]).to eq([])
        end
      end
    end

    context "when guardian user visibility is restricted" do
      before do
        SiteSetting.enable_upload_debug_mode = true
        group1.add(target_user)
        hidden_group.add(target_user)
        Fabricate(
          :site_setting_group,
          name: "enable_upload_debug_mode",
          group_ids: "#{group1.id}|#{hidden_group.id}",
        )
      end

      it "only shows groups the guardian user is allowed to see in specific_groups" do
        stats = target_user.upcoming_change_stats(guardian)
        change_stat = stats.find { |s| s[:name] == :enable_upload_debug_mode }

        expect(change_stat[:enabled]).to be(true)
        expect(change_stat[:reason]).to eq(
          UpcomingChanges.user_enabled_reasons[:in_specific_groups],
        )
        expect(change_stat[:specific_groups]).to contain_exactly("test_group_1")
        expect(change_stat[:specific_groups]).not_to include("hidden_group")
      end

      it "shows all groups when guardian is admin" do
        stats = target_user.upcoming_change_stats(admin_guardian)
        change_stat = stats.find { |s| s[:name] == :enable_upload_debug_mode }

        expect(change_stat[:enabled]).to be(true)
        expect(change_stat[:specific_groups]).to contain_exactly("test_group_1", "hidden_group")
      end
    end

    describe "metadata fields" do
      before { SiteSetting.enable_upload_debug_mode = true }

      it "includes correct name, humanized_name, and description" do
        stats = target_user.upcoming_change_stats(guardian)
        change_stat = stats.find { |s| s[:name] == :enable_upload_debug_mode }

        expect(change_stat[:name]).to eq(:enable_upload_debug_mode)
        expect(change_stat[:humanized_name]).to eq(
          SiteSetting.humanized_name(:enable_upload_debug_mode),
        )
        expect(change_stat[:description]).to eq(SiteSetting.description(:enable_upload_debug_mode))
      end
    end
  end

  describe "acl permissions" do
    fab!(:acl_user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:acl_group) { Fabricate(:group).tap { |group| group.add(acl_user) } }
    fab!(:viewable_category, :category)
    fab!(:editable_category, :category)
    fab!(:view_acl) do
      Fabricate(
        :access_control_list_with_groups,
        target: viewable_category,
        permission: "view",
        groups: [acl_group],
      )
    end
    fab!(:edit_acl) do
      Fabricate(
        :access_control_list_with_groups,
        target: editable_category,
        permission: "edit",
        groups: [acl_group],
      )
    end

    before do
      Category.stubs(:has_mandatory_acl?).returns(true)
      Category.stubs(:acl_is_mandatory?).returns(true)
    end

    describe "#permission_acl" do
      it "builds an Acl::User from the acls matching the user and memoizes it" do
        expect(acl_user.permission_acl).to be_a(Acl::User)
        expect(acl_user.permission_acl).to equal(acl_user.permission_acl)
      end
    end
  end

  describe "prebuilt user_option" do
    it "persists a prebuilt user_option in one insert while keeping explicit attributes" do
      SiteSetting.default_composition_mode = UserOption.composition_mode_types[:rich]
      user = Fabricate.build(:user)
      user.build_user_option(
        composition_mode: UserOption.composition_mode_types[:markdown],
        timezone: "Asia/Tokyo",
      )

      queries = track_sql_queries { user.save! }
      user_option_queries = queries.grep(/"user_options"/)

      expect(user_option_queries.length).to eq(1)
      expect(user_option_queries.first).to start_with('INSERT INTO "user_options"')
      expect(user.reload.user_option.composition_mode).to eq(
        UserOption.composition_mode_types[:markdown],
      )
      expect(user.user_option.timezone).to eq("Asia/Tokyo")
    end

    it "raises RecordInvalid and rolls back User when a prebuilt user_option is invalid" do
      user = Fabricate.build(:user)
      user.build_user_option(timezone: "Invalid/Timezone")

      expect { user.save! }.to raise_error(ActiveRecord::RecordInvalid)
      expect(User.exists?(username: user.username)).to eq(false)
    end

    it "raises ArgumentError when assigning an existing user_option to a new user" do
      existing_user = Fabricate(:user)
      new_user = Fabricate.build(:user)
      new_user.user_option = existing_user.user_option

      expect { new_user.save! }.to raise_error(
        ArgumentError,
        "Cannot assign an existing UserOption to a new User",
      )
      expect(User.exists?(username: new_user.username)).to eq(false)
      expect(existing_user.reload.user_option.user_id).to eq(existing_user.id)
    end

    it "does not query user_options when creating a user with an explicit id" do
      queries =
        track_sql_queries do
          User.create!(id: -1201, username: "bot_user_1201", email: "bot_user_1201@example.com")
        end

      expect(queries.grep(/\ASELECT\b.*"user_options"/i)).to be_empty
      expect(UserOption.exists?(user_id: -1201)).to eq(true)
    end
  end
end
