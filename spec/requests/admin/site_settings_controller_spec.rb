# frozen_string_literal: true
RSpec.describe Admin::SiteSettingsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def secret_setting
    response.parsed_body["site_settings"].find do |setting|
      setting["setting"] == "discourse_connect_secret"
    end
  end

  describe "#index" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns valid info" do
        get "/admin/site_settings.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["site_settings"].length).to be > 100

        locale = json["site_settings"].select { |s| s["setting"] == "default_locale" }

        expect(locale.length).to eq(1)
      end

      it "does not return hidden site settings" do
        get "/admin/site_settings.json"
        expect(response.status).to eq(200)
        expect(
          response.parsed_body["site_settings"].find { |s| s["setting"] == "max_category_nesting" },
        ).to be_nil
      end

      # parity: settings.depends-on.payload
      it "returns the mobile footer tabs setting with its experimental dependency" do
        setting_name = "mobile_footer_navigation_tabs"
        SiteSetting.mobile_footer_navigation = true
        group = Fabricate(:group)
        Fabricate(:site_setting_group, name: "mobile_footer_navigation", group_ids: group.id.to_s)
        expect(UpcomingChanges.enabled_for_user?(:mobile_footer_navigation, admin)).to eq(false)

        get "/admin/site_settings.json"
        setting =
          response.parsed_body["site_settings"].find { |row| row["setting"] == setting_name }
        expect(setting).to include(
          "list_type" => "mobile_footer_tabs",
          "primary_area" => "navigation",
          "depends_on" => ["mobile_footer_navigation"],
          "depends_on_values" => {
            "mobile_footer_navigation" => ["true"],
          },
          "depends_behavior" => "hidden",
          "depends_on_upcoming_change_values" => {
            "mobile_footer_navigation" => true,
          },
        )
      end

      it "does not return settings from non-configurable plugins" do
        SiteSetting::SAMPLE_TEST_PLUGIN.stubs(:configurable?).returns(false)

        get "/admin/site_settings.json"

        expect(response.status).to eq(200)
        site_setting_names =
          response.parsed_body["site_settings"].map { |setting| setting["setting"] }
        expect(site_setting_names).not_to include("plugin_setting")
      end

      context "with secret site settings" do
        before do
          SiteSetting.discourse_connect_url = "https://idp.example.com/sso"
          SiteSetting.discourse_connect_secret = "shjkfdhsfkjh2"
        end

        it "returns the value and default to an admin browser session" do
          get "/admin/site_settings.json"

          expect(secret_setting["value"]).to eq("shjkfdhsfkjh2")
          expect(secret_setting["default"]).to eq("")
          expect(secret_setting["secret"]).to eq(true)
        end
      end
    end

    context "when authenticated with an all-users read-only API key" do
      let(:api_key) { Fabricate(:read_only_api_key, user: nil, created_by: admin) }

      let(:api_headers) { { "Api-Key" => api_key.key, "Api-Username" => admin.username } }

      before do
        SiteSetting.discourse_connect_url = "https://idp.example.com/sso"
        SiteSetting.discourse_connect_secret = "shjkfdhsfkjh2"
        SiteSetting.enable_discourse_connect = true
      end

      it "does not expose the value or default of secret site settings" do
        get "/admin/site_settings.json", headers: api_headers

        expect(response.status).to eq(200)
        expect(secret_setting["secret"]).to eq(true)
        expect(secret_setting["value"]).to be_nil
        expect(secret_setting["default"]).to be_nil
      end

      it "does not expose the value or default of secret site settings to a read-scoped user API key" do
        user_api_key =
          UserApiKey.create!(user_id: admin.id, scopes: [UserApiKeyScope.new(name: "read")])

        get "/admin/site_settings.json", headers: { "User-Api-Key" => user_api_key.key }

        expect(response.status).to eq(200)
        expect(secret_setting["secret"]).to eq(true)
        expect(secret_setting["value"]).to be_nil
        expect(secret_setting["default"]).to be_nil
      end

      it "still serializes non-secret site settings as an admin browser session does" do
        get "/admin/site_settings.json", headers: api_headers

        title = response.parsed_body["site_settings"].find { |s| s["setting"] == "title" }
        expect(title["value"]).to eq(SiteSetting.title)
        expect(title["default"]).to eq(SiteSetting.defaults.get(:title).to_s)
      end
    end

    shared_examples "site settings inaccessible" do
      it "denies access with a 404 response" do
        get "/admin/site_settings.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "site settings inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "site settings inaccessible"
    end
  end

  describe "#user_count" do
    fab!(:staged_user, :staged)
    let(:tracking) { NotificationLevels.all[:tracking] }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "returns 404 when site_setting_id is not a valid site setting" do
        put "/admin/site_settings/default_scopes/user_count.json", params: { default_scopes: "" }

        expect(response.status).to eq(404)
      end

      # parity: user-defaults.backfill.user-count
      it "returns the affected user count for a default-category change" do
        category_id = Fabricate(:category).id

        put "/admin/site_settings/default_categories_watching/user_count.json",
            params: {
              default_categories_watching: category_id,
            }

        expect(response.parsed_body["user_count"]).to eq(User.real.where(staged: false).count)

        CategoryUser.create!(category_id: category_id, notification_level: tracking, user: user)

        put "/admin/site_settings/default_categories_watching/user_count.json",
            params: {
              default_categories_watching: category_id,
            }

        expect(response.parsed_body["user_count"]).to eq(User.real.where(staged: false).count - 1)
      end

      it "returns the affected user count for a default-tag change" do
        tag = Fabricate(:tag)

        put "/admin/site_settings/default_tags_watching/user_count.json",
            params: {
              default_tags_watching: tag.name,
            }

        expect(response.parsed_body["user_count"]).to eq(User.real.where(staged: false).count)

        TagUser.create!(tag_id: tag.id, notification_level: tracking, user: user)

        put "/admin/site_settings/default_tags_watching/user_count.json",
            params: {
              default_tags_watching: tag.name,
            }

        expect(response.parsed_body["user_count"]).to eq(User.real.where(staged: false).count - 1)
      end

      context "for sidebar defaults" do
        it "returns the right count for the default_navigation_menu_categories site setting" do
          category = Fabricate(:category)

          put "/admin/site_settings/default_navigation_menu_categories/user_count.json",
              params: {
                default_navigation_menu_categories: "#{category.id}",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["user_count"]).to eq(User.real.not_staged.count)
        end

        it "returns the right count for the default_navigation_menu_tags site setting" do
          tag = Fabricate(:tag)

          put "/admin/site_settings/default_navigation_menu_tags/user_count.json",
              params: {
                default_navigation_menu_tags: "#{tag.name}",
              }

          expect(response.status).to eq(200)
          expect(response.parsed_body["user_count"]).to eq(User.real.not_staged.count)
        end
      end

      context "with user options" do
        def expect_user_count(
          site_setting_name:,
          user_setting_name:,
          current_site_setting_value:,
          new_site_setting_value:,
          current_user_setting_value: nil,
          new_user_setting_value: nil
        )
          current_user_setting_value ||= current_site_setting_value
          new_user_setting_value ||= new_site_setting_value

          SiteSetting.public_send("#{site_setting_name}=", current_site_setting_value)
          UserOption.human_users.update_all(user_setting_name => current_user_setting_value)
          user_count = User.human_users.count

          # Correctly counts users when all of them have default value
          put "/admin/site_settings/#{site_setting_name}/user_count.json",
              params: {
                site_setting_name => new_site_setting_value,
              }
          expect(response.parsed_body["user_count"]).to eq(user_count)

          # Correctly counts users when one of them already has new value
          user.user_option.update!(user_setting_name => new_user_setting_value)
          put "/admin/site_settings/#{site_setting_name}/user_count.json",
              params: {
                site_setting_name => new_site_setting_value,
              }
          expect(response.parsed_body["user_count"]).to eq(user_count - 1)

          # Correctly counts users when site setting value has been changed
          SiteSetting.public_send("#{site_setting_name}=", new_site_setting_value)
          put "/admin/site_settings/#{site_setting_name}/user_count.json",
              params: {
                site_setting_name => current_site_setting_value,
              }
          expect(response.parsed_body["user_count"]).to eq(1)
        end

        it "returns the affected user count for a boolean setting" do
          expect_user_count(
            site_setting_name: "default_other_external_links_in_new_tab",
            user_setting_name: "external_links_in_new_tab",
            current_site_setting_value: false,
            new_site_setting_value: true,
          )
        end

        it "returns the affected user count for text_size_key" do
          expect_user_count(
            site_setting_name: "default_text_size",
            user_setting_name: "text_size_key",
            current_site_setting_value: "normal",
            new_site_setting_value: "larger",
            current_user_setting_value: UserOption.text_sizes[:normal],
            new_user_setting_value: UserOption.text_sizes[:larger],
          )
        end

        it "returns the affected user count for title_count_mode_key" do
          expect_user_count(
            site_setting_name: "default_title_count_mode",
            user_setting_name: "title_count_mode_key",
            current_site_setting_value: "notifications",
            new_site_setting_value: "contextual",
            current_user_setting_value: UserOption.title_count_modes[:notifications],
            new_user_setting_value: UserOption.title_count_modes[:contextual],
          )
        end
      end
    end

    shared_examples "user counts inaccessible" do
      it "denies access with a 404 response" do
        category_id = Fabricate(:category).id

        put "/admin/site_settings/default_categories_watching/user_count.json",
            params: {
              default_categories_watching: category_id,
            }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "user counts inaccessible"
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      include_examples "user counts inaccessible"
    end
  end

  describe "#update" do
    it "preserves saved language choices when languages are removed and restored" do
      sign_in(admin)
      SiteSetting.allowed_user_locales = "fr|ja"
      member = Fabricate(:user, locale: "ja")

      put "/admin/site_settings/allowed_user_locales.json", params: { allowed_user_locales: "fr" }

      expect(response.status).to eq(204)
      expect(member.reload.locale).to eq("ja")
      expect(member.effective_locale).to eq("en")

      put "/admin/site_settings/bulk_update.json",
          params: {
            settings: {
              allowed_user_locales: {
                value: "fr|ja",
              },
            },
          }

      expect(response.status).to eq(204)
      expect(member.reload.locale).to eq("ja")
      expect(member.effective_locale).to eq("ja")

      put "/admin/site_settings/allowed_user_locales.json", params: { allowed_user_locales: "" }

      expect(response.status).to eq(204)
      expect(member.reload.locale).to eq("ja")
      expect(member.effective_locale).to eq("en")
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      it "rejects content translation languages outside the allowed interface languages" do
        SiteSetting.allowed_user_locales = "fr"

        put "/admin/site_settings/content_localization_supported_locales.json",
            params: {
              content_localization_supported_locales: "ja",
            }

        expect(response.status).to eq(422)
        expect(SiteSetting.content_localization_supported_locales).to eq("")
        expect(response.parsed_body["errors"].first).to include("ja", "allowed_user_locales")

        put "/admin/site_settings/content_localization_supported_locales.json",
            params: {
              content_localization_supported_locales: "en|fr",
            }

        expect(response.status).to eq(204)
        expect(SiteSetting.content_localization_supported_locales).to eq("en|fr")
      end

      it "keeps translation targets allowed until they are removed" do
        SiteSetting.allowed_user_locales = "fr|ja"
        SiteSetting.content_localization_supported_locales = "ja"

        put "/admin/site_settings/allowed_user_locales.json", params: { allowed_user_locales: "fr" }

        expect(response.status).to eq(422)
        expect(SiteSetting.allowed_user_locales).to eq("fr|ja")
        expect(SiteSetting.content_localization_supported_locales).to eq("ja")
        expect(response.parsed_body["errors"].first).to include(
          "ja",
          "content_localization_supported_locales",
        )

        put "/admin/site_settings/content_localization_supported_locales.json",
            params: {
              content_localization_supported_locales: "",
            }
        expect(response.status).to eq(204)

        put "/admin/site_settings/allowed_user_locales.json", params: { allowed_user_locales: "" }
        expect(response.status).to eq(204)
        expect(SiteSetting.allowed_user_locales).to eq("")
      end

      it "sets the value when the param is present" do
        put "/admin/site_settings/title.json", params: { title: "hello" }
        expect(response.status).to eq(204)
        expect(SiteSetting.title).to eq("hello")
      end

      # parity: settings-save.archived
      it "only lets an archived site turn archiving off" do
        SiteSetting.site_archived = true

        put "/admin/site_settings/title.json", params: { title: "hello" }
        expect(response.status).to eq(503)
        expect(SiteSetting.title).not_to eq("hello")

        put "/admin/site_settings/site_archived.json", params: { site_archived: false }
        expect(response.status).to eq(204)
        expect(SiteSetting.site_archived).to eq(false)
      end

      it "filters the value of secret settings out of the logged request parameters" do
        secret = "s3cr3t-mandrill-value"

        put "/admin/site_settings/mandrill_authentication_key.json",
            params: {
              mandrill_authentication_key: secret,
            }

        expect(response.status).to eq(204)
        expect(SiteSetting.mandrill_authentication_key).to eq(secret)
        expect(response.request.filtered_parameters["mandrill_authentication_key"]).to eq(
          "[FILTERED]",
        )
      end

      it "filters the value of secret settings out of the logged request parameters when bulk updating" do
        secret = "s3cr3t-mandrill-value"

        put "/admin/site_settings/bulk_update.json",
            params: {
              settings: {
                mandrill_authentication_key: {
                  value: secret,
                },
              },
            }

        expect(response.status).to eq(204)
        expect(SiteSetting.mandrill_authentication_key).to eq(secret)
        expect(response.request.filtered_parameters["settings"]).to eq(
          { "mandrill_authentication_key" => "[FILTERED]" },
        )
      end

      it "keeps logging the value of non-secret settings" do
        put "/admin/site_settings/title.json", params: { title: "loggable-title" }

        expect(response.status).to eq(204)
        expect(response.request.filtered_parameters["title"]).to eq("loggable-title")
      end

      # parity: settings-save.bulk.updates
      it "bulk updates settings" do
        put "/admin/site_settings/bulk_update.json",
            params: {
              settings: {
                title: {
                  value: "hello",
                },
                site_description: {
                  value: "world",
                },
              },
            }
        expect(response.status).to eq(204)
        expect(SiteSetting.title).to eq("hello")
        expect(SiteSetting.site_description).to eq("world")
      end

      it "throws an error for hard deprecated settings" do
        stub_deprecated_settings!(override: false) do
          put "/admin/site_settings/old_one.json", params: { old_one: true }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to contain_exactly(
            "The following settings are deprecated: old_one. Use new_one instead",
          )
        end
      end

      it "works for soft deprecated settings" do
        stub_deprecated_settings!(override: true) do
          put "/admin/site_settings/old_one.json", params: { old_one: true }

          expect(response.status).to eq(204)
          expect(SiteSetting.new_one).to eq(true)
        end
      end

      it "throws an error when the parameter is not a configurable site setting" do
        put "/admin/site_settings/clear_cache!.json",
            params: {
              clear_cache!: "",
              update_existing_user: true,
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          "No setting named 'clear_cache!' exists",
        )
      end

      it "throws an error when trying to change a deprecated setting with override = false" do
        SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_4]
        put "/admin/site_settings/enable_personal_messages.json",
            params: {
              enable_personal_messages: false,
            }

        expect(response.status).to eq(422)
        expect(SiteSetting.personal_message_enabled_groups).to eq(
          "1|2|#{Group::AUTO_GROUPS[:trust_level_4]}",
        )
      end

      it "allows value to be a blank string" do
        put "/admin/site_settings/title.json", params: { title: "" }
        expect(response.status).to eq(204)
        expect(SiteSetting.title).to eq("")
      end

      it "allows value to be a blank string for selectable_avatars" do
        SiteSetting.selectable_avatars = [Fabricate(:image_upload)]
        put "/admin/site_settings/selectable_avatars.json", params: { selectable_avatars: "" }
        expect(response.status).to eq(204)
        expect(SiteSetting.selectable_avatars).to eq([])
      end

      it "sanitizes integer values" do
        put "/admin/site_settings/suggested_topics.json", params: { suggested_topics: "1,000" }

        expect(response.status).to eq(204)
        expect(SiteSetting.suggested_topics).to eq(1000)
      end

      it "sanitizes file_size_restriction values" do
        put "/admin/site_settings/max_image_size_kb.json", params: { max_image_size_kb: "4096" }

        expect(response.status).to eq(204)
        expect(SiteSetting.max_image_size_kb).to eq(4096)
      end

      it "sanitizes negative integer values correctly" do
        put "/admin/site_settings/pending_users_reminder_delay_minutes.json",
            params: {
              pending_users_reminder_delay_minutes: "-1",
            }

        expect(response.status).to eq(204)
        expect(SiteSetting.pending_users_reminder_delay_minutes).to eq(-1)
      end

      context "with default user options" do
        fab!(:user1, :user)
        fab!(:user2, :user)

        # parity: user-defaults.backfill.update-existing
        it "updates every existing user option" do
          SiteSetting.default_email_in_reply_to = true

          user2.user_option.email_in_reply_to = true
          user2.user_option.save!

          put "/admin/site_settings/default_email_in_reply_to.json",
              params: {
                default_email_in_reply_to: false,
                update_existing_user: true,
              }

          user2.reload
          expect(user2.user_option.email_in_reply_to).to eq(false)
        end

        # parity: user-defaults.backfill.skip-existing
        it "does not update existing user options" do
          expect {
            put "/admin/site_settings/default_email_in_reply_to.json",
                params: {
                  default_email_in_reply_to: false,
                }
          }.not_to change { UserOption.where(email_in_reply_to: false).count }
        end

        it "changes the digest frequency without turning digests back on" do
          SiteSetting.default_email_digest_frequency = 10_080
          subscribed = Fabricate(:user).user_option
          unsubscribed = Fabricate(:user).user_option
          unsubscribed.update!(email_digests: false)

          put "/admin/site_settings/default_email_digest_frequency/user_count.json",
              params: {
                default_email_digest_frequency: 1440,
              }
          expect(response.parsed_body["user_count"]).to eq(
            UserOption.human_users.where(digest_after_minutes: 10_080, email_digests: true).count,
          )

          put "/admin/site_settings/default_email_digest_frequency.json",
              params: {
                default_email_digest_frequency: 1440,
                update_existing_user: true,
              }

          expect(subscribed.reload).to have_attributes(
            email_digests: true,
            digest_after_minutes: 1440,
          )
          expect(unsubscribed.reload).to have_attributes(
            email_digests: false,
            digest_after_minutes: 10_080,
          )
        end

        it "turns digests off and on along with a default of never" do
          SiteSetting.default_email_digest_frequency = 10_080
          user_option = Fabricate(:user).user_option

          [[0, false], [1440, true]].each do |frequency, email_digests|
            put "/admin/site_settings/default_email_digest_frequency.json",
                params: {
                  default_email_digest_frequency: frequency,
                  update_existing_user: true,
                }

            expect(user_option.reload).to have_attributes(
              email_digests:,
              digest_after_minutes: frequency,
            )
          end
        end
      end

      context "when updating default navigation menu categories and tags" do
        it "does not enqueue the backfilling job if update_existing_user param is not present" do
          expect_not_enqueued_with(job: :backfill_sidebar_site_settings) do
            put "/admin/site_settings/default_navigation_menu_categories.json",
                params: {
                  default_navigation_menu_categories: "1|2",
                }

            expect(response.status).to eq(204)
          end
        end

        it "enqueues the backfilling job if update_existing_user param is present when updating default navigation menu tags" do
          SiteSetting.default_navigation_menu_tags = "tag3"

          expect_enqueued_with(
            job: :backfill_sidebar_site_settings,
            args: {
              setting_name: "default_navigation_menu_tags",
              new_value: "tag1|tag2",
              previous_value: "tag3",
            },
          ) do
            put "/admin/site_settings/default_navigation_menu_tags.json",
                params: {
                  default_navigation_menu_tags: "tag1|tag2",
                  update_existing_user: true,
                }

            expect(response.status).to eq(204)
          end
        end

        it "enqueues the backfilling job if update_existing_user param is present when updating default navigation_menu categories" do
          SiteSetting.default_navigation_menu_categories = "3|4"

          expect_enqueued_with(
            job: :backfill_sidebar_site_settings,
            args: {
              setting_name: "default_navigation_menu_categories",
              new_value: "1|2",
              previous_value: "3|4",
            },
          ) do
            put "/admin/site_settings/default_navigation_menu_categories.json",
                params: {
                  default_navigation_menu_categories: "1|2",
                  update_existing_user: true,
                }

            expect(response.status).to eq(204)
          end
        end
      end

      context "with default categories" do
        fab!(:user1, :user)
        fab!(:user2, :user)
        fab!(:staged_user, :staged)
        let(:watching) { NotificationLevels.all[:watching] }
        let(:tracking) { NotificationLevels.all[:tracking] }

        let(:category_ids) { 3.times.collect { Fabricate(:category).id } }

        before do
          SiteSetting.default_categories_watching = category_ids.first(2).join("|")

          CategoryUser.create!(
            category_id: category_ids.last,
            notification_level: tracking,
            user: user2,
          )
        end

        it "updates existing users' category preferences" do
          put "/admin/site_settings/default_categories_watching.json",
              params: {
                default_categories_watching: category_ids.last(2).join("|"),
                update_existing_user: true,
              }
          expect_job_enqueued(
            job: Jobs::SiteSettingUpdateDefaultCategories,
            args: {
              id: "default_categories_watching",
              value: category_ids.last(2).join("|"),
              previous_value: category_ids.first(2).join("|"),
            },
          )

          expect(response.status).to eq(204)

          put "/admin/site_settings/default_categories_watching.json",
              params: {
                default_categories_watching: "",
                update_existing_user: true,
              }

          expect_job_enqueued(
            job: Jobs::SiteSettingUpdateDefaultCategories,
            args: {
              id: "default_categories_watching",
              value: "",
              previous_value: category_ids.last(2).join("|"),
            },
          )

          expect(response.status).to eq(204)
        end

        it "does not update existing users' category preferences" do
          expect {
            put "/admin/site_settings/default_categories_watching.json",
                params: {
                  default_categories_watching: category_ids.last(2).join("|"),
                }
          }.not_to change {
            CategoryUser.where(category_id: category_ids.first, notification_level: watching).count
          }

          expect_not_enqueued_with(
            job: Jobs::SiteSettingUpdateDefaultCategories,
            args: {
              id: "default_categories_watching",
              value: category_ids.last(2).join("|"),
              previous_value: category_ids.first(2).join("|"),
            },
          )

          expect(response.status).to eq(204)

          put "/admin/site_settings/default_categories_watching.json",
              params: {
                default_categories_watching: "",
              }

          expect_not_enqueued_with(
            job: Jobs::SiteSettingUpdateDefaultCategories,
            args: {
              id: "default_categories_watching",
              value: "",
              previous_value: category_ids.last(2).join("|"),
            },
          )

          expect(response.status).to eq(204)
        end

        it "publishes the affected groups through MessageBus" do
          messages =
            MessageBus.track_publish("/site_setting/default_categories_watching/process") do
              put "/admin/site_settings/default_categories_watching.json",
                  params: {
                    default_categories_watching: category_ids.last(2).join("|"),
                    update_existing_user: true,
                  }
            end

          expect(messages[0].data[:group_ids]).to eq([Group::AUTO_GROUPS[:admins]])
          expect(messages[0].data[:status]).to eq("enqueued")
        end
      end

      context "with default tags" do
        fab!(:user1, :user)
        fab!(:user2, :user)
        fab!(:staged_user, :staged)
        let(:watching) { NotificationLevels.all[:watching] }
        let(:tracking) { NotificationLevels.all[:tracking] }

        let(:tags) { 3.times.collect { Fabricate(:tag) } }

        before do
          SiteSetting.default_tags_watching = tags.first(2).pluck(:name).join("|")
          TagUser.create!(tag_id: tags.last.id, notification_level: tracking, user: user2)
        end

        it "updates existing users' tag preferences" do
          put "/admin/site_settings/default_tags_watching.json",
              params: {
                default_tags_watching: tags.last(2).pluck(:name).join("|"),
                update_existing_user: true,
              }

          expect_job_enqueued(
            job: Jobs::SiteSettingUpdateDefaultTags,
            args: {
              id: "default_tags_watching",
              value: tags.last(2).pluck(:name).join("|"),
              previous_value: tags.first(2).pluck(:name).join("|"),
            },
          )

          expect(response.status).to eq(204)
        end

        it "does not update existing users' tag preferences" do
          expect {
            put "/admin/site_settings/default_tags_watching.json",
                params: {
                  default_tags_watching: tags.last(2).pluck(:name).join("|"),
                }
          }.not_to change {
            TagUser.where(tag_id: tags.first.id, notification_level: watching).count
          }

          expect_not_enqueued_with(
            job: Jobs::SiteSettingUpdateDefaultTags,
            args: {
              id: "default_tags_watching",
              value: tags.last(2).pluck(:name).join("|"),
              previous_value: tags.first(2).pluck(:name).join("|"),
            },
          )

          expect(response.status).to eq(204)
        end

        it "publishes the affected groups through MessageBus" do
          messages =
            MessageBus.track_publish("/site_setting/default_tags_watching/process") do
              put "/admin/site_settings/default_tags_watching.json",
                  params: {
                    default_tags_watching: tags.last(2).pluck(:name).join("|"),
                    update_existing_user: true,
                  }
            end
          expect(messages[0].data[:group_ids]).to eq([Group::AUTO_GROUPS[:admins]])
          expect(messages[0].data[:status]).to eq("enqueued")
        end
      end

      context "with upload site settings" do
        it "can remove the site setting" do
          SiteSetting.push_notifications_icon = Fabricate(:upload)

          put "/admin/site_settings/push_notifications_icon.json",
              params: {
                push_notifications_icon: "",
              }

          expect(response.status).to eq(204)
          expect(SiteSetting.push_notifications_icon).to eq(nil)
        end

        it "can reset the site setting to the default" do
          SiteSetting.push_notifications_icon = ""
          default_upload = Upload.find(-1)

          put "/admin/site_settings/push_notifications_icon.json",
              params: {
                push_notifications_icon: default_upload.url,
              }

          expect(response.status).to eq(204)
          expect(SiteSetting.push_notifications_icon).to eq(default_upload)
        end

        it "can update the site setting" do
          upload = Fabricate(:upload)

          put "/admin/site_settings/push_notifications_icon.json",
              params: {
                push_notifications_icon: upload.url,
              }

          expect(response.status).to eq(204)
          expect(SiteSetting.push_notifications_icon).to eq(upload)

          user_history = UserHistory.last

          expect(user_history.action).to eq(UserHistory.actions[:change_site_setting])

          expect(user_history.previous_value).to eq(nil)
          expect(user_history.new_value).to eq(upload.url)
        end
      end

      it "logs the change" do
        SiteSetting.title = "previous"

        expect do put "/admin/site_settings/title.json", params: { title: "hello" } end.to change {
          UserHistory.where(action: UserHistory.actions[:change_site_setting]).count
        }.by(1)

        expect(response.status).to eq(204)
        expect(SiteSetting.title).to eq("hello")
      end

      it "does not allow changing of hidden settings" do
        SiteSetting.max_category_nesting = 3

        put "/admin/site_settings/max_category_nesting.json", params: { max_category_nesting: 2 }

        expect(SiteSetting.max_category_nesting).to eq(3)
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t(
            "errors.site_settings.site_settings_are_hidden",
            setting_names: "max_category_nesting",
          ),
        )
      end

      describe "the About page's hidden settings" do
        let(:about_settings) do
          {
            extended_site_description: {
              value: "**bold**",
            },
            about_banner_image: {
              value: "",
            },
            community_owner: {
              value: "The owners",
            },
          }
        end

        context "with the new admin navigation" do
          before { SiteSetting.admin_new_navigation = true }

          it "saves them and cooks the description" do
            put "/admin/site_settings/bulk_update.json", params: { settings: about_settings }

            expect(response.status).to eq(204)
            expect(SiteSetting.extended_site_description).to eq("**bold**")
            expect(SiteSetting.extended_site_description_cooked).to eq(
              "<p><strong>bold</strong></p>",
            )
            expect(SiteSetting.community_owner).to eq("The owners")
          end

          it "clears the cooked description with the description" do
            SiteSetting.extended_site_description = "old"
            SiteSetting.extended_site_description_cooked = "<p>old</p>"

            put "/admin/site_settings/bulk_update.json",
                params: {
                  settings: {
                    extended_site_description: {
                      value: "",
                    },
                  },
                }

            expect(response.status).to eq(204)
            expect(SiteSetting.extended_site_description_cooked).to eq("")
          end

          it "rejects a cooked description sent in the request" do
            put "/admin/site_settings/bulk_update.json",
                params: {
                  settings: {
                    extended_site_description: {
                      value: "plain",
                    },
                    extended_site_description_cooked: {
                      value: "<script>alert(1)</script>",
                    },
                  },
                }

            expect(response.status).to eq(422)
            expect(response.parsed_body["errors"]).to include(
              I18n.t(
                "errors.site_settings.site_settings_are_hidden",
                setting_names: "extended_site_description_cooked",
              ),
            )
            expect(SiteSetting.extended_site_description).to eq("")
            expect(SiteSetting.extended_site_description_cooked).to eq("")
          end

          it "still rejects other hidden settings" do
            SiteSetting.max_category_nesting = 3

            put "/admin/site_settings/bulk_update.json",
                params: {
                  settings: {
                    max_category_nesting: {
                      value: 2,
                    },
                  },
                }

            expect(response.status).to eq(422)
            expect(SiteSetting.max_category_nesting).to eq(3)
          end
        end

        context "without the new admin navigation" do
          before { SiteSetting.admin_new_navigation = false }

          it "rejects them" do
            put "/admin/site_settings/bulk_update.json", params: { settings: about_settings }

            expect(response.status).to eq(422)
            expect(response.parsed_body["errors"]).to include(
              I18n.t(
                "errors.site_settings.site_settings_are_hidden",
                setting_names: "extended_site_description, about_banner_image, community_owner",
              ),
            )
            expect(SiteSetting.extended_site_description).to eq("")
            expect(SiteSetting.community_owner).to eq("")
          end

          it "rejects a cooked description" do
            put "/admin/site_settings/extended_site_description_cooked.json",
                params: {
                  extended_site_description_cooked: "<p>x</p>",
                }

            expect(response.status).to eq(422)
            expect(SiteSetting.extended_site_description_cooked).to eq("")
          end
        end
      end

      it "does not allow changing of globally shadowed settings" do
        SiteSetting.max_category_nesting = 3
        SiteSetting.stubs(:shadowed_settings).returns(Set.new([:max_category_nesting]))

        put "/admin/site_settings/max_category_nesting.json", params: { max_category_nesting: 2 }

        expect(SiteSetting.max_category_nesting).to eq(3)
        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t(
            "errors.site_settings.site_settings_are_shadowed_globally",
            setting_names: "max_category_nesting",
          ),
        )
      end

      it "returns html_message: true with linkified errors when a validator message references settings" do
        SiteSetting.allowed_user_locales = ""

        put "/admin/site_settings/content_localization_language_switcher.json",
            params: {
              content_localization_language_switcher: "all",
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["html_message"]).to eq(true)
        expect(response.parsed_body["errors"].first).to include(
          'class="site-setting-link"',
          ">All required settings</a>",
        )
        expect(response.parsed_body["errors"].first).not_to include("{{setting")
      end

      it "keeps the exception message plain text for non-admin-UI consumers" do
        SiteSetting.allowed_user_locales = ""

        expect { SiteSetting.set("content_localization_language_switcher", "all") }.to raise_error(
          Discourse::InvalidHTMLParameters,
        ) do |error|
          expect(error.message).to include("'Allowed user locales'")
          expect(error.message).not_to include("<a", "{{setting")
          expect(error.html_message).to include('class="site-setting-link"')
        end
      end

      context "with an plugin" do
        it "allows changing settings of configurable plugins" do
          SiteSetting::SAMPLE_TEST_PLUGIN.stubs(:configurable?).returns(true)

          expect(SiteSetting.plugin_setting).to eq("some value")

          put "/admin/site_settings/plugin_setting.json", params: { plugin_setting: "new value" }

          expect(SiteSetting.plugin_setting).to eq("new value")
          expect(response.status).to eq(204)
        end

        it "does not allow changing of non-configurable settings" do
          SiteSetting::SAMPLE_TEST_PLUGIN.stubs(:configurable?).returns(false)

          put "/admin/site_settings/plugin_setting.json", params: { plugin_setting: "not allowed" }

          expect(SiteSetting.plugin_setting).to eq("some value")
          expect(response.status).to eq(422)
        end
      end

      it "fails when a setting does not exist" do
        put "/admin/site_settings/provider.json", params: { provider: "gotcha" }
        expect(response.status).to eq(422)
      end
    end

    shared_examples "site setting update not allowed" do
      it "prevents updates with a 404 response" do
        put "/admin/site_settings/test_setting.json", params: { test_setting: "hello" }

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      include_examples "site setting update not allowed"

      it "can't save the About page's hidden settings with the new admin navigation" do
        SiteSetting.admin_new_navigation = true

        put "/admin/site_settings/bulk_update.json",
            params: {
              settings: {
                community_owner: {
                  value: "The owners",
                },
              },
            }

        expect(response.status).to eq(404)
        expect(SiteSetting.community_owner).to eq("")
      end
    end

    context "when logged in as a non-staff user" do
      fab!(:user1, :user)
      fab!(:user2, :user)

      let(:tracking) { NotificationLevels.all[:tracking] }
      let(:watching) { NotificationLevels.all[:watching] }

      before { sign_in(user) }

      context "with default categories" do
        let(:category_ids) { 3.times.collect { Fabricate(:category).id } }

        before do
          SiteSetting.default_categories_watching = category_ids.first(2).join("|")

          CategoryUser.create!(
            category_id: category_ids.last,
            notification_level: tracking,
            user: user2,
          )
        end

        it "doesn't update default categories" do
          put "/admin/site_settings/default_categories_watching.json",
              params: {
                default_categories_watching: category_ids.last(2).join("|"),
                update_existing_user: true,
              }

          expect(response.status).to eq(404)

          expect_not_enqueued_with(job: Jobs::SiteSettingUpdateDefaultCategories)

          expect(
            CategoryUser.where(category_id: category_ids.last, notification_level: watching).count,
          ).to eq(0)
        end
      end

      context "with default tags" do
        fab!(:tag_1, :tag)
        fab!(:tag_2, :tag)
        fab!(:tag_3, :tag)
        let(:tags) { [tag_1, tag_2, tag_3] }

        before do
          SiteSetting.default_tags_watching = tags.first(2).pluck(:name).join("|")
          TagUser.create!(tag_id: tags.last.id, notification_level: tracking, user: user2)
        end

        it "doesn't update default categories" do
          put "/admin/site_settings/default_tags_watching.json",
              params: {
                default_tags_watching: tags.last(2).pluck(:name).join("|"),
                update_existing_user: true,
              }

          expect(response.status).to eq(404)

          expect_not_enqueued_with(job: Jobs::SiteSettingUpdateDefaultTags)

          expect(TagUser.where(tag_id: tags.last.id, notification_level: watching).count).to eq(0)
        end
      end

      include_examples "site setting update not allowed"
    end
  end
end
