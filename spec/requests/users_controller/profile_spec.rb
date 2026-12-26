# frozen_string_literal: true

require "rotp"
require "discourse_ip_info"

RSpec.describe UsersController do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user1) do
    Fabricate(:user, username: "someusername", refresh_auto_groups: true, created_at: 6.minutes.ago)
  end
  fab!(:another_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:invitee, :user)
  fab!(:inviter, :user)

  fab!(:admin)
  fab!(:moderator)
  fab!(:inactive_user)

  # Unfortunately, there are tests that depend on the user being created too
  # late for fab! to work.
  let(:user_deferred) { Fabricate(:user, refresh_auto_groups: true) }

  before { SiteSetting.hide_email_address_taken = false }

  describe "#update" do
    context "with restricted interface languages" do
      before do
        SiteSetting.allowed_user_locales = "fr|ja"
        sign_in(user)
      end

      it "rejects a new language outside the allowed list without saving other preferences" do
        category = Fabricate(:category)
        user.user_option.update!(external_links_in_new_tab: false)

        put "/u/#{user.username}.json",
            params: {
              locale: "de",
              external_links_in_new_tab: true,
              muted_category_ids: [category.id],
            }

        expect(response.status).to eq(422)
        expect(user.reload.locale).to be_blank
        expect(user.user_option.reload.external_links_in_new_tab).to eq(false)
        expect(CategoryUser.exists?(user_id: user.id, category_id: category.id)).to eq(false)
      end

      it "accepts an allowed language and the site default" do
        %w[ja en].each do |locale|
          put "/u/#{user.username}.json", params: { locale: }

          expect(response.status).to eq(200)
          expect(user.reload.locale).to eq(locale)
        end
      end

      it "preserves an existing language when saving other preferences" do
        user.update_column(:locale, "de")

        put "/u/#{user.username}.json", params: { locale: "de", external_links_in_new_tab: true }

        expect(response.status).to eq(200)
        expect(user.reload.locale).to eq("de")
        expect(user.user_option.external_links_in_new_tab).to eq(true)
      end

      it "accepts the site default when selection is disabled" do
        SiteSetting.allowed_user_locales = ""

        put "/u/#{user.username}.json", params: { locale: SiteSetting.default_locale }

        expect(response.status).to eq(200)
        expect(user.reload.locale).to eq(SiteSetting.default_locale)
      end

      it "does not allow selecting a language when selection is disabled" do
        SiteSetting.allowed_user_locales = ""

        put "/u/#{user.username}.json", params: { locale: "fr" }

        expect(response.status).to eq(422)
      end
    end

    context "with guest" do
      it "raises an error" do
        put "/u/guest.json"
        expect(response.status).to eq(403)
      end
    end

    it "returns 400 when a preference list exceeds the allowed size" do
      sign_in(user)
      usernames = Array.new(UserUpdater::MAX_LIST_SIZE + 1) { |index| "muted#{index}" }.join(",")

      put "/u/#{user.username}.json", params: { muted_usernames: usernames }, as: :json

      expect(response.status).to eq(400)
      expect(MutedUser.where(user_id: user.id)).to be_empty
    end

    it "does not allow name to be updated if auth auth_overrides_name is enabled" do
      SiteSetting.auth_overrides_name = true

      sign_in(user1)

      put "/u/#{user1.username}", params: { name: "test.test" }

      expect(response.status).to eq(200)
      expect(user1.reload.name).to_not eq("test.test")
    end

    it "saves the featured topic with the profile" do
      SiteSetting.allow_featured_topic_on_user_profiles = true
      topic = Fabricate(:topic)
      sign_in(user1)

      put "/u/#{user1.username}.json", params: { featured_topic_id: topic.id }

      expect(response.status).to eq(200)
      expect(user1.reload.user_profile.featured_topic_id).to eq(topic.id)
    end

    context "when username contains a period" do
      before { sign_in(user) }

      fab!(:user) { Fabricate(:user, username: "test.test", name: "Test User") }

      it "updates the user" do
        put "/u/#{user.username}", params: { name: "test.test" }

        expect(response.status).to eq(200)
        expect(user.reload.name).to eq("test.test")
      end
    end

    context "as a staff user" do
      context "with uneditable field" do
        fab!(:user_field) { Fabricate(:user_field, editable: false) }

        it "allows staff to edit the field" do
          sign_in(admin)
          put "/u/#{user.username}.json",
              params: {
                name: "Jim Tom",
                title: "foobar",
                user_fields: {
                  user_field.id.to_s => "happy",
                },
              }

          expect(response.status).to eq(200)

          user.reload

          expect(user.user_fields[user_field.id.to_s]).to eq("happy")
          expect(user.title).to eq("foobar")
        end
      end
    end

    context "with authenticated user" do
      context "with permission to update" do
        fab!(:upload)
        fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

        before do
          User.set_callback(:create, :after, :ensure_in_trust_level_group)
          sign_in(user)
        end

        after { User.skip_callback(:create, :after, :ensure_in_trust_level_group) }

        it "allows the update" do
          SiteSetting.tagging_enabled = true
          user2 = Fabricate(:user)
          user3 = Fabricate(:user)
          tags = [Fabricate(:tag), Fabricate(:tag)]
          tag_synonym = Fabricate(:tag, target_tag: tags[1])

          put "/u/#{user.username}.json",
              params: {
                name: "Jim Tom",
                muted_usernames: "#{user2.username},#{user3.username}",
                watched_tags: "#{tags[0].name},#{tag_synonym.name}",
                card_background_upload_url: upload.url,
                profile_background_upload_url: upload.url,
                show_original_content: true,
                understood_languages: ["ja"],
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["user"]["watched_tags"].count).to eq(2)

          user.reload

          expect(user.name).to eq "Jim Tom"
          expect(user.muted_users.pluck(:username).sort).to eq [user2.username, user3.username].sort

          expect(
            TagUser.where(
              user: user,
              notification_level: TagUser.notification_levels[:watching],
            ).pluck(:tag_id),
          ).to contain_exactly(tags[0].id, tags[1].id)
          expect(user.user_option.automatically_translate).to eq(false)
          expect(user.user_option.understood_languages).to contain_exactly("ja")

          theme = Fabricate(:theme, user_selectable: true)

          put "/u/#{user.username}.json",
              params: {
                muted_usernames: "",
                theme_ids: [theme.id],
                email_level: UserOption.email_level_types[:always],
                automatically_translate: true,
              }

          user.reload

          expect(user.muted_users.pluck(:username).sort).to be_empty
          expect(user.user_option.theme_ids).to eq([theme.id])
          expect(user.user_option.email_level).to eq(UserOption.email_level_types[:always])
          expect(user.user_option.automatically_translate).to eq(true)
          expect(user.profile_background_upload).to eq(upload)
          expect(user.card_background_upload).to eq(upload)
        end

        it "does not allow updating attributes specific to user creation" do
          put "/u/#{user.username}.json",
              params: {
                username: "jimtom2",
                email: "newemail@example.com",
                password: "123456789",
              }

          expect(response.status).to eq(200)

          user.reload

          expect(user.username).not_to eq "jimtop2"
          expect(user.password).not_to eq "123456789"
          expect(user.email).not_to eq "newemail@example.com"
        end

        it "updates watched tags in everyone tag group" do
          SiteSetting.tagging_enabled = true
          tags = [Fabricate(:tag), Fabricate(:tag)]
          group =
            Fabricate(:group, name: "group", mentionable_level: Group::ALIAS_LEVELS[:everyone])
          tag_group = Fabricate(:tag_group, tags: tags)
          Fabricate(:tag_group_permission, tag_group: tag_group, group: group)
          tag_synonym = Fabricate(:tag, target_tag: tags[1])

          put "/u/#{user.username}.json",
              params: {
                watched_tags: "#{tags[0].name},#{tag_synonym.name}",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["user"]["watched_tags"].count).to eq(2)
        end

        context "when a locale is chosen that differs from I18n.locale" do
          before { SiteSetting.allowed_user_locales = "all" }

          it "updates the user's locale" do
            I18n.locale = :fr
            put "/u/#{user.username}.json", params: { locale: :fa_IR }
            expect(user.reload.locale).to eq("fa_IR")
          end

          it "updates the title" do
            BadgeGranter.enable_queue
            user.update!(locale: :fr)
            user.change_trust_level!(TrustLevel[4])
            BadgeGranter.process_queue!

            leader_title = I18n.t("badges.leader.name", locale: :fr)
            put "/u/#{user.username}.json", params: { title: leader_title }
            expect(user.reload.title).to eq(leader_title)
          ensure
            BadgeGranter.disable_queue
            BadgeGranter.clear_queue!
          end
        end

        context "with user fields" do
          context "with an editable field" do
            fab!(:user_field) { Fabricate(:user_field, requirement: "for_all_users") }
            fab!(:optional_field) { Fabricate(:user_field, requirement: "optional") }

            it "updates the user field" do
              put "/u/#{user.username}.json",
                  params: {
                    name: "Jim Tom",
                    user_fields: {
                      user_field.id.to_s => "happy",
                    },
                  }

              expect(response.status).to eq(200)
              expect(user.user_fields[user_field.id.to_s]).to eq "happy"
            end

            it "cannot be updated to blank" do
              put "/u/#{user.username}.json",
                  params: {
                    name: "Jim Tom",
                    user_fields: {
                      user_field.id.to_s => "",
                    },
                  }

              expect(response.status).to eq(422)
              expect(user.user_fields[user_field.id.to_s]).not_to eq("happy")
            end

            it "trims excessively large fields" do
              put "/u/#{user.username}.json",
                  params: {
                    name: "Jim Tom",
                    user_fields: {
                      user_field.id.to_s => ("x" * 3000),
                    },
                  }

              expect(user.user_fields[user_field.id.to_s].size).to eq(UserField.max_length)
            end

            it "retains existing user fields" do
              put "/u/#{user.username}.json",
                  params: {
                    name: "Jim Tom",
                    user_fields: {
                      user_field.id.to_s => "happy",
                      optional_field.id.to_s => "feet",
                    },
                  }

              expect(response.status).to eq(200)
              expect(user.user_fields[user_field.id.to_s]).to eq("happy")
              expect(user.user_fields[optional_field.id.to_s]).to eq("feet")

              put "/u/#{user.username}.json",
                  params: {
                    name: "Jim Tom",
                    user_fields: {
                      user_field.id.to_s => "sad",
                    },
                  }

              expect(response.status).to eq(200)

              user.reload

              expect(user.user_fields[user_field.id.to_s]).to eq("sad")
              expect(user.user_fields[optional_field.id.to_s]).to eq("feet")
            end
          end

          context "with user_notification_schedule attributes" do
            it "updates the user's notification schedule" do
              params = {
                user_notification_schedule: {
                  enabled: true,
                  day_0_start_time: 30,
                  day_0_end_time: 60,
                  day_1_start_time: 30,
                  day_1_end_time: 60,
                  day_2_start_time: 30,
                  day_2_end_time: 60,
                  day_3_start_time: 30,
                  day_3_end_time: 60,
                  day_4_start_time: 30,
                  day_4_end_time: 60,
                  day_5_start_time: 30,
                  day_5_end_time: 60,
                  day_6_start_time: 30,
                  day_6_end_time: 60,
                },
              }
              put "/u/#{user.username}.json", params: params

              user.reload
              expect(user.user_notification_schedule.enabled).to eq(true)
              expect(user.user_notification_schedule.day_0_start_time).to eq(30)
              expect(user.user_notification_schedule.day_0_end_time).to eq(60)
              expect(user.user_notification_schedule.day_6_start_time).to eq(30)
              expect(user.user_notification_schedule.day_6_end_time).to eq(60)
            end
          end

          context "with uneditable field" do
            fab!(:user_field) { Fabricate(:user_field, editable: false) }

            it "does not update the user field" do
              put "/u/#{user.username}.json",
                  params: {
                    name: "Jim Tom",
                    user_fields: {
                      user_field.id.to_s => "happy",
                    },
                  }

              expect(response.status).to eq(200)
              expect(user.user_fields[user_field.id.to_s]).to be_blank
            end
          end

          context "with custom_field" do
            before do
              plugin = Plugin::Instance.new
              plugin.register_editable_user_custom_field :test2
              plugin.register_editable_user_custom_field :test3, staff_only: true
            end

            after { DiscoursePluginRegistry.reset! }

            it "only updates allowed user fields" do
              put "/u/#{user.username}.json",
                  params: {
                    custom_fields: {
                      test1: :hello1,
                      test2: :hello2,
                      test3: :hello3,
                    },
                  }

              expect(response.status).to eq(200)
              expect(user.custom_fields["test1"]).to be_blank
              expect(user.custom_fields["test2"]).to eq("hello2")
              expect(user.custom_fields["test3"]).to be_blank
            end

            it "works alongside a user field" do
              user_field = Fabricate(:user_field, editable: true)
              put "/u/#{user.username}.json",
                  params: {
                    custom_fields: {
                      test1: :hello1,
                      test2: :hello2,
                      test3: :hello3,
                    },
                    user_fields: {
                      user_field.id.to_s => "happy",
                    },
                  }
              expect(response.status).to eq(200)
              expect(user.custom_fields["test1"]).to be_blank
              expect(user.custom_fields["test2"]).to eq("hello2")
              expect(user.custom_fields["test3"]).to eq(nil)
              expect(user.user_fields[user_field.id.to_s]).to eq("happy")
            end

            it "works alongside a user field during creation" do
              api_key = Fabricate(:api_key, user: admin)
              user_field = Fabricate(:user_field, editable: true)
              post "/u.json",
                   params: {
                     name: "Test User",
                     username: "testuser",
                     email: "user@mail.com",
                     password: "supersecure",
                     active: true,
                     custom_fields: {
                       test2: "custom field value",
                     },
                     user_fields: {
                       user_field.id.to_s => "user field value",
                     },
                   },
                   headers: {
                     HTTP_API_KEY: api_key.key,
                   }
              expect(response.status).to eq(200)
              u = User.find_by_email("user@mail.com")

              val = u.custom_fields["user_field_#{user_field.id}"]
              expect(val).to eq("user field value")

              val = u.custom_fields["test2"]
              expect(val).to eq("custom field value")
            end

            it "is secure when there are no registered editable fields" do
              DiscoursePluginRegistry.reset!
              put "/u/#{user.username}.json",
                  params: {
                    custom_fields: {
                      test1: :hello1,
                      test2: :hello2,
                      test3: :hello3,
                    },
                  }
              expect(response.status).to eq(200)
              expect(user.custom_fields["test1"]).to be_blank
              expect(user.custom_fields["test2"]).to be_blank
              expect(user.custom_fields["test3"]).to be_blank

              put "/u/#{user.username}.json", params: { custom_fields: %w[arrayitem1 arrayitem2] }
              expect(response.status).to eq(200)
            end

            it "allows staff to edit staff-editable fields" do
              sign_in(admin)
              put "/u/#{user.username}.json",
                  params: {
                    custom_fields: {
                      test1: :hello1,
                      test2: :hello2,
                      test3: :hello3,
                    },
                  }

              expect(response.status).to eq(200)
              expect(user.custom_fields["test1"]).to be_blank
              expect(user.custom_fields["test2"]).to eq("hello2")
              expect(user.custom_fields["test3"]).to eq("hello3")
            end
          end
        end

        it "returns user JSON" do
          put "/u/#{user.username}.json"

          json = response.parsed_body
          expect(json["user"]["id"]).to eq user.id
        end

        context "with sidebar" do
          before { SiteSetting.navigation_menu = "sidebar" }

          it "does not remove category or tag sidebar section links when params are not present" do
            Fabricate(:category_sidebar_section_link, user: user)
            Fabricate(:tag_sidebar_section_link, user: user)

            expect do
              put "/u/#{user.username}.json"

              expect(response.status).to eq(200)
            end.to_not change { user.sidebar_section_links.count }
          end

          it "allows removal of all category sidebar links" do
            Fabricate(:category_sidebar_section_link, user: user)

            expect do
              put "/u/#{user.username}.json", params: { sidebar_category_ids: nil }

              expect(response.status).to eq(200)
            end.to change { user.sidebar_section_links.count }.from(1).to(0)
          end

          it "allows category sidebar links only for accessible categories" do
            category = Fabricate(:category)
            group = Fabricate(:group)
            restricted_category = Fabricate(:private_category, group: group)
            category_sidebar_section_link = Fabricate(:category_sidebar_section_link, user: user)

            put "/u/#{user.username}.json",
                params: {
                  sidebar_category_ids: [category.id, restricted_category.id],
                }

            expect(response.status).to eq(200)
            expect(user.sidebar_section_links.count).to eq(1)
            expect(SidebarSectionLink.exists?(id: category_sidebar_section_link.id)).to eq(false)

            sidebar_section_link = user.sidebar_section_links.first

            expect(sidebar_section_link.linkable).to eq(category)

            group.add(user)

            expect do
              put "/u/#{user.username}.json",
                  params: {
                    sidebar_category_ids: [category.id, restricted_category.id],
                  }

              expect(response.status).to eq(200)
            end.to change { user.sidebar_section_links.count }.from(1).to(2)

            expect(SidebarSectionLink.exists?(user: user, linkable: restricted_category)).to eq(
              true,
            )
          end

          it "allows removal of all tag sidebar links" do
            SiteSetting.tagging_enabled = true

            Fabricate(:tag_sidebar_section_link, user: user)

            expect do
              put "/u/#{user.username}.json", params: { sidebar_tag_names: nil }

              expect(response.status).to eq(200)
            end.to change { user.sidebar_section_links.count }.from(1).to(0)
          end

          it "rejects tag sidebar links when tagging is disabled" do
            SiteSetting.tagging_enabled = false

            tag = Fabricate(:tag)

            put "/u/#{user.username}.json", params: { sidebar_tag_names: [tag.name] }

            expect(response.status).to eq(200)
            expect(user.reload.sidebar_section_links.count).to eq(0)
          end

          it "allows tag sidebar links only for browsable tags" do
            SiteSetting.tagging_enabled = true

            tag = Fabricate(:tag)
            tag_sidebar_section_link = Fabricate(:tag_sidebar_section_link, user: user)

            hidden_tag = Fabricate(:tag)
            Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])

            synonym = Fabricate(:tag, target_tag: tag)

            sidebar_tag_names = [tag.name, "somerandomtag", hidden_tag.name, synonym.name]

            put "/u/#{user.username}.json", params: { sidebar_tag_names: }

            expect(response.status).to eq(200)
            expect(user.sidebar_section_links.count).to eq(1)
            expect(SidebarSectionLink.exists?(id: tag_sidebar_section_link.id)).to eq(false)

            sidebar_section_link = user.sidebar_section_links.first

            expect(sidebar_section_link.linkable).to eq(tag)

            user.update!(admin: true)

            expect do
              put "/u/#{user.username}.json", params: { sidebar_tag_names: }

              expect(response.status).to eq(200)
            end.to change { user.sidebar_section_links.count }.from(1).to(2)

            expect(SidebarSectionLink.exists?(user: user, linkable: hidden_tag)).to eq(true)
          end
        end
      end

      context "without permission to update" do
        it "does not allow the update" do
          user = Fabricate(:user, name: "Billy Bob")
          sign_in(Fabricate(:user))

          put "/u/#{user.username}.json", params: { name: "Jim Tom" }

          expect(response).to be_forbidden
          expect(user.reload.name).not_to eq "Jim Tom"
        end
      end
    end

    context "with external_ids" do
      fab!(:api_key, refind: false) { Fabricate(:api_key, user: admin) }

      let(:plugin_auth_provider) do
        authenticator_class =
          Class.new(Auth::ManagedAuthenticator) do
            def name
              "pluginauth"
            end

            def enabled?
              true
            end
          end

        provider = Auth::AuthProvider.new
        provider.authenticator = authenticator_class.new
        provider
      end

      before do
        DiscoursePluginRegistry.register_auth_provider(plugin_auth_provider)
        SiteSetting.discourse_connect_url = "http://localhost"
        SiteSetting.discourse_connect_secret = "x" * 10
        SiteSetting.enable_discourse_connect = true
      end

      after { DiscoursePluginRegistry.reset! }

      it "can create UserAssociatedAccount records" do
        params = { external_ids: { "pluginauth" => "pluginauth_uid" } }

        expect {
          put "/u/#{user.username}.json", params: params, headers: { HTTP_API_KEY: api_key.key }
        }.to change { UserAssociatedAccount.count }.by(1)

        expect(response.status).to eq(200)

        user_associated_account = UserAssociatedAccount.last
        expect(user.reload.user_associated_account_ids).to contain_exactly(
          user_associated_account.id,
        )
        expect(user_associated_account.provider_name).to eq("pluginauth")
        expect(user_associated_account.provider_uid).to eq("pluginauth_uid")
        expect(user_associated_account.user_id).to eq(user.id)
      end

      it "can destroy UserAssociatedAccount records" do
        user.user_associated_accounts.create!(
          provider_name: "pluginauth",
          provider_uid: "pluginauth_uid",
        )

        params = { external_ids: { "pluginauth" => nil } }

        expect {
          put "/u/#{user.username}.json", params: params, headers: { HTTP_API_KEY: api_key.key }
        }.to change { UserAssociatedAccount.count }.by(-1)

        expect(response.status).to eq(200)
        expect(user.reload.user_associated_account_ids).to be_blank
      end

      it "can create SingleSignOnRecord records" do
        params = { external_ids: { discourse_connect: "discourse_connect_uid" } }

        expect {
          put "/u/#{user.username}.json", params: params, headers: { HTTP_API_KEY: api_key.key }
        }.to change { SingleSignOnRecord.count }.by(1)

        expect(response.status).to eq(200)

        single_sign_on_record = SingleSignOnRecord.last
        expect(user.reload.single_sign_on_record).to eq(single_sign_on_record)
        expect(single_sign_on_record.external_id).to eq("discourse_connect_uid")
      end

      it "can update SingleSignOnRecord records" do
        user = Fabricate(:user)
        SingleSignOnRecord.create!(
          user_id: user.id,
          external_id: "discourse_connect_uid",
          last_payload: "discourse_connect_uid",
        )

        params = { external_ids: { discourse_connect: "discourse_connect_uid_2" } }

        expect {
          put "/u/#{user.username}.json", params: params, headers: { HTTP_API_KEY: api_key.key }
        }.not_to change { SingleSignOnRecord.count }

        expect(response.status).to eq(200)
        expect(user.reload.single_sign_on_record.external_id).to eq("discourse_connect_uid_2")
      end

      it "can delete SingleSignOnRecord records" do
        user = Fabricate(:user)
        SingleSignOnRecord.create!(
          user_id: user.id,
          external_id: "discourse_connect_uid",
          last_payload: "discourse_connect_uid",
        )

        params = { external_ids: { discourse_connect: nil } }

        expect {
          put "/u/#{user.username}.json", params: params, headers: { HTTP_API_KEY: api_key.key }
        }.to change { SingleSignOnRecord.count }.by(-1)

        expect(response.status).to eq(200)
        expect(user.reload.single_sign_on_record).to be_blank
      end

      it "can update SingleSignOnRecord and UserAssociatedAccount records in a single call" do
        user = Fabricate(:user)
        user.user_associated_accounts.create!(
          provider_name: "pluginauth",
          provider_uid: "pluginauth_uid",
        )
        SingleSignOnRecord.create!(
          user_id: user.id,
          external_id: "discourse_connect_uid",
          last_payload: "discourse_connect_uid",
        )

        params = {
          external_ids: {
            discourse_connect: "discourse_connect_uid_2",
            pluginauth: "pluginauth_uid_2",
          },
        }

        expect {
          put "/u/#{user.username}.json", params: params, headers: { HTTP_API_KEY: api_key.key }
        }.to change { SingleSignOnRecord.count + UserAssociatedAccount.count }.by(0)

        expect(response.status).to eq(200)
        expect(user.reload.single_sign_on_record.external_id).to eq("discourse_connect_uid_2")
        user_associated_account = UserAssociatedAccount.last
        expect(user.reload.user_associated_account_ids).to contain_exactly(
          user_associated_account.id,
        )
        expect(user_associated_account.provider_name).to eq("pluginauth")
        expect(user_associated_account.provider_uid).to eq("pluginauth_uid_2")
        expect(user_associated_account.user_id).to eq(user.id)
      end

      it "returns error if external ID provider does not exist" do
        params = { external_ids: { "pluginauth2" => "pluginauth_uid" } }

        put "/u/#{user.username}.json", params: params, headers: { HTTP_API_KEY: api_key.key }
        expect(response.status).to eq(400)
      end

      context "when authenticating with a granular users:update API key" do
        fab!(:granular_api_key, refind: false) do
          Fabricate(
            :api_key,
            user: admin,
            api_key_scopes: [Fabricate.build(:api_key_scope, resource: "users", action: "update")],
          )
        end

        fab!(:victim, :admin)

        it "cannot bind a new SSO identity to another account" do
          params = { external_ids: { discourse_connect: "attacker_controlled_uid" } }

          expect {
            put "/u/#{victim.username}.json",
                params: params,
                headers: {
                  HTTP_API_KEY: granular_api_key.key,
                }
          }.not_to change { SingleSignOnRecord.count }

          expect(response.status).to eq(403)
          expect(victim.reload.single_sign_on_record).to be_blank
        end

        it "cannot bind a new associated account to another account" do
          params = { external_ids: { "pluginauth" => "pluginauth_uid" } }

          expect {
            put "/u/#{victim.username}.json",
                params: params,
                headers: {
                  HTTP_API_KEY: granular_api_key.key,
                }
          }.not_to change { UserAssociatedAccount.count }

          expect(response.status).to eq(403)
          expect(victim.reload.user_associated_account_ids).to be_blank
        end
      end
    end

    context "with user status" do
      context "as a regular user" do
        before do
          SiteSetting.enable_user_status = true
          sign_in(user)
        end

        it "sets user status" do
          status = { emoji: "tooth", description: "off to dentist" }

          put "/u/#{user.username}.json", params: { status: status }
          expect(response.status).to eq(200)

          user.reload
          expect(user.user_status).not_to be_nil
          expect(user.user_status.emoji).to eq(status[:emoji])
          expect(user.user_status.description).to eq(status[:description])
        end

        it "updates user status" do
          user.set_status!("off to dentist", "tooth")
          user.reload

          new_status = { emoji: "man_surfing", description: "surfing" }
          put "/u/#{user.username}.json", params: { status: new_status }
          expect(response.status).to eq(200)

          user.reload
          expect(user.user_status).not_to be_nil
          expect(user.user_status.emoji).to eq(new_status[:emoji])
          expect(user.user_status.description).to eq(new_status[:description])
        end

        it "clears user status" do
          user.set_status!("off to dentist", "tooth")
          user.reload

          put "/u/#{user.username}.json", params: { status: nil }
          expect(response.status).to eq(200)

          user.reload
          expect(user.user_status).to be_nil
        end

        it "can't set status of another user" do
          put "/u/#{user1.username}.json",
              params: {
                status: {
                  emoji: "tooth",
                  description: "off to dentist",
                },
              }
          expect(response.status).to eq(403)

          user1.reload
          expect(user1.user_status).to be_nil
        end

        it "can't update status of another user" do
          old_status = { emoji: "tooth", description: "off to dentist" }
          user1.set_status!(old_status[:description], old_status[:emoji])
          user1.reload

          new_status = { emoji: "man_surfing", description: "surfing" }
          put "/u/#{user1.username}.json", params: { status: new_status }
          expect(response.status).to eq(403)

          user1.reload
          expect(user1.user_status).not_to be_nil
          expect(user1.user_status.emoji).to eq(old_status[:emoji])
          expect(user1.user_status.description).to eq(old_status[:description])
        end

        it "can't clear status of another user" do
          user1.set_status!("off to dentist", "tooth")
          user1.reload

          put "/u/#{user1.username}.json", params: { status: nil }
          expect(response.status).to eq(403)

          user1.reload
          expect(user1.user_status).not_to be_nil
        end

        it "doesn't clear user status if it wasn't sent in the payload" do
          new_status = { emoji: "tooth", description: "off to dentist" }
          user.set_status!(new_status[:description], new_status[:emoji])
          user.reload

          put "/u/#{user.username}.json", params: { bio_raw: "new bio" }
          expect(response.status).to eq(200)

          user.reload
          expect(user.user_status).not_to be_nil
          expect(user.user_status.emoji).to eq(new_status[:emoji])
          expect(user.user_status.description).to eq(new_status[:description])
        end

        context "when user status is disabled" do
          before { SiteSetting.enable_user_status = false }

          it "doesn't set user status" do
            put "/u/#{user.username}.json",
                params: {
                  status: {
                    emoji: "tooth",
                    description: "off to dentist",
                  },
                }
            expect(response.status).to eq(200)

            user.reload
            expect(user.user_status).to be_nil
          end

          it "doesn't update user status" do
            old_status = { emoji: "tooth", description: "off to dentist" }
            user.set_status!(old_status[:description], old_status[:emoji])
            user.reload

            new_status = { emoji: "man_surfing", description: "surfing" }
            put "/u/#{user.username}.json", params: { status: new_status }
            expect(response.status).to eq(200)

            user.reload
            expect(user.user_status).not_to be_nil
            expect(user.user_status.emoji).to eq(old_status[:emoji])
            expect(user.user_status.description).to eq(old_status[:description])
          end

          it "doesn't clear user status" do
            user.set_status!("off to dentist", "tooth")
            user.reload

            put "/u/#{user.username}.json", params: { status: nil }
            expect(response.status).to eq(200)

            user.reload
            expect(user.user_status).not_to be_nil
          end
        end
      end

      context "as a staff user" do
        before do
          SiteSetting.enable_user_status = true
          sign_in(moderator)
        end

        it "sets another user's status" do
          status = { emoji: "tooth", description: "off to dentist" }

          put "/u/#{user.username}.json", params: { status: status }
          expect(response.status).to eq(200)

          user.reload
          expect(user.user_status).not_to be_nil
          expect(user.user_status.emoji).to eq(status[:emoji])
          expect(user.user_status.description).to eq(status[:description])
        end

        it "updates another user's status" do
          user.set_status!("off to dentist", "tooth")
          user.reload

          new_status = { emoji: "man_surfing", description: "surfing" }
          put "/u/#{user.username}.json", params: { status: new_status }
          expect(response.status).to eq(200)

          user.reload
          expect(user.user_status).not_to be_nil
          expect(user.user_status.emoji).to eq(new_status[:emoji])
          expect(user.user_status.description).to eq(new_status[:description])
        end

        it "clears another user's status" do
          user.set_status!("off to dentist", "tooth")
          user.reload

          put "/u/#{user.username}.json", params: { status: nil }
          expect(response.status).to eq(200)

          user.reload
          expect(user.user_status).to be_nil
        end
      end
    end

    context "when a plugin registers an editable user option" do
      before { sign_in(user) }

      after { DiscoursePluginRegistry.reset_register!(:editable_user_options) }

      it "saves the option" do
        Plugin::Instance.new.register_editable_user_option(:theme_key_seq)

        put "/u/#{user.username}.json", params: { theme_key_seq: 7 }

        expect(response.status).to eq(200)
        expect(user.user_option.reload.theme_key_seq).to eq(7)
      end
    end

    context "when a plugin introduces a users_controller_update_user_params modifier" do
      before { sign_in(user) }

      after { DiscoursePluginRegistry.clear_modifiers! }

      it "allows the plugin to modify the user params" do
        block_called = false

        plugin = Plugin::Instance.new
        plugin.register_modifier(
          :users_controller_update_user_params,
        ) do |result, current_user, params|
          block_called = true
          expect(current_user.id).to eq(user.id)
          result[:location] = params[:plugin_location_alias]
          result
        end

        put "/u/#{user.username}.json", params: { location: "abc", plugin_location_alias: "xyz" }

        expect(response.status).to eq(200)
        expect(user.reload.user_profile.location).to eq("xyz")
        expect(block_called).to eq(true)
      end
    end

    context "when a moderator edits another user's flair group" do
      fab!(:hidden_group) do
        Fabricate(
          :group,
          name: "ethics_board",
          visibility_level: Group.visibility_levels[:owners],
          flair_icon: "user-secret",
        )
      end
      fab!(:group_member) { Fabricate(:user, refresh_auto_groups: true) }

      before do
        hidden_group.add(group_member)
        sign_in(moderator)
      end

      it "does not apply or reveal the flair of a group the moderator cannot see" do
        put "/u/#{group_member.username}.json", params: { flair_group_id: hidden_group.id }

        expect(response.status).to eq(200)
        expect(response.parsed_body["user"]["flair_name"]).to be_nil
        expect(group_member.reload.flair_group_id).to be_nil
      end
    end
  end

  describe "#badge_title" do
    fab!(:badge)
    let(:user_badge) { BadgeGranter.grant(badge, user1) }

    it "requires login" do
      put "/u/#{user1.username}/preferences/badge_title.json", params: { user_badge_id: 1 }
      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("not_logged_in")
    end

    it "sets the user's title to the badge name if it is titleable" do
      sign_in(user1)

      put "/u/#{user1.username}/preferences/badge_title.json",
          params: {
            user_badge_id: user_badge.id,
          }

      expect(user1.reload.title).not_to eq(badge.display_name)
      badge.update allow_title: true

      put "/u/#{user1.username}/preferences/badge_title.json",
          params: {
            user_badge_id: user_badge.id,
          }

      expect(user1.reload.title).to eq(badge.display_name)
      expect(user1.user_profile.granted_title_badge_id).to eq(badge.id)

      badge.update allow_title: false

      put "/u/#{user1.username}/preferences/badge_title.json",
          params: {
            user_badge_id: user_badge.id,
          }

      user1.reload
      user1.user_profile.reload
      expect(user1.title).to eq("")
      expect(user1.user_profile.granted_title_badge_id).to eq(nil)
    end

    it "is not raising an erroring when user revokes title" do
      sign_in(user1)
      badge.update allow_title: true
      put "/u/#{user1.username}/preferences/badge_title.json",
          params: {
            user_badge_id: user_badge.id,
          }
      put "/u/#{user1.username}/preferences/badge_title.json", params: { user_badge_id: 0 }
      expect(response.status).to eq(200)
    end

    context "with overridden name" do
      fab!(:badge) { Fabricate(:badge, name: "Demogorgon", allow_title: true) }
      let(:user_badge) { BadgeGranter.grant(badge, user1) }

      before do
        I18n.backend.store_translations(:en, { badges: { demogorgon: { name: "D'Artagnan" } } })
        TranslationOverride.upsert!("en", "badges.demogorgon.name", "Boss")
      end

      it "uses the badge display name as user title" do
        sign_in(user1)

        put "/u/#{user1.username}/preferences/badge_title.json",
            params: {
              user_badge_id: user_badge.id,
            }
        expect(user1.reload.title).to eq(badge.display_name)
      end
    end
  end

  describe "#send_activation_email" do
    before do
      UsersController.any_instance.stubs(:honeypot_value).returns(nil)
      UsersController.any_instance.stubs(:challenge_value).returns(nil)
    end

    let(:post_user) do
      post "/u.json",
           params: {
             username: "osamatest",
             password: "strongpassword",
             email: "dsdsds@sasa.com",
           }

      User.find_by(username: "osamatest")
    end

    context "for an existing user" do
      context "for an activated account with email confirmed" do
        it "rejects an already activated account" do
          user = post_user
          email_token = Fabricate(:email_token, user: user).token
          EmailToken.confirm(email_token)

          post "/u/action/send_activation_email.json", params: { username: user.username }

          expect(response.status).to eq(409)
          expect(response.parsed_body["errors"]).to include(I18n.t("activation.activated"))
          expect(session[SessionController::ACTIVATE_USER_KEY]).to eq(nil)
        end
      end

      context "for an activated account with unconfirmed email" do
        it "sends an activation email" do
          user = post_user
          user.update!(active: true)
          Fabricate(:email_token, user: user)

          expect_enqueued_with(
            job: :critical_user_email,
            args: {
              type: :signup,
              to_address: user.email,
            },
          ) { post "/u/action/send_activation_email.json", params: { username: user.username } }

          expect(response.status).to eq(200)

          expect(session[SessionController::ACTIVATE_USER_KEY]).to eq(nil)
        end
      end

      context "when approval is enabled" do
        before { SiteSetting.must_approve_users = true }

        it "returns the approval error" do
          user = post_user
          user.update(active: true)
          user.save!
          Fabricate(:email_token, user: user1)
          post "/u/action/send_activation_email.json", params: { username: user.username }

          expect(response.status).to eq(403)
        end
      end

      describe "when user does not have a valid session" do
        it "rejects a non-staff request" do
          post "/u/action/send_activation_email.json", params: { username: user.username }
          expect(response.status).to eq(403)
        end

        it "allows staff to send the activation email" do
          sign_in(admin)
          user = Fabricate(:user, active: false)
          post "/u/action/send_activation_email.json", params: { username: user.username }
          expect(response.status).to eq(200)
        end
      end

      context "with a valid email_token" do
        it "sends the activation email" do
          user = post_user

          expect_enqueued_with(job: :critical_user_email, args: { type: :signup }) do
            post "/u/action/send_activation_email.json", params: { username: user.username }
          end

          expect(response.status).to eq(200)
          expect(session[SessionController::ACTIVATE_USER_KEY]).to eq(nil)
        end
      end

      context "without an existing email_token" do
        let(:user) { post_user }

        before do
          user.email_tokens.each { |t| t.destroy }
          user.reload
        end

        it "generates a new activation token" do
          expect {
            post "/u/action/send_activation_email.json", params: { username: user.username }
          }.to change { user.reload.email_tokens.count }.by(1)
        end

        it "sends the new activation email" do
          expect do
            post "/u/action/send_activation_email.json", params: { username: user.username }
          end.to change { Jobs::CriticalUserEmail.jobs.size }.by(1)

          expect(session[SessionController::ACTIVATE_USER_KEY]).to eq(nil)
        end
      end
    end

    context "when username does not exist" do
      it "does not send an activation email" do
        post "/u/action/send_activation_email.json", params: { username: "nopenopenopenope" }
        expect(response.status).to eq(403)
        expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
      end
    end

    it "does not reveal whether an email address belongs to an account" do
      SiteSetting.hide_email_address_taken = true

      responses =
        [user.email, "nobody@example.com"].map do |email|
          post "/u/action/send_activation_email.json", params: { username: email }
          [response.status, response.parsed_body]
        end

      expect(responses.map(&:first)).to eq([403, 403])
      expect(responses.map(&:last).uniq.size).to eq(1)
      expect(Jobs::CriticalUserEmail.jobs.size).to eq(0)
    end
  end

  describe "#pick_avatar" do
    context "with an associated account avatar" do
      subject(:pick_associated_avatar) do
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              type: "associated_account",
              associated_account_id: account.id,
            }
      end

      fab!(:custom_upload) { Fabricate(:upload, user: user1) }
      fab!(:provider_upload) { Fabricate(:upload, user: user1) }
      fab!(:account) do
        Fabricate(
          :user_associated_account,
          user: user1,
          provider_name: "google_oauth2",
          avatar_upload_id: provider_upload.id,
        )
      end

      before do
        SiteSetting.google_oauth2_client_id = "client-id"
        SiteSetting.google_oauth2_client_secret = "client-secret"
        SiteSetting.enable_google_oauth2_logins = true
        user1.user_avatar.update!(custom_upload_id: custom_upload.id)
        user1.update!(uploaded_avatar_id: custom_upload.id)
        sign_in(user1)
      end

      it "selects the associated account without replacing the uploaded picture" do
        pick_associated_avatar

        expect(response).to be_successful
        expect(user1.reload.uploaded_avatar_id).to eq(provider_upload.id)
        expect(user1.user_avatar.reload.custom_upload_id).to eq(custom_upload.id)
        expect(user1.user_avatar.selected_user_associated_account_id).to eq(account.id)
      end

      it "rejects another user's associated account" do
        account.update!(user: another_user)

        pick_associated_avatar

        expect(response).to be_unprocessable
        expect(user1.reload.uploaded_avatar_id).to eq(custom_upload.id)
      end

      it "rejects an associated account without a cached avatar" do
        account.update!(avatar_upload_id: nil)

        pick_associated_avatar

        expect(response).to be_unprocessable
        expect(user1.reload.uploaded_avatar_id).to eq(custom_upload.id)
      end

      it "rejects an associated account when its provider is disabled" do
        SiteSetting.enable_google_oauth2_logins = false

        pick_associated_avatar

        expect(response).to be_unprocessable
        expect(user1.reload.uploaded_avatar_id).to eq(custom_upload.id)
      end

      it "rejects associated account selection when uploads are restricted" do
        SiteSetting.uploaded_avatars_allowed_groups = ""

        pick_associated_avatar

        expect(response).to be_unprocessable
        expect(user1.reload.uploaded_avatar_id).to eq(custom_upload.id)
      end

      it "rejects associated account selection when only presets are permitted" do
        SiteSetting.selectable_avatars = [custom_upload, provider_upload]
        SiteSetting.selectable_avatars_mode = "no_one"

        pick_associated_avatar

        expect(response).to be_unprocessable
        expect(user1.reload.uploaded_avatar_id).to eq(custom_upload.id)
      end

      it "stops following the provider when selecting another source" do
        {
          system: nil,
          custom: custom_upload.id,
          gravatar: custom_upload.id,
          current: provider_upload.id,
        }.each do |type, upload_id|
          user1.user_avatar.update!(selected_user_associated_account_id: account.id)
          user1.update!(uploaded_avatar_id: provider_upload.id)

          put "/u/#{user1.username}/preferences/avatar/pick.json",
              params: {
                type: type,
                upload_id: upload_id,
              }

          expect(response).to be_successful
          expect(user1.reload.uploaded_avatar_id).to eq(upload_id)
          expect(user1.user_avatar.reload.custom_upload_id).to eq(custom_upload.id)
          expect(user1.user_avatar.selected_user_associated_account_id).to be_nil
        end
      end

      it "rejects a current picture that is no longer selected" do
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              type: "current",
              upload_id: provider_upload.id,
            }

        expect(response).to be_unprocessable
        expect(user1.reload.uploaded_avatar_id).to eq(custom_upload.id)
      end
    end

    it "raises an error when not logged in" do
      put "/u/asdf/preferences/avatar/pick.json", params: { avatar_id: 1, type: "custom" }
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      before { sign_in(user1) }

      fab!(:upload) { Fabricate(:upload, user: user1) }

      it "raises an error when you don't have permission to toggle the avatar" do
        put "/u/#{another_user.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }

        expect(response).to be_forbidden
      end

      it "raises an error when discourse_connect_overrides_avatar is enabled" do
        SiteSetting.discourse_connect_overrides_avatar = true
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }

        expect(response.status).to eq(422)
      end

      it "raises an error when auth_overrides_avatar is enabled" do
        SiteSetting.auth_overrides_avatar = true
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }

        expect(response.status).to eq(422)
      end

      it "raises an error when trying to pick Gravatar when gravatars are not enabled" do
        SiteSetting.gravatar_enabled = false
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "gravatar",
            }

        expect(response.status).to eq(422)
      end

      it "raises an error when selecting the custom/uploaded avatar and uploaded_avatars_allowed_groups is disabled" do
        SiteSetting.uploaded_avatars_allowed_groups = ""
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }

        expect(response.status).to eq(422)
      end

      it "raises an error when selecting the custom/uploaded avatar and uploaded_avatars_allowed_groups is admin" do
        SiteSetting.uploaded_avatars_allowed_groups = "1"
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }
        expect(response.status).to eq(422)

        user1.update!(admin: true)
        Group.refresh_automatic_groups!
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }
        expect(response.status).to eq(200)
      end

      it "raises an error when selecting the custom/uploaded avatar and uploaded_avatars_allowed_groups is staff" do
        SiteSetting.uploaded_avatars_allowed_groups = "3"
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }
        expect(response.status).to eq(422)

        user1.update!(moderator: true)
        Group.refresh_automatic_groups!
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }
        expect(response.status).to eq(200)
      end

      it "raises an error when selecting the custom/uploaded avatar and uploaded_avatars_allowed_groups is a trust level" do
        SiteSetting.uploaded_avatars_allowed_groups = "13"
        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }
        expect(response.status).to eq(422)

        user1.change_trust_level!(TrustLevel[3])

        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "custom",
            }
        expect(response.status).to eq(200)
      end

      it "ignores the upload if picking a system avatar" do
        SiteSetting.uploaded_avatars_allowed_groups = ""
        another_upload = Fabricate(:upload)

        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: another_upload.id,
              type: "system",
            }

        expect(response.status).to eq(200)
        expect(user1.reload.uploaded_avatar_id).to eq(nil)
      end

      it "raises an error if the type is invalid" do
        SiteSetting.uploaded_avatars_allowed_groups = ""
        another_upload = Fabricate(:upload)

        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: another_upload.id,
              type: "x",
            }

        expect(response.status).to eq(422)
      end

      it "can successfully pick the system avatar" do
        put "/u/#{user1.username}/preferences/avatar/pick.json"

        expect(response.status).to eq(200)
        expect(user1.reload.uploaded_avatar_id).to eq(nil)
      end

      it "disables the use_site_small_logo_as_system_avatar setting when picking an avatar for the system user" do
        system_user = Discourse.system_user
        SiteSetting.use_site_small_logo_as_system_avatar = true
        another_upload = Fabricate(:upload, user: system_user)
        sign_in(system_user)

        put "/u/#{system_user.username}/preferences/avatar/pick.json",
            params: {
              upload_id: another_upload.id,
              type: "uploaded",
            }

        expect(response.status).to eq(200)
        expect(SiteSetting.use_site_small_logo_as_system_avatar).to eq(false)
      end

      it "can successfully pick a gravatar" do
        user1.user_avatar.update_columns(gravatar_upload_id: upload.id)

        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload.id,
              type: "gravatar",
            }

        expect(response.status).to eq(200)
        expect(user1.reload.uploaded_avatar_id).to eq(upload.id)
        expect(user1.user_avatar.reload.gravatar_upload_id).to eq(upload.id)
      end

      it "can not pick uploads that were not created by user" do
        upload2 = Fabricate(:upload)

        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: upload2.id,
              type: "custom",
            }

        expect(response.status).to eq(403)
      end

      it "can successfully pick a custom avatar" do
        events =
          DiscourseEvent.track_events do
            put "/u/#{user1.username}/preferences/avatar/pick.json",
                params: {
                  upload_id: upload.id,
                  type: "custom",
                }
          end

        expect(events.map { |event| event[:event_name] }).to include(:user_updated)
        expect(response.status).to eq(200)
        expect(user1.reload.uploaded_avatar_id).to eq(upload.id)
        expect(user1.user_avatar.reload.custom_upload_id).to eq(upload.id)
      end
    end

    context "when a moderator picks a secure upload belonging to the target user" do
      before do
        setup_s3
        SiteSetting.secure_uploads = true
        SiteSetting.authorized_extensions = "*"
        sign_in(moderator)
      end

      it "forbids using this image as an avatar" do
        pm_post = Fabricate(:private_message_post, user: user1)
        secure_upload = Fabricate(:upload, user: user1, secure: true, access_control_post: pm_post)

        expect(moderator.guardian.can_see_upload?(secure_upload)).to eq(false)

        put "/u/#{user1.username}/preferences/avatar/pick.json",
            params: {
              upload_id: secure_upload.id,
              type: "custom",
            }

        expect(response).to be_forbidden
        expect(user1.reload.uploaded_avatar_id).to be_nil
      end
    end
  end

  describe "#select_avatar" do
    it "raises an error when not logged in" do
      put "/u/asdf/preferences/avatar/select.json", params: { url: "https://meta.discourse.org" }
      expect(response).to be_forbidden
    end

    context "while logged in" do
      fab!(:avatar1, :upload)
      fab!(:avatar2, :upload)

      before do
        sign_in(user1)
        SiteSetting.selectable_avatars = [avatar1, avatar2]
        SiteSetting.selectable_avatars_mode = "no_one"
      end

      shared_examples "protecting an externally controlled avatar from preset selection" do
        it "rejects preset selection and preserves the existing avatar" do
          user1.update!(uploaded_avatar_id: avatar2.id)

          put "/u/#{user1.username}/preferences/avatar/select.json", params: { url: avatar1.url }

          expect(response).to be_unprocessable
          expect(user1.reload.uploaded_avatar_id).to eq(avatar2.id)
        end
      end

      context "with auth_overrides_avatar enabled" do
        before { SiteSetting.auth_overrides_avatar = true }

        include_examples "protecting an externally controlled avatar from preset selection"
      end

      context "with discourse_connect_overrides_avatar enabled" do
        before { SiteSetting.discourse_connect_overrides_avatar = true }

        include_examples "protecting an externally controlled avatar from preset selection"
      end

      it "raises an error when url is blank" do
        put "/u/#{user1.username}/preferences/avatar/select.json", params: { url: "" }
        expect(response).to be_unprocessable
      end

      it "raises an error when selectable avatars is disabled" do
        SiteSetting.selectable_avatars_mode = "disabled"

        put "/u/#{user1.username}/preferences/avatar/select.json", params: { url: avatar1.url }
        expect(response).to be_unprocessable
      end

      it "raises an error when selectable avatars is empty" do
        SiteSetting.selectable_avatars = ""

        put "/u/#{user1.username}/preferences/avatar/select.json", params: { url: avatar1.url }
        expect(response).to be_unprocessable
      end

      it "raises an error when url is not in selectable avatars list" do
        put "/u/#{user1.username}/preferences/avatar/select.json",
            params: {
              url: Fabricate(:upload).url,
            }
        expect(response).to be_unprocessable
      end

      it "selects raw and cooked preset URLs without replacing the uploaded picture" do
        custom_upload = Fabricate(:upload, user: user1)
        account = Fabricate(:user_associated_account, user: user1)
        user1.user_avatar.update!(custom_upload_id: custom_upload.id)

        { avatar1 => avatar1.url, avatar2 => UrlHelper.cook_url(avatar2.url) }.each do |avatar, url|
          user1.user_avatar.update!(selected_user_associated_account_id: account.id)

          events =
            DiscourseEvent.track_events do
              put "/u/#{user1.username}/preferences/avatar/select.json", params: { url: url }
            end

          expect(events.map { |event| event[:event_name] }).to include(:user_updated)
          expect(response).to be_successful
          expect(user1.reload.uploaded_avatar_id).to eq(avatar.id)
          expect(user1.user_avatar.reload.custom_upload_id).to eq(custom_upload.id)
          expect(user1.user_avatar.selected_user_associated_account_id).to be_nil
          expect(response.parsed_body["custom_avatar_template"]).to eq(
            User.avatar_template(user1.username, custom_upload.id),
          )
        end
      end

      it "disables the use_site_small_logo_as_system_avatar setting when picking an avatar for the system user" do
        system_user = Discourse.system_user
        SiteSetting.use_site_small_logo_as_system_avatar = true
        sign_in(system_user)

        put "/u/#{system_user.username}/preferences/avatar/select.json",
            params: {
              url: UrlHelper.cook_url(avatar1.url),
            }

        expect(response).to be_successful
        expect(system_user.user_avatar.reload.custom_upload_id).to be_nil
        expect(SiteSetting.use_site_small_logo_as_system_avatar).to eq(false)
      end
    end
  end

  describe "#destroy_user_image" do
    it "raises an error when not logged in" do
      delete "/u/asdf/preferences/user_image.json", params: { type: "profile_background" }
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      before { sign_in(user1) }

      it 'raises an error when you don\'t have permission to clear the profile background' do
        delete "/u/#{another_user.username}/preferences/user_image.json",
               params: {
                 type: "profile_background",
               }
        expect(response).to be_forbidden
      end

      it "requires the `type` param" do
        delete "/u/#{user1.username}/preferences/user_image.json"
        expect(response.status).to eq(400)
      end

      it "only allows certain `types`" do
        delete "/u/#{user1.username}/preferences/user_image.json", params: { type: "wat" }
        expect(response.status).to eq(400)
      end

      it "can clear the profile background" do
        delete "/u/#{user1.username}/preferences/user_image.json",
               params: {
                 type: "profile_background",
               }

        expect(user1.reload.profile_background_upload).to eq(nil)
        expect(response.status).to eq(200)
      end
    end
  end

  describe "#destroy" do
    it "raises an error when not logged in" do
      delete "/u/nobody.json"
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      before { sign_in(user1) }

      it "raises an error when you cannot delete your account" do
        UserDestroyer.any_instance.expects(:destroy).never
        stat = user1.user_stat
        stat.post_count = 3
        stat.save!
        delete "/u/#{user1.username}.json"
        expect(response).to be_forbidden
      end

      it "raises an error when you try to delete someone else's account" do
        UserDestroyer.any_instance.expects(:destroy).never
        delete "/u/#{another_user.username}.json"
        expect(response).to be_forbidden
      end

      it "deletes your account when you're allowed to" do
        UserDestroyer.any_instance.expects(:destroy).with(user1, anything).returns(user1)
        delete "/u/#{user1.username}.json"
        expect(response.status).to eq(200)
      end

      it "keeps other users' flags on a post you flagged first" do
        flagged_post = Fabricate(:post)
        PostActionCreator.inappropriate(user1, flagged_post)
        PostActionCreator.inappropriate(another_user, flagged_post)
        reviewable = flagged_post.reviewable_flag
        expect(reviewable.created_by_id).to eq(user1.id)

        delete "/u/#{user1.username}.json"
        expect(response.status).to eq(200)

        expect(reviewable.reload).to be_pending
        expect(reviewable.reviewable_scores.pending.pluck(:user_id)).to contain_exactly(
          another_user.id,
        )
      end
    end
  end

  describe "#notification_level" do
    it "raises an error when `notification_level` param is not a valid value" do
      sign_in(user)
      invalid_arg = "invalid"
      put "/u/#{user.username}/notification_level.json", params: { notification_level: invalid_arg }
      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to eq(
        I18n.t("notification_level.invalid_value", value: invalid_arg),
      )
    end
  end

  describe "#ignore" do
    it "raises an error when not logged in" do
      put "/u/#{user1.username}/notification_level.json", params: { notification_level: "" }
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      fab!(:user) { Fabricate(:user, trust_level: 2) }
      before { sign_in(user) }

      fab!(:ignored_user) { Fabricate(:ignored_user, user: user, ignored_user: another_user) }
      fab!(:muted_user) { Fabricate(:muted_user, user: user, muted_user: another_user) }

      context "when you can't change the notification" do
        fab!(:staff_user) { admin }

        it "ignoring includes a helpful error message" do
          put "/u/#{staff_user.username}/notification_level.json",
              params: {
                notification_level: "ignore",
              }
          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"][0]).to eq(I18n.t("notification_level.ignore_error"))
        end

        it "muting includes a helpful error message" do
          put "/u/#{staff_user.username}/notification_level.json",
              params: {
                notification_level: "mute",
              }
          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"][0]).to eq(I18n.t("notification_level.mute_error"))
        end
      end

      context "when changing notification level to normal" do
        it "changes notification level to normal" do
          put "/u/#{another_user.username}/notification_level.json",
              params: {
                notification_level: "normal",
              }
          expect(IgnoredUser.count).to eq(0)
          expect(MutedUser.count).to eq(0)
        end
      end

      context "when changing notification level to mute" do
        it "changes notification level to mute" do
          put "/u/#{another_user.username}/notification_level.json",
              params: {
                notification_level: "mute",
              }
          expect(IgnoredUser.count).to eq(0)
          expect(MutedUser.find_by(user_id: user.id, muted_user_id: another_user.id)).to be_present
        end

        it "does not allow admin to make a source user mute themself" do
          sign_in(admin)
          put "/u/#{user.username}/notification_level.json",
              params: {
                notification_level: "mute",
                acting_user_id: user.id,
              }
          expect(response).to have_http_status(:unprocessable_entity)
          expect(MutedUser.exists?(user_id: user.id, muted_user_id: user.id)).to eq(false)
        end
      end

      context "when changing notification level to ignore" do
        it "changes notification level to ignore" do
          put "/u/#{another_user.username}/notification_level.json",
              params: {
                notification_level: "ignore",
                expiring_at: 3.days.from_now,
              }
          expect(response.status).to eq(200)
          expect(MutedUser.count).to eq(0)
          expect(
            IgnoredUser.find_by(user_id: user.id, ignored_user_id: another_user.id),
          ).to be_present
        end

        it "allows admin to change the ignore status for a source user" do
          ignored_user.destroy!
          sign_in(Fabricate(:user, admin: true))
          put "/u/#{another_user.username}/notification_level.json",
              params: {
                notification_level: "ignore",
                acting_user_id: user.id,
                expiring_at: 3.days.from_now,
              }
          expect(response.status).to eq(200)
          expect(
            IgnoredUser.find_by(user_id: user.id, ignored_user_id: another_user.id),
          ).to be_present
        end

        it "allows admin to change the ignore status for a source user who cannot ignore" do
          ignored_user.destroy!
          user.change_trust_level!(TrustLevel[0])
          sign_in(admin)

          put "/u/#{another_user.username}/notification_level.json",
              params: {
                notification_level: "ignore",
                acting_user_id: user.id,
                expiring_at: 3.days.from_now,
              }

          expect(response).to have_http_status(:ok)
          expect(IgnoredUser.exists?(user_id: user.id, ignored_user_id: another_user.id)).to eq(
            true,
          )
        end

        it "does not allow admin to make a source user ignore themself" do
          sign_in(admin)
          put "/u/#{user.username}/notification_level.json",
              params: {
                notification_level: "ignore",
                acting_user_id: user.id,
                expiring_at: 3.days.from_now,
              }
          expect(response).to have_http_status(:unprocessable_entity)
          expect(IgnoredUser.exists?(user_id: user.id, ignored_user_id: user.id)).to eq(false)
        end

        it "rejects a missing or unparseable expiring_at and keeps the existing mute" do
          [nil, "garbage", "2020-13-45"].each do |expiring_at|
            put "/u/#{another_user.username}/notification_level.json",
                params: { notification_level: "ignore", expiring_at: }.compact

            expect(response).to have_http_status(:bad_request)
          end

          expect(MutedUser.exists?(muted_user.id)).to eq(true)
        end

        it "does not allow a regular user to change the ignore status for anyone but themself" do
          ignored_user.destroy!
          acting_user = Fabricate(:user)
          put "/u/#{another_user.username}/notification_level.json",
              params: {
                notification_level: "ignore",
                acting_user_id: acting_user.id,
                expiring_at: 3.days.from_now,
              }
          expect(response.status).to eq(422)
          expect(
            IgnoredUser.find_by(user_id: acting_user.id, ignored_user_id: another_user.id),
          ).to eq(nil)

          put "/u/#{another_user.username}/notification_level.json",
              params: {
                notification_level: "ignore",
                expiring_at: 3.days.from_now,
              }
          expect(response.status).to eq(200)
          expect(
            IgnoredUser.find_by(user_id: user.id, ignored_user_id: another_user.id),
          ).to be_present
        end

        context "when expiring_at param is set" do
          it "changes notification level to ignore" do
            freeze_time do
              expiring_at = 3.days.from_now
              put "/u/#{another_user.username}/notification_level.json",
                  params: {
                    notification_level: "ignore",
                    expiring_at: expiring_at,
                  }

              ignored_user = IgnoredUser.find_by(user_id: user.id, ignored_user_id: another_user.id)
              expect(ignored_user).to be_present
              expect(ignored_user.expiring_at.to_i).to eq(expiring_at.to_i)
              expect(MutedUser.count).to eq(0)
            end
          end
        end
      end
    end
  end

  describe "for user with period in username" do
    fab!(:user_with_period) { Fabricate(:user, username: "myname.test") }

    it "still works" do
      sign_in(user_with_period)
      UserDestroyer
        .any_instance
        .expects(:destroy)
        .with(user_with_period, anything)
        .returns(user_with_period)
      delete "/u/#{user_with_period.username}", xhr: true
      expect(response.status).to eq(200)
    end
  end

  describe "#my_redirect" do
    it "redirects if the user is not logged in" do
      get "/my/wat"
      expect(response).to redirect_to("/login-preferences")
      expect(response.cookies).to have_key("destination_url")
      expect(response.cookies["destination_url"]).to eq("/my/wat")
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    context "when the user is logged in" do
      before { sign_in(user1) }

      it "does not redirect to an invalid path" do
        get "/my/wat/..password.txt"
        expect(response).not_to be_redirect
      end

      it "redirects to a valid path" do
        get "/my/preferences"
        expect(response).to redirect_to("/u/#{user1.username}/preferences")
      end

      it "permits forward slashes" do
        get "/my/activity/posts"
        expect(response).to redirect_to("/u/#{user1.username}/activity/posts")
      end

      it "correctly redirects for Unicode usernames" do
        SiteSetting.unicode_usernames = true
        user = sign_in(Fabricate(:unicode_user))

        get "/my/preferences"
        expect(response).to redirect_to("/u/#{user.encoded_username}/preferences")
      end

      it "works with mixed case params" do
        group = Fabricate(:group, name: "MyGroup")
        group.add(user1)
        group.save

        sign_in(user1)

        get "/my/messages/group/#{group.name}"
        expect(response).to redirect_to("/u/#{user1.username}/messages/group/#{group.name}")
      end

      it "works with alphanumeric params" do
        get "/my/messages/tags/example-123"
        expect(response).to redirect_to("/u/#{user1.username}/messages/tags/example-123")
      end
    end
  end

  describe "#check_emails" do
    it "raises an error when not logged in" do
      get "/u/zogstrip/emails.json"
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      let(:sign_in_admin) { sign_in(admin) }

      it "raises an error when you aren't allowed to check emails" do
        sign_in(Fabricate(:user))
        get "/u/#{Fabricate(:user).username}/emails.json"
        expect(response).to be_forbidden
      end

      it "returns emails and associated_accounts for self" do
        Fabricate(:email_change_request, user: user1)
        sign_in(user)

        get "/u/#{user.username}/emails.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["email"]).to eq(user.email)
        expect(json["secondary_emails"]).to eq(user.secondary_emails)
        expect(json["unconfirmed_emails"]).to eq(user.unconfirmed_emails)
        expect(json["associated_accounts"]).to eq([])
      end

      it "returns emails and associated_accounts when you're allowed to see them" do
        Fabricate(:email_change_request, user: user1)
        sign_in_admin

        get "/u/#{user.username}/emails.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["email"]).to eq(user.email)
        expect(json["secondary_emails"]).to eq(user.secondary_emails)
        expect(json["unconfirmed_emails"]).to eq(user.unconfirmed_emails)
        expect(json["associated_accounts"]).to eq([])
      end

      it "works on inactive users" do
        inactive_user = Fabricate(:user, active: false)
        Fabricate(:email_change_request, user: inactive_user)
        sign_in_admin

        get "/u/#{inactive_user.username}/emails.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["email"]).to eq(inactive_user.email)
        expect(json["secondary_emails"]).to eq(inactive_user.secondary_emails)
        expect(json["unconfirmed_emails"]).to eq(inactive_user.unconfirmed_emails)
        expect(json["associated_accounts"]).to eq([])
      end
    end
  end

  describe "#check_sso_email" do
    it "raises an error when not logged in" do
      get "/u/zogstrip/sso-email.json"
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      let(:sign_in_admin) { sign_in(admin) }

      it "raises an error when you aren't allowed to check sso email" do
        sign_in(Fabricate(:user))
        get "/u/#{user1.username}/sso-email.json"
        expect(response).to be_forbidden
      end

      it "prevents moderators from checking sso email" do
        SiteSetting.moderators_view_sso_details = true
        sign_in(moderator)

        get "/u/#{user1.username}/sso-email.json"

        expect(response).to be_forbidden
      end

      it "returns emails and associated_accounts when you're allowed to see them" do
        user1.single_sign_on_record =
          SingleSignOnRecord.create(
            user_id: user1.id,
            external_email: "foobar@example.com",
            external_id: "example",
            last_payload: "looks good",
          )
        sign_in_admin

        get "/u/#{user1.username}/sso-email.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["email"]).to eq("foobar@example.com")
      end
    end
  end

  describe "#check_sso_payload" do
    it "raises an error when not logged in" do
      get "/u/zogstrip/sso-payload.json"
      expect(response.status).to eq(403)
    end

    context "while logged in" do
      let(:sign_in_admin) { sign_in(admin) }

      it "raises an error when you aren't allowed to check sso payload" do
        sign_in(Fabricate(:user))
        get "/u/#{user1.username}/sso-payload.json"
        expect(response).to be_forbidden
      end

      it "prevents moderators from checking sso payload" do
        SiteSetting.moderators_view_sso_details = true
        sign_in(moderator)

        get "/u/#{user1.username}/sso-payload.json"

        expect(response).to be_forbidden
      end

      it "returns SSO payload when you're allowed to see" do
        user1.single_sign_on_record =
          SingleSignOnRecord.create(
            user_id: user1.id,
            external_email: "foobar@example.com",
            external_id: "example",
            last_payload: "foobar",
          )
        sign_in_admin

        get "/u/#{user1.username}/sso-payload.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["payload"]).to eq("foobar")
      end
    end
  end

  describe "#update_primary_email" do
    let(:user_email) { user1.primary_email }

    fab!(:other_email) { Fabricate(:secondary_email, user: user1) }

    it "requires login" do
      put "/u/#{user1.username}/preferences/primary-email.json",
          params: {
            email: other_email.email,
          }
      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("not_logged_in")
    end

    context "when logged in" do
      before do
        SiteSetting.email_editable = true

        sign_in(user1)
      end

      it "invalidates password reset links for a demoted primary email" do
        old_email = user1.email
        new_primary_email = other_email.email
        password_reset_token =
          Fabricate(
            :email_token,
            user: user1,
            email: old_email,
            scope: EmailToken.scopes[:password_reset],
          ).token

        put "/u/#{user1.username}/preferences/primary-email.json",
            params: {
              email: new_primary_email,
            }

        expect(response.status).to eq(200)
        expect(user1.reload.email).to eq(new_primary_email)

        sign_out
        new_password = SecureRandom.hex
        put "/u/password-reset/#{password_reset_token}.json", params: { password: new_password }

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq(false)
        expect(response.parsed_body["message"]).to eq(
          I18n.t("password_reset.no_token", base_url: Discourse.base_url),
        )
        expect(user1.reload.emails).to contain_exactly(old_email, new_primary_email)
        expect(user1.confirm_password?(new_password)).to eq(false)
      end

      it "changes user's primary email" do
        put "/u/#{user1.username}/preferences/primary-email.json",
            params: {
              email: user_email.email,
            }
        expect(response.status).to eq(200)
        expect(user_email.reload.primary).to eq(true)
        expect(other_email.reload.primary).to eq(false)

        event =
          DiscourseEvent
            .track_events do
              expect {
                put "/u/#{user1.username}/preferences/primary-email.json",
                    params: {
                      email: other_email.email,
                    }
              }.to change {
                UserHistory.where(
                  action: UserHistory.actions[:update_email],
                  acting_user_id: user1.id,
                ).count
              }.by(1)
            end
            .last

        expect(response.status).to eq(200)
        expect(user_email.reload.primary).to eq(false)
        expect(other_email.reload.primary).to eq(true)

        expect(event[:event_name]).to eq(:user_updated)
        expect(event[:params].first).to eq(user1)
      end
    end
  end

  describe "#destroy_email" do
    fab!(:user_email) { user1.primary_email }
    fab!(:other_email) { Fabricate(:secondary_email, user: user1) }

    it "requires login" do
      delete "/u/#{user1.username}/preferences/email.json", params: { email: other_email.email }
      expect(response.status).to eq(403)
      expect(response.parsed_body["error_type"]).to eq("not_logged_in")
    end

    it "prevents a moderator from destroying another user's secondary email" do
      SiteSetting.email_editable = true
      admin_secondary_email = Fabricate(:secondary_email, user: admin)
      sign_in(moderator)

      expect {
        delete "/u/#{admin.username}/preferences/email.json",
               params: {
                 email: admin_secondary_email.email,
               }
      }.not_to change { UserEmail.exists?(admin_secondary_email.id) }

      expect(response).to be_forbidden
      expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
    end

    context "when logged in" do
      before do
        SiteSetting.email_editable = true

        sign_in(user1)
      end

      it "can destroy secondary emails" do
        delete "/u/#{user1.username}/preferences/email.json", params: { email: user_email.email }
        expect(response.status).to eq(428)
        expect(user1.reload.user_emails.pluck(:email)).to contain_exactly(
          user_email.email,
          other_email.email,
        )

        event =
          DiscourseEvent
            .track_events do
              expect {
                delete "/u/#{user1.username}/preferences/email.json",
                       params: {
                         email: other_email.email,
                       }
              }.to change {
                UserHistory.where(
                  action: UserHistory.actions[:destroy_email],
                  acting_user_id: user1.id,
                ).count
              }.by(1)
            end
            .last

        expect(response.status).to eq(200)
        expect(user1.reload.user_emails.pluck(:email)).to contain_exactly(user_email.email)

        expect(event[:event_name]).to eq(:user_updated)
        expect(event[:params].first).to eq(user1)
      end

      it "can destroy unconfirmed emails" do
        request_1 =
          EmailChangeRequest.create!(
            user: user1,
            new_email: user_email.email,
            change_state: EmailChangeRequest.states[:authorizing_new],
          )

        EmailChangeRequest.create!(
          user: user1,
          new_email: other_email.email,
          change_state: EmailChangeRequest.states[:authorizing_new],
        )

        EmailChangeRequest.create!(
          user: user1,
          new_email: other_email.email,
          change_state: EmailChangeRequest.states[:authorizing_new],
        )

        delete "/u/#{user1.username}/preferences/email.json", params: { email: other_email.email }

        expect(user1.user_emails.pluck(:email)).to contain_exactly(
          user_email.email,
          other_email.email,
        )
        expect(user1.email_change_requests).to contain_exactly(request_1)
      end

      it "destroys associated email tokens and email change requests" do
        new_email = "new.n.cool@example.com"
        updater = EmailUpdater.new(guardian: user1.guardian, user: user1)
        updater.change_to(new_email)

        email_token = updater.change_req.new_email_token
        expect(email_token).to be_present

        delete "/u/#{user1.username}/preferences/email.json", params: { email: new_email }

        expect(EmailToken.find_by(id: email_token.id)).to eq(nil)
        expect(EmailChangeRequest.find_by(id: updater.change_req.id)).to eq(nil)
      end
    end
  end
end
